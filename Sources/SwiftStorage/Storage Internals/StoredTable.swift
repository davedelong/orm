//
//  StoredTable.swift
//  ORM
//
//  Created by Dave DeLong on 11/27/26.
//


import SQLiteSyntax

internal struct StoredTable: Identifiable {
    
    enum Kind: Hashable {
        case direct(TypeDescriptor)
        case multiValue(TypeDescriptor, String)
    }
    
    enum Column: Hashable {
        case primaryKey(name: Name<SQLiteSyntax.Column>, type: TypeName, autoincrement: Bool)
        case direct(name: Name<SQLiteSyntax.Column>, type: TypeName, canBeOptional: Bool)
        case foreignKey(name: Name<SQLiteSyntax.Column>, target: TypeDescriptor, canBeOptional: Bool)
        
        var name: Name<SQLiteSyntax.Column> {
            switch self {
                case .primaryKey(let name, _, _): return name
                case .direct(let name, _, _): return name
                case .foreignKey(let name, _, _): return name
            }
        }
        
        /// SQLite generates this column's value, so inserts leave it out.
        var isGenerated: Bool {
            if case .primaryKey(_, _, autoincrement: true) = self { return true }
            return false
        }
    }
    
    var id: Kind { kind }
    var kind: Kind
    var directTypeDescriptor: TypeDescriptor? {
        if case .direct(let typeDescriptor) = id { return typeDescriptor }
        return nil
    }
    var columns: Array<Column>
    var primaryKey: Array<Name<SQLiteSyntax.Column>>
    
    var tableName: Name<Table> { Name("Q_" + (overrideTableName ?? defaultTableName)) }
    var overrideTableName: String?
    var defaultTableName: String {
        switch kind {
            case .direct(let t): return t.resolvedTypeDescriptor.name
            case .multiValue(let t, let f): return "\(t.resolvedTypeDescriptor.name)_\(f)"
        }
    }
    
    var create: CreateTableStatement = CreateTableStatement(name: "")
    
    /// The columns `insert` binds a parameter for, in parameter order.
    var insertColumns: Array<Column> = []
    var insert: InsertStatement = InsertStatement(action: .insert(), tableName: Name(""), source: .defaultValues)
    /// Clears an owner's rows from a multi-value table, so re-saving the owner replaces its collection instead of adding to it.
    var deleteOwned: DeleteStatement?
    
    mutating func resolveStatements(using schema: Schema) {
        resolveCreate(using: schema)
        resolveInsert()
    }
    
    private mutating func resolveInsert() {
        insertColumns = columns.filter { $0.isGenerated == false }
        
        var source: InsertStatement.Source
        let columnNames: ColumnNameList?
        if insertColumns.isEmpty {
            // e.g. a type whose only fields are collections: the row exists purely to own them
            source = .defaultValues
            columnNames = nil
        } else {
            let parameters = insertColumns.map { _ in Expression.bindParameter(.next) }
            source = .rows(values: .values(Values(values: [Values.ValuesElement(expressions: List(parameters))])))
            columnNames = ColumnNameList(columnNames: List(insertColumns.map(\.name)))
        }
        
        // the returned id is what foreign keys store, whether it's the value's own id or one SQLite generated.
        // nothing references a multi-value row, so those don't need it.
        let returning: Returning? = directTypeDescriptor == nil ? nil : [.expression(expression: .columnName(nil, nil, "id"))]
        
        // an Identifiable's id says which row it is, so saving it again updates that row.
        // DO UPDATE rather than REPLACE: REPLACE deletes the old row first, and the delete would cascade to everything referencing it.
        if directTypeDescriptor?.isIdentifiable == true, case .rows(let values, _) = source {
            var assignments = insertColumns.filter { $0.name.value != "id" }.map(\.name)
            // DO UPDATE needs at least one assignment, and DO NOTHING would suppress the RETURNING row
            if assignments.isEmpty { assignments = ["id"] }
            let updates = assignments.map {
                Upsert.ClausesElement.Do.UpdateSetElement(target: .columnName($0), expression: .columnName(nil, "excluded", $0))
            }
            let conflict = Upsert.ClausesElement.OnConflict(indexedColumns: [IndexedColumn(target: .columnName("id"))])
            source = .rows(values: values, upsert: [Upsert.ClausesElement(onConflict: conflict, do: .updateSet(updateSet: List(updates)))])
        }
        
        insert = InsertStatement(action: .insert(), tableName: tableName, columnNameList: columnNames, source: source, returning: returning)
        
        if directTypeDescriptor == nil {
            deleteOwned = DeleteStatement(qualifiedTableName: QualifiedTableName(tableName: tableName),
                                          where: .columnName(nil, nil, "owner") == .bindParameter(.next))
        }
    }
    
    private mutating func resolveCreate(using schema: Schema) {
        create = CreateTableStatement(name: tableName, ifNotExists: true)
        for col in columns {
            switch col {
                case .primaryKey(let name, let type, let autoincrement):
                    create.addPrimaryKey(name, type: type, autoincrement: autoincrement)
                case .direct(let name, let type, let canBeOptional):
                    create.addColumn(name, type: type, canBeNull: canBeOptional)
                case .foreignKey(let name, let target, let canBeOptional):
                    guard let table = schema.directTable(for: target.id) else { fatalError() }
                    create.addForeignKey(name, references: table.tableName, column: "id", type: target.idStorageType, canBeNull: canBeOptional, onDelete: canBeOptional ? .setNull : .cascade)
            }
        }
        if primaryKey != ["id"] {
            let keyColumns = primaryKey.map { IndexedColumn(target: .columnName($0)) }
            create.constraints.append(TableConstraint(constraint: .key(columns: .list(kind: .primaryKey, indexedColumns: List(keyColumns)))))
        }
        create.options = [.strict]
    }
    
}

