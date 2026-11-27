//
//  Store.swift
//  ORM
//
//  Created by Dave DeLong on 11/25/26.
//

import SQLiteSyntax

public actor Store {
    
    public let schema: Schema
    private let tables: Array<Table>
    
    public init(schema: Schema) throws(SchemaError) {
        self.schema = schema
        
        var tables = Array<Table>()
        for type in schema.types {
            tables.append(try Table.table(for: type))
        }
        var related = Array<Table>()
        for type in schema.types {
            related.append(contentsOf: try Table.relationshipTables(for: type, baseTables: &tables))
        }
        self.tables = tables + related
        
        tables.forEach { print(try! $0.create.sql()) }
    }
    
}

internal struct Table {
    
    static func table(for type: TypeDescriptor) throws(SchemaError) -> Table {
        try Table(type: type)
    }
    
    static func relationshipTables(for type: TypeDescriptor, baseTables: inout Array<Table>) throws(SchemaError) -> Array<Table> {        
        var tables = Array<Table>()
        for field in type.fields {
            guard field.primitiveType == nil else { continue }
            // this is a relationship
            if field.cardinality == .single { continue }
            
            let t = try Table(owner: type, field: field)
            tables.append(t)
        }
        
        return tables
    }
    
    private static func column(for field: TypeDescriptor.Field, on type: TypeDescriptor) throws(SchemaError) -> ColumnDefinition? {
        if field.name == "id" {
            // identifiable
            if let idType = type.identifierType {
                guard isAnyPrimitiveType(idType) else { throw .invalidIdentifierType(type.baseType) }
                if field.isOptional { throw .identifierCannotBeOptional(type.baseType) }
            } else {
                // has a field called "id" but is not Identifiable
                throw .invalidFieldName(type.baseType, field.name)
            }
        }
        if field.optionalNesting > 1 { throw .invalidNestedOptional(type.baseType, field.name) }
        
        if case .keyed(let keyType) = field.cardinality {
            if isOptional(keyType) { throw .dictionaryKeyCannotBeOptional(type.baseType, field.name) }
            guard isAnyPrimitiveType(keyType) else { throw .dictionaryKeyMustBePrimitive(type.baseType, field.name) }
        }
        if field.cardinality != .single {
            if field.isOptional { throw .multiValueFieldsCannotBeOptional(type.baseType, field.name) }
            if isMultiValue(field.referencedType) { throw .multiValueFieldsCannotBeNested(type.baseType, field.name) }
            if isOptional(field.referencedType) { throw .multiValueFieldsCannotNestOptionals(type.baseType, field.name) }
        }
        
        if let fieldType = field.primitiveType {
            var column = ColumnDefinition(Name(field.name), type: fieldType)
            if field.name == "id" && type.isIdentifiable {
                // PRIMARY KEY
                column.constraints.append(ColumnConstraint(name: nil, constraint: .primaryKey()))
            } else if field.isOptional == false {
                // NOT NULL
                column.constraints.append(ColumnConstraint(name: nil, constraint: .notNull(nil)))
            }
            if fieldType == .text {
                column.constraints.append(ColumnConstraint(constraint: .collate("utf8")))
            }
            return column
        } else if field.cardinality == .single {
            // relationship
            var column = ColumnDefinition(name: Name(field.name), typeName: .integer)
            
            if field.isOptional == false {
                column.constraints.append(ColumnConstraint(constraint: .notNull(nil)))
            }
            
            let target = TypeDescriptor(type: field.referencedType)
            let action = field.isOptional ? ForeignKey.ActionsElement.Action.setNull : .cascade
            let fk = ForeignKey(foreignTable: target.baseTableName, columns: ["id"], actions: [.on(on: .delete, action: action)])
            column.constraints.append(ColumnConstraint(constraint: .foreignKey(fk)))
            
            return column
        } else {
            // nothing to return, because multi-value fields point *back* to this table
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
        if type.isInvalid { throw .unsupportedType(type.baseType) }
        if type.fields.isEmpty { throw .emptyType(type.baseType) }
        
        var columns = Array<ColumnDefinition>()
        
        if type.isIdentifiable == false {
            columns.append(ColumnDefinition(name: "id", typeName: .integer, constraints: [ColumnConstraint(constraint: .primaryKey(autoincrement: true))]))
        }
        
        for field in type.fields {
            if let col = try Self.column(for: field, on: type) {
                columns.append(col)
            }
        }
        
        guard columns.count > 0 else { throw .emptyType(type.baseType) }
        // move the "id" field to be first
        if let i = columns.firstIndex(where: { $0.name == "id" }) {
            columns.moveSubranges(RangeSet(i ..< i+1), to: 0)
        }
        
        self.name = type.baseTableName
        
        self.create = CreateTableStatement(ifNotExists: true,
                                           tableName: name,
                                           definition: .columns(columnDefinitions: List(columns), tableOptions: [.strict]))
        
        self.drop = DropTableStatement(ifExists: true, tableName: name)
    }
    
    init(owner: TypeDescriptor, field: TypeDescriptor.Field) throws(SchemaError) {
        self.name = Name(owner.baseTableName.value + "_" + field.name)
        
        self.create = CreateTableStatement(name: name, ifNotExists: true)
        
        let ownerIDType = owner.idField?.primitiveType ?? .integer
        self.create.addForeignKey("owner",
                                  references: owner.baseTableName,
                                  column: "id",
                                  type: ownerIDType,
                                  canBeNull: false,
                                  onUpdate: nil,
                                  onDelete: .cascade)
        
        
        switch field.cardinality {
            case .single:
                fatalError()
            case .manyUnordered:
                break
                
            case .manyOrdered:
                self.create.addColumn("order", type: .integer, canBeNull: false)
                break
                
            case .keyed(let key):
                // "valueType" refers to the key, not the value
                let keyType = TypeDescriptor(type: key)
                guard let keyPrimitiveType = keyType.primitiveType else { fatalError() }
                self.create.addColumn("key", type: keyPrimitiveType, canBeNull: false)
        }
        
        let valueType = TypeDescriptor(type: field.referencedType)
        if let primitiveType = valueType.primitiveType {
            self.create.addColumn("value", type: primitiveType, canBeNull: false)
        } else {
            let valueIDType = valueType.idField?.primitiveType ?? .integer
            self.create.addForeignKey("value", references: valueType.baseTableName, column: "id", type: valueIDType, canBeNull: false, onUpdate: nil, onDelete: .cascade)
        }
        
        self.drop = DropTableStatement(tableName: name)
    }
    
}

extension TypeDescriptor {
    fileprivate var baseTableName: Name<SQLiteSyntax.Table> { Name("SS_\(name)") }
}
