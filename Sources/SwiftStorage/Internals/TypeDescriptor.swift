//
//  File.swift
//  ORM
//
//  Created by Dave DeLong on 11/22/26.
//

import Foundation
import Synchronization
import SQLiteSyntax

internal struct TypeDescriptor: Identifiable, Equatable, Hashable, Sendable {
    
    static func ==(lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    
    private static let types = Mutex<Dictionary<TypeDescriptor.ID, TypeDescriptor>>([:])
    
    static func `for`(_ type: any Any.Type) -> Self {
        let id = ObjectIdentifier(type)
        if let e = types.withLock({ $0[id] }) { return e }

        // Build the descriptor *outside* the lock: constructing a descriptor recursively
        // calls `for(_:)` for its fields and element types, and Mutex is not reentrant.
        let d = TypeDescriptor(type: type)
        return types.withLock { known in
            // another thread may have raced us; keep whichever was stored first
            if let e = known[id] { return e }
            known[id] = d
            return d
        }
    }
    
    indirect enum Kind: Equatable, Hashable, Sendable {
        static func ==(lhs: Self, rhs: Self) -> Bool {
            switch (lhs, rhs) {
                case (.singleValue, .singleValue): return true
                case (.set(let l), .set(let r)): return l == r
                case (.array(let l), .array(let r)): return l == r
                case (.dictionary(let lK, let lV), .dictionary(let rK, let rV)): return lK == rK && lV == rV
                case (.composite(let l), .composite(let r)): return l == r
                case (.unknown, .unknown): return true
                default: return false
            }
        }
        
        case singleValue
        case set(TypeDescriptor)
        case array(TypeDescriptor)
        case dictionary(TypeDescriptor, TypeDescriptor)
        case composite(Array<Field>)
        case unknown
    }
    
    struct Field: Equatable, Hashable, Sendable {
        let name: String
        let keyPath: AnyKeyPath
        let type: TypeDescriptor
        
        init(name: String, keyPath: AnyKeyPath) {
            self.name = name
            self.keyPath = keyPath
            self.type = TypeDescriptor.for(keyPath.erasedValueType)
        }
    }
    
    let id: ObjectIdentifier
    let name: String
    let rawType: any Any.Type
    let kind: Kind
    
    var transitiveTypes: Array<TypeDescriptor> {
        switch kind {
            case .singleValue: return []
            case .set(let e): return [e]
            case .array(let e): return [e]
            case .dictionary(let k, let v): return [k, v]
            case .composite(let f): return f.map(\.type)
            case .unknown: return []
        }
    }
    
    var isValid: Bool {
        if case .unknown = kind { return false }
        return true
    }
    
    let resolvedType: any Any.Type
    
    var resolvedTypeDescriptor: TypeDescriptor {
        if resolvedType == rawType { return self }
        return TypeDescriptor.for(resolvedType)
    }
    
    let optionalNestingLevel: Int
    var isOptional: Bool { optionalNestingLevel > 0 }
    
    var isCollection: Bool {
        switch kind {
            case .set, .array, .dictionary: return true
            default: return false
        }
    }
    
    var isIdentifiable: Bool { idField != nil }
    var isSingleValue: Bool {
        if case .singleValue = kind { return true }
        return false
    }
    var isComposite: Bool {
        if case .composite = kind { return true }
        return false
    }
    var primitiveSingleValueType: (any PrimitiveType.Type)? { resolvedType as? any PrimitiveType.Type }
    
    var fields: Array<Field>? {
        if case .composite(let fields) = kind { return fields }
        return nil
    }
    
    var idField: Field? {
        guard resolvedType is any Identifiable.Type else { return nil }
        guard case .composite(let fields) = kind else { return nil }
        return fields.first(where: { $0.name == "id" })
    }
    
    private init(type: any Any.Type) {
        self.id = ObjectIdentifier(type)
        self.name = String(reflecting: type)
        self.rawType = type
        
        let (o, l) = unwrap(type)
        self.optionalNestingLevel = l
        
        if let p = underlyingPrimitiveType(o) {
            // this normally points to String, Int, etc
            // but will unwrap RawRepresentables to their most primitive RawValue type
            self.kind = .singleValue
            self.resolvedType = p
        } else if let s = o as? any SetType.Type {
            let elementType = TypeDescriptor.for(s.elementType)
            self.kind = .set(elementType)
            self.resolvedType = s
        } else if let a = o as? any ArrayType.Type {
            let elementType = TypeDescriptor.for(a.elementType)
            self.kind = .array(elementType)
            self.resolvedType = a
        } else if let d = o as? any DictionaryType.Type {
            let keyType = TypeDescriptor.for(d.keyType)
            let valueType = TypeDescriptor.for(d.valueType)
            self.kind = .dictionary(keyType, valueType)
            self.resolvedType = d
        } else if let namesAndKeyPaths = SwiftStorage.fields(of: o) {
            let fields = namesAndKeyPaths.map { Field(name: $0, keyPath: $1) }
            self.kind = .composite(fields)
            self.resolvedType = o
        } else {
            self.kind = .unknown
            self.resolvedType = o
        }
    }
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

extension AnyKeyPath: @retroactive @unchecked Sendable { }
