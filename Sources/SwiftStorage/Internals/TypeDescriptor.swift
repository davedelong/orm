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
    let baseType: any Any.Type
    var fields: Array<Field>
    
    init(type: any Any.Type) {
        self.id = ObjectIdentifier(type)
        self.baseType = type
        let pairs = SwiftStorage.fields(of: type)
        self.fields = pairs.map { Field(name: $0.0, keyPath: $0.1) }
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
        
        let isOptional: Bool
        let cardinality: Cardinality
        
        let referencedType: any Any.Type
        let primitiveType: TypeName?
        
        var transitiveTypes: Array<any Any.Type> {
            switch cardinality {
                case .single: return []
                case .manyUnordered: return [referencedType]
                case .manyOrdered: return [referencedType]
                case .keyed(let key): return [key, referencedType]
            }
        }
        
        init(name: String, keyPath: AnyKeyPath) {
            self.name = name
            self.keyPath = keyPath
            
            let primitiveType = underlyingPrimitiveType(keyPath.erasedValueType)
            
            var valueType = keyPath.erasedValueType
            if let o = valueType as? any OptionalType.Type {
                self.isOptional = true
                valueType = o.wrappedType
            } else {
                self.isOptional = false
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
