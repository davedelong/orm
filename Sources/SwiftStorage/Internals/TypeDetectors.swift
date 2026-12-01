//
//  TypeDetectors.swift
//  ORM
//
//  Created by Dave DeLong on 3/13/25.
//

import Foundation
import SQLiteSyntax
import Synchronization

func isEqual(_ t1: any Any.Type, _ t2: any Any.Type) -> Bool {
    ObjectIdentifier(t1) == ObjectIdentifier(t2)
}

// MARK: - Primitives
private let primitiveTypeLock = Mutex<Dictionary<ObjectIdentifier, (any PrimitiveType.Type)?>>([:])

internal protocol PrimitiveType {
    static var storageType: TypeName { get }
}

func isAnyPrimitiveType(_ t: any Any.Type) -> Bool {
    underlyingPrimitiveType(t) != nil
}

func underlyingPrimitiveType(_ t: any Any.Type) -> (any PrimitiveType.Type)? {
    return primitiveTypeLock.withLock { cache in
        let id = ObjectIdentifier(t)
        if let e = cache[id] { return e }
        let v = _getPrimitive(t)
        cache[id] = v
        return v
    }
}

private func _getPrimitive(_ t: any Any.Type) -> (any PrimitiveType.Type)? {
    if let o = t as? any OptionalType.Type {
        return _getPrimitive(o.wrappedType)
    }
    if let r = t as? any RawRepresentable.Type {
        return _getPrimitive(r.rawValueType)
    }
    if let p = t as? any PrimitiveType.Type {
        return p
    }
    return nil
}


// MARK: Integer-backed Primitives

extension Bool: PrimitiveType {
    static var storageType: TypeName { .integer }
}
extension Int8: PrimitiveType {
    static var storageType: TypeName { .integer }
}
extension Int16: PrimitiveType {
    static var storageType: TypeName { .integer }
}
extension Int32: PrimitiveType {
    static var storageType: TypeName { .integer }
}
extension Int64: PrimitiveType {
    static var storageType: TypeName { .integer }
}
extension Int: PrimitiveType {
    static var storageType: TypeName { .integer }
}
extension UInt8: PrimitiveType {
    static var storageType: TypeName { .integer }
}
extension UInt16: PrimitiveType {
    static var storageType: TypeName { .integer }
}
extension UInt32: PrimitiveType {
    static var storageType: TypeName { .integer }
}
extension UInt64: PrimitiveType {
    static var storageType: TypeName { .integer }
}
extension UInt: PrimitiveType {
    static var storageType: TypeName { .integer }
}

// MARK: Real-backed primitives

extension Float: PrimitiveType {
    static var storageType: TypeName { .real }
}
extension Double: PrimitiveType {
    static var storageType: TypeName { .real }
}
extension Date: PrimitiveType {
    static var storageType: TypeName { .real }
}

// MARK: Text-backed primitives

extension Character: PrimitiveType {
    static var storageType: TypeName { .text }
}
extension String: PrimitiveType {
    static var storageType: TypeName { .text}
}
extension UUID: PrimitiveType {
    static var storageType: TypeName { .text }
}
extension URL: PrimitiveType {
    static var storageType: TypeName { .text }
}
extension Decimal: PrimitiveType {
    // storing a Decimal as REAL/NUMERIC can be lossy
    static var storageType: TypeName { .text }
}

// MARK: Blob-backed primitives

extension Data: PrimitiveType {
    static var storageType: TypeName { .blob }
}

extension RawRepresentable {
    static var rawValueType: Any.Type { RawValue.self }
}

// MARK: - Identifiable

extension Identifiable {
    static var identifierType: any Any.Type { ID.self }
}

// MARK: - Optionals

func isOptional(_ t: any Any.Type) -> Bool { t is any OptionalType.Type }

func isNil(_ t: Any) -> Bool {
    guard let optional = t as? OptionalType else { return false }
    guard let inner = optional.wrappedValue else { return true }
    return isNil(inner)
}

func unwrap(_ t: any Any.Type) -> (any Any.Type, Int) {
    var t1 = t
    var c = 0
    while let o = t1 as? any OptionalType.Type {
        t1 = o.wrappedType
        c += 1
    }
    return (t1, c)
}

func unwrap(_ t: Any) -> Any? {
    guard let opt = t as? OptionalType else { return t }
    guard let inner = opt.wrappedValue else { return nil }
    return unwrap(inner)
}

internal protocol OptionalType {
    static var wrappedType: Any.Type { get }
    static var nilValue: Any { get }
    var wrappedValue: Any? { get }
    var isNull: Bool { get }
}

extension Optional: OptionalType {
    static var wrappedType: any Any.Type { Wrapped.self }
    static var nilValue: Any { Optional<Wrapped>.none as Any }
    var wrappedValue: Any? { self }
    var isNull: Bool {
        if case .none = self { return true }
        return false
    }
}

extension Optional: PrimitiveType where Wrapped: PrimitiveType {
    static var storageType: TypeName { Wrapped.storageType }
    static var isOptional: Bool { true }
}

// MARK: - Collections

// Primitive types (String, Data, …) may conform to Sequence, but they're stored
// as a single value and so are never multi-value.
func isMultiValue(_ t: any Any.Type) -> Bool {
    if isAnyPrimitiveType(t) { return false }
    return t is any Sequence.Type
}

// The `make` functions build a typed collection from erased elements, returning nil if any element is the wrong type.

internal protocol ArrayType {
    static var elementType: Any.Type { get }
    static func make(from elements: Array<Any>) -> Any?
    var anyElements: Array<Any> { get }
}

internal protocol SetType {
    static var elementType: Any.Type { get }
    static func make(from elements: Array<Any>) -> Any?
    var anyElements: Array<Any> { get }
}

internal protocol DictionaryType {
    static var keyType: Any.Type { get }
    static var valueType: Any.Type { get }
    static func make(from pairs: Array<(Any, Any)>) -> Any?
    var anyPairs: Array<(key: Any, value: Any)> { get }
}

extension Array: ArrayType {
    static var elementType: any Any.Type { Element.self }
    static func make(from elements: Array<Any>) -> Any? {
        let typed = elements.compactMap { $0 as? Element }
        return typed.count == elements.count ? typed : nil
    }
    var anyElements: Array<Any> { map { $0 } }
}

extension Set: SetType {
    static var elementType: any Any.Type { Element.self }
    static func make(from elements: Array<Any>) -> Any? {
        let typed = elements.compactMap { $0 as? Element }
        return typed.count == elements.count ? Set(typed) : nil
    }
    var anyElements: Array<Any> { map { $0 } }
}

extension Dictionary: DictionaryType {
    static var keyType: Any.Type { Key.self }
    static var valueType: any Any.Type { Value.self }
    static func make(from pairs: Array<(Any, Any)>) -> Any? {
        let typed = pairs.compactMap { pair -> (Key, Value)? in
            guard let key = pair.0 as? Key, let value = pair.1 as? Value else { return nil }
            return (key, value)
        }
        guard typed.count == pairs.count else { return nil }
        // the join table's primary key makes keys unique, so there's nothing to merge
        return Dictionary(typed, uniquingKeysWith: { first, _ in first })
    }
    var anyPairs: Array<(key: Any, value: Any)> { map { ($0.key, $0.value) } }
}
