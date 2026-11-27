//
//  File.swift
//  ORM
//
//  Created by Dave DeLong on 11/22/26.
//

import Foundation
import SQLiteSyntax

internal struct TypeDescriptor: Identifiable {
    
    let id: ObjectIdentifier
    let name: String
    let baseType: any Any.Type
    var isInvalid: Bool
    var isPrimitive: Bool { isAnyPrimitiveType(baseType) }
    var primitiveType: TypeName? {
        guard let p = underlyingPrimitiveType(baseType) else { return nil }
        return p.storageType
    }
    let fields: Array<Field>
    
    var isIdentifiable: Bool { identifierType != nil }
    var identifierType: (any Any.Type)? {
        guard let i = baseType as? any Identifiable.Type else { return nil }
        return i.identifierType
    }
    var idField: Field? { fields.first(where: { $0.name == "id" }) }
    
    init(type: any Any.Type) {
        self.id = ObjectIdentifier(type)
        self.name = String(reflecting: type)
        self.baseType = type
        let pairs = SwiftStorage.fields(of: type)
        self.fields = (pairs ?? []).map { Field(name: $0.0, keyPath: $0.1) }
        self.isInvalid = (pairs == nil)
    }
    
    func validate() throws(SchemaError) {
        if isInvalid { throw .unsupportedType(baseType) }
        if fields.isEmpty { throw .emptyType(baseType) }
        
        for field in fields {
            if field.name == "id" {
                // identifiable
                if let idType = identifierType {
                    guard isAnyPrimitiveType(idType) else { throw .invalidIdentifierType(baseType) }
                    if field.isOptional { throw .identifierCannotBeOptional(baseType) }
                } else {
                    // has a field called "id" but is not Identifiable
                }
            }
            if case .keyed(let keyType) = field.cardinality {
                if isOptional(keyType) { throw .dictionaryKeyCannotBeOptional(baseType, field.name) }
                guard isAnyPrimitiveType(keyType) else { throw .dictionaryKeyMustBePrimitive(baseType, field.name) }
            }
            if field.cardinality != .single {
                if field.isOptional { throw .multiValueFieldsCannotBeOptional(baseType, field.name) }
                if isMultiValue(field.referencedType) { throw .multiValueFieldsCannotBeNested(baseType, field.name) }
                if isOptional(field.referencedType) { throw .multiValueFieldsCannotNestOptionals(baseType, field.name) }
            }
            if field.optionalNesting > 1 { throw .invalidNestedOptional(baseType, field.name) }
        }
        
        /*
         case unsupportedType(any Any.Type)
         case emptyType(any Any.Type)
         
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
         */
    }
}

extension TypeDescriptor {
    
    internal struct Field: Identifiable {
        
        enum Cardinality: Equatable {
            static func ==(lhs: Self, rhs: Self) -> Bool {
                switch (lhs, rhs) {
                    case (.single, .single): return true
                    case (.manyUnordered, .manyUnordered): return true
                    case (.manyOrdered, .manyOrdered): return true
                    case (.keyed(let l), .keyed(let r)): return ObjectIdentifier(l) == ObjectIdentifier(r)
                    default: return false
                }
            }
            
            // ex: var foo: Foo
            case single
            
            // ex: var foo: Set<Foo>
            case manyUnordered
            
            // ex: var foo: Array<Foo>
            case manyOrdered
            
            // ex: var foo: Dictionary<String, Foo>
            case keyed(any Any.Type)
        }
        
        var id: AnyKeyPath { keyPath }
        
        let name: String
        let keyPath: AnyKeyPath
        
        var isOptional: Bool { optionalNesting > 0 }
        let optionalNesting: Int
        let cardinality: Cardinality
        
        var baseType: any Any.Type { keyPath.erasedValueType }
        let referencedType: any Any.Type
        let primitiveType: TypeName?
        
        var transitiveTypes: Array<any Any.Type> {
            switch cardinality {
                case .keyed(let key): return [key, referencedType]
                default: return [referencedType]
            }
        }
        
        init(name: String, keyPath: AnyKeyPath) {
            self.name = name
            self.keyPath = keyPath
            
            let primitiveType = underlyingPrimitiveType(keyPath.erasedValueType)
            
            var valueType = keyPath.erasedValueType
            let (unwrapped, optionalCount) = unwrap(valueType)
            self.optionalNesting = optionalCount
            if isEqual(valueType, unwrapped) == false {
                valueType = unwrapped
            }
            
            if let p = primitiveType {
                self.referencedType = p
                self.primitiveType = p.storageType
                self.cardinality = .single
            } else if let c = valueType as? any SetType.Type {
                self.referencedType = c.elementType
                self.primitiveType = nil
                self.cardinality = .manyUnordered
            } else if let c = valueType as? any ArrayType.Type {
                self.referencedType = c.elementType
                self.primitiveType = nil
                self.cardinality = .manyOrdered
            } else if let c = valueType as? any DictionaryType.Type {
                self.referencedType = c.valueType
                self.primitiveType = nil
                self.cardinality = .keyed(c.keyType)
            } else {
                self.referencedType = valueType
                self.primitiveType = nil
                self.cardinality = .single
            }
        }
        
    }
    
}