extension StoredTable {
    
    static func tables(for type: TypeDescriptor) throws(SchemaError) -> Array<StoredTable> {
        guard let fields = type.fields else { return [] }
        // nothing to store
        if fields.isEmpty { throw .emptyType(type.rawType) }

        let base = try baseTable(for: type)
        var tables = [base]
        
        for field in fields {
            // to-one relationships get a join table too, just like collections
            if field.type.isCollection || field.type.isComposite {
                tables.append(try relatedTable(for: type, field: field))
            }
        }
        
        return tables
    }
    
    private static func baseTable(for type: TypeDescriptor) throws(SchemaError) -> StoredTable {
        var columns = Array<Column>()
        
        if type.isIdentifiable == false {
            columns.append(.primaryKey(name: "id", type: .integer, autoincrement: true))
        }
        
        for field in type.fields ?? [] {
            guard field.type.isValid else { throw .unsupportedType(field.type.rawType) }
            guard field.type.isCollection == false else { continue }
            
            if field.name == "id" {
                guard type.isIdentifiable else { throw .invalidFieldName(type.rawType, field.name) }
                guard field.type.isOptional == false else { throw .identifierCannotBeOptional(type.rawType) }
                guard field.type.isSingleValue else { throw .invalidIdentifierType(field.type.rawType) }
            }
            if field.type.optionalNestingLevel > 1 { throw .invalidNestedOptional(type.rawType, field.name) }
            if let p = field.type.primitiveSingleValueType {
                if field.name == "id" {
                    columns.append(.primaryKey(name: Name(field.name), type: p.storageType, autoincrement: false))
                } else {
                    columns.append(.direct(name: Name(field.name), type: p.storageType, canBeOptional: field.type.isOptional))
                }
            }
        }

        // move the "id" column to be first, regardless of where it's declared
        if let i = columns.firstIndex(where: { if case .primaryKey = $0 { return true } else { return false } }), i > 0 {
            columns.insert(columns.remove(at: i), at: 0)
        }

        return StoredTable(kind: .direct(type), columns: columns, primaryKey: ["id"])
    }
    
    private static func relatedTable(for type: TypeDescriptor, field: TypeDescriptor.Field) throws(SchemaError) -> StoredTable {
        var columns = Array<Column>()
        var pk = Array<Name<SQLiteSyntax.Column>>()
        
        let keyType: TypeDescriptor?
        let valueType: TypeDescriptor
        let ordered: Bool

        switch field.type.kind {
            case .singleValue: fatalError()
            case .unknown: fatalError()
                
            case .composite:
                keyType = nil
                ordered = false
                valueType = field.type
            case .set(let element):
                keyType = nil
                valueType = element
                ordered = false
            case .array(let element):
                keyType = nil
                valueType = element
                ordered = true
            case .dictionary(let key, let value):
                keyType = key
                valueType = value
                ordered = false
        }

        if field.type.isCollection && field.type.isOptional { throw .multiValueFieldsCannotBeOptional(type.rawType, field.name) }
        if valueType.isCollection { throw .multiValueFieldsCannotBeNested(type.rawType, field.name) }
        if field.type.isCollection && valueType.isOptional { throw .multiValueFieldsCannotNestOptionals(type.rawType, field.name) }
        
        pk.append("owner")
        columns.append(.foreignKey(name: "owner", target: type, canBeOptional: false))

        if let keyType {
            if keyType.isOptional { throw .dictionaryKeyCannotBeOptional(type.rawType, field.name) }
            guard let primitiveType = keyType.primitiveSingleValueType else { throw .dictionaryKeyMustBePrimitive(type.rawType, field.name) }
            pk.append("key")
            columns.append(.direct(name: "key", type: primitiveType.storageType, canBeOptional: false))
        }

        if ordered {
            pk.append("order")
            columns.append(.direct(name: "order", type: .integer, canBeOptional: false))
        }

        // a to-one relationship has one row per owner; only collections need the value to tell rows apart
        if pk.count == 1 && field.type.isCollection { pk.append("value") }
        if let primitiveType = valueType.primitiveSingleValueType {
            columns.append(.direct(name: "value", type: primitiveType.storageType, canBeOptional: false))
        } else if valueType.isComposite {
            let isOptional = valueType.isOptional
            let target = valueType.resolvedTypeDescriptor
            columns.append(.foreignKey(name: "value", target: target, canBeOptional: isOptional))
        } else {
            fatalError()
        }
        
        return StoredTable(kind: .multiValue(type, field.name), columns: columns, primaryKey: pk)
    }
}

extension TypeDescriptor {
    /// The storage type of this type's `id` column, which foreign keys referencing it must match.
    /// Non-Identifiable types get an implicit INTEGER id.
    fileprivate var idStorageType: TypeName {
        resolvedTypeDescriptor.idField?.type.primitiveSingleValueType?.storageType ?? .integer
    }
}
