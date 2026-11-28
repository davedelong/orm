//
//  Store.swift
//  ORM
//
//  Created by Dave DeLong on 11/25/26.
//

import SQLiteSyntax

public actor Store {
    
    public let schema: Schema
    private let tables: Array<StoredTable>
    
    public init(schema: Schema) throws(SchemaError) {
        self.schema = schema
        
        var tables = Array<StoredTable>()
        for type in schema.types {
            tables.append(try StoredTable.table(for: type))
        }
        var related = Array<StoredTable>()
        for type in schema.types {
            related.append(contentsOf: try StoredTable.relationshipTables(for: type))
        }
        self.tables = tables + related
        
        tables.forEach { print(try! $0.create.sql()) }
    }
    
}

internal struct StoredTable {
    
    static func table(for type: TypeDescriptor) throws(SchemaError) -> StoredTable {
        try StoredTable(type: type)
    }
    
    static func relationshipTables(for type: TypeDescriptor) throws(SchemaError) -> Array<StoredTable> {
        guard let fields = type.fields else { return [] }
        var tables = Array<StoredTable>()
        
        for field in fields {
            switch field.type.kind {
                case .primitive:
                    continue
                case .set:
                    let t = try StoredTable(owner: type, field: field)
                    tables.append(t)
                case .array:
                    let t = try StoredTable(owner: type, field: field)
                    tables.append(t)
                case .dictionary:
                    let t = try StoredTable(owner: type, field: field)
                    tables.append(t)
                case .composite:
                    // a to-one relationship
                    continue
                case .unknown:
                    continue
            }
        }
        
        return tables
    }
    
    private static func column(for field: TypeDescriptor.Field, on type: TypeDescriptor) throws(SchemaError) -> ColumnDefinition? {
        switch field.type.kind {
            case .primitive:
                if field.name == "id" {
                    guard type.isIdentifiable else { throw .invalidFieldName(type.rawType, field.name) }
                    guard field.type.isOptional == false else { throw .identifierCannotBeOptional(type.rawType) }
                }
                if field.type.optionalNestingLevel > 1 { throw .invalidNestedOptional(type.rawType, field.name) }
                guard let p = field.type.primitiveType else { fatalError("primitive field with no primitive type?!") }
                
                var c = ColumnDefinition(Name(field.name), type: p.storageType, canBeNull: field.type.isOptional)
                if field.name == "id" {
                    c.constraints.append(ColumnConstraint(constraint: .primaryKey()))
                }
                if c.typeName == .text {
                    c.constraints.append(ColumnConstraint(constraint: .collate("utf8")))
                }
                return c
            case .composite:
                if field.name == "id" {
                    throw type.isIdentifiable ? .invalidIdentifierType(type.rawType) : .invalidFieldName(type.rawType, field.name)
                }
                if field.type.optionalNestingLevel > 1 { throw .invalidNestedOptional(type.rawType, field.name) }
                
                let targetType = field.type.idField?.type.primitiveType?.storageType ?? .integer
                var c = ColumnDefinition(Name(field.name), type: targetType, canBeNull: field.type.isOptional)
                let fk = ForeignKey(foreignTable: field.type.baseTableName, columns: ["id"], actions: [
                    .on(on: .delete, action: field.type.isOptional ? .setNull : .cascade)
                ])
                c.constraints.append(ColumnConstraint(constraint: .foreignKey(fk)))
                return c
                
            case .unknown:
                throw .unsupportedType(field.type.rawType)
                
            default:
                return nil
        }
    }
    
    var name: Name<SQLiteSyntax.Table>
    
    var create: CreateTableStatement
    var drop: DropTableStatement
    
    var selectRowTemplate: SelectStatement?
    var insertRowTemplate: InsertStatement?
    var deleteRowTemplate: DeleteStatement?
    
