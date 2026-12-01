//
//  Schema.swift
//  ORM
//
//  Created by Dave DeLong on 11/22/26.
//

import Foundation

public enum SchemaError: Error, Equatable {
    public static func ==(lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
            case (.emptySchema, .emptySchema):
                return true
            case (.unsupportedType(let l), .unsupportedType(let r)):
                return isEqual(l, r)
            case (.emptyType(let l), .emptyType(let r)):
                return isEqual(l, r)
                
            case (.invalidFieldName(let lT, let lN), .invalidFieldName(let rT, let rN)):
                return isEqual(lT, rT) && lN == rN
            case (.invalidIdentifierType(let l), .invalidIdentifierType(let r)):
                return isEqual(l, r)
            case (.identifierCannotBeOptional(let l), .identifierCannotBeOptional(let r)):
                return isEqual(l, r)
            case (.invalidNestedOptional(let lT, let lN), .invalidNestedOptional(let rT, let rN)):
                return isEqual(lT, rT) && lN == rN
                
            case (.multiValueFieldsCannotBeOptional(let lT, let lN), .multiValueFieldsCannotBeOptional(let rT, let rN)):
                return isEqual(lT, rT) && lN == rN
            case (.multiValueFieldsCannotBeNested(let lT, let lN), .multiValueFieldsCannotBeNested(let rT, let rN)):
                return isEqual(lT, rT) && lN == rN
            case (.multiValueFieldsCannotNestOptionals(let lT, let lN), .multiValueFieldsCannotNestOptionals(let rT, let rN)):
                return isEqual(lT, rT) && lN == rN
            case (.dictionaryKeyCannotBeOptional(let lT, let lN), .dictionaryKeyCannotBeOptional(let rT, let rN)):
                return isEqual(lT, rT) && lN == rN
            case (.dictionaryKeyMustBePrimitive(let lT, let lN), .dictionaryKeyMustBePrimitive(let rT, let rN)):
                return isEqual(lT, rT) && lN == rN
            
            default:
                return false
        }
    }
    
    case emptySchema
    
    // One of the types present in the schema is an unsupported type,
    // like a class or actor
    case unsupportedType(any Any.Type)
    
    // one of the types present in the schema has no fields,
    // so there's nothing to save
    case emptyType(any Any.Type)
    
    case invalidFieldName(any Any.Type, String)
    
    // an Identifiable type cannot have a complex/compound identifier type
    case invalidIdentifierType(any Any.Type)
    
    // an Identifiable's id may not be an optional value
    case identifierCannotBeOptional(any Any.Type)
    
    // A schema type cannot hold nested optionals
    case invalidNestedOptional(any Any.Type, String)
    
    case multiValueFieldsCannotBeOptional(any Any.Type, String)
    case multiValueFieldsCannotBeNested(any Any.Type, String)
    case multiValueFieldsCannotNestOptionals(any Any.Type, String)
    
    case dictionaryKeyCannotBeOptional(any Any.Type, String)
    case dictionaryKeyMustBePrimitive(any Any.Type, String)
}

public struct Schema {
    
    internal let types: Array<TypeDescriptor>
    
    internal var storedTables: Array<StoredTable>
    
    private var directTables: Dictionary<ObjectIdentifier, StoredTable>
    
    public init(_ first: any Any.Type, _ others: any Any.Type...) throws(SchemaError) {
        let types = [first] + others
        try self.init(types: types)
    }
    
    internal init(types: Array<any Any.Type>) throws(SchemaError) {
        var unprocessed = types.map { TypeDescriptor.for($0) }
        var seen = Set<TypeDescriptor.ID>()
        
        var types = Array<TypeDescriptor>()
        
        while unprocessed.isEmpty == false {
            // resolve away optionality, so that `T` and `T?` are the same core type
            let type = unprocessed.removeFirst().resolvedTypeDescriptor
            
            guard seen.insert(type.id).inserted == true else { continue }
            if type.isValid == false { throw .unsupportedType(type.rawType) }
            
            // queue transitive types first, so that collections' element types are reached too
            unprocessed.append(contentsOf: type.transitiveTypes)
            
            guard type.isComposite else { continue }

            types.append(type)
        }
        
        if types.isEmpty { throw .emptySchema }
        
        var tables = Array<StoredTable>()
        for type in types {
            tables.append(contentsOf: try StoredTable.tables(for: type))
        }
        
        let tableNames = tables.map(\.defaultTableName)
        if let prefix = tableNames.longestCommonPrefix(), let lastPeriod = prefix.lastIndex(of: ".") {
            let charsToDrop = prefix.distance(from: prefix.startIndex, to: lastPeriod) + 1
            for i in tables.indices {
                let newName = String(tables[i].defaultTableName.dropFirst(charsToDrop))
                tables[i].overrideTableName = newName
            }
        }
        
        self.types = types
        self.storedTables = tables
        self.directTables = tables.keyed(by: \.directTypeDescriptor?.id)
        
        for i in storedTables.indices {
            storedTables[i].resolveStatements(using: self)
        }
        
        self.directTables = self.storedTables.keyed(by: \.directTypeDescriptor?.id)
    }
    
    internal func directTable(for type: ObjectIdentifier) -> StoredTable? { directTables[type] }
    
    /// The tables holding the multi-value fields of the type identified by `type`.
    internal func multiValueTables(for type: ObjectIdentifier) -> Array<StoredTable> {
        storedTables.filter {
            if case .multiValue(let owner, _) = $0.kind { return owner.id == type }
            return false
        }
    }
    
    public var coreTypes: Array<any Any.Type> { types.map(\.rawType) }
    
}