    init(type: TypeDescriptor) throws(SchemaError) {
        guard let fields = type.fields else { throw .unsupportedType(type.rawType) }
        if fields.isEmpty { throw .emptyType(type.rawType) }
        
        var columns = Array<ColumnDefinition>()
        
        if type.isIdentifiable == false {
            columns.append(ColumnDefinition(name: "id", typeName: .integer, constraints: [ColumnConstraint(constraint: .primaryKey(autoincrement: true))]))
        }
        
        for field in fields {
            if let col = try Self.column(for: field, on: type) {
                columns.append(col)
            }
        }
        
        guard columns.count > 0 else { throw .emptyType(type.rawType) }
        // move the "id" field to be first
        if let i = columns.firstIndex(where: { $0.name == "id" }), i > 0 {
            columns.moveSubranges(RangeSet(i ..< i+1), to: 0)
        }
        
        self.name = type.baseTableName
        
        self.create = CreateTableStatement(ifNotExists: true,
                                           tableName: name,
                                           definition: .columns(columnDefinitions: List(columns), tableOptions: [.strict]))
        
        self.drop = DropTableStatement(ifExists: true, tableName: name)
    }
    
    init(owner: TypeDescriptor, field: TypeDescriptor.Field) throws(SchemaError) {
        let keyType: TypeDescriptor?
        let valueType: TypeDescriptor
        let ordered: Bool
        
        switch field.type.kind {
            case .primitive: fatalError()
            case .composite: fatalError()
            case .unknown: fatalError()
                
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
        
        if field.type.isOptional { throw .multiValueFieldsCannotBeOptional(owner.rawType, field.name) }
        if valueType.isCollection { throw .multiValueFieldsCannotBeNested(owner.rawType, field.name) }
        if valueType.isOptional { throw .multiValueFieldsCannotNestOptionals(owner.rawType, field.name) }
        
        var primaryKeys: Array<Name<Column>> = ["owner"]
        
        self.name = Name(owner.baseTableName.value + "_" + field.name)
        self.create = CreateTableStatement(name: name, ifNotExists: true)
        
        let ownerIDType = owner.idField?.type.primitiveType?.storageType ?? .integer
        self.create.addForeignKey("owner",
                                  references: owner.baseTableName,
                                  column: "id",
                                  type: ownerIDType,
                                  canBeNull: false,
                                  onUpdate: nil,
                                  onDelete: .cascade)
        
        if let keyType {
            if keyType.isOptional { throw .dictionaryKeyCannotBeOptional(owner.rawType, field.name) }
            guard let primitiveType = keyType.primitiveType else { throw .dictionaryKeyMustBePrimitive(owner.rawType, field.name) }
            primaryKeys.append("key")
            self.create.addColumn("key", type: primitiveType.storageType, canBeNull: false)
        }
        
        if ordered {
            primaryKeys.append("order")
            self.create.addColumn("order", type: .integer, canBeNull: false)
        }
        
        if primaryKeys.count == 1 { primaryKeys.append("value") }
        if let primitiveType = valueType.primitiveType {
            self.create.addColumn("value", type: primitiveType.storageType, canBeNull: false)
        } else if valueType.isComposite {
            let type = valueType.idField?.type.primitiveType?.storageType ?? .integer
            self.create.addForeignKey("value", references: valueType.baseTableName, column: "id", type: type, canBeNull: false, onUpdate: nil, onDelete: .cascade)
        } else {
            fatalError()
        }
        
        let keyColumns = primaryKeys.map { IndexedColumn(target: .columnName($0)) }
        self.create.constraints.append(TableConstraint(constraint: .key(columns: .list(kind: .primaryKey, indexedColumns: List(keyColumns)))))
        self.create.options = [.strict]

        self.drop = DropTableStatement(ifExists: true, tableName: name)
    }
    
}

extension TypeDescriptor {
    fileprivate var baseTableName: Name<SQLiteSyntax.Table> { Name("Q_\(resolvedTypeDescriptor.name)") }
}
