//
//  File.swift
//
//
//  Created by Dave DeLong on 6/8/24.
//

import Foundation

enum FieldError: Error {
    case unsupportedType(any Any.Type)
}

func fields(of type: any Any.Type) -> Array<(String, AnyKeyPath)>? {
    _openExistential(type, do: fields(of:))
}

func fields<T>(of type: T.Type = T.self) -> Array<(String, PartialKeyPath<T>)>? {
    var all = Array<(String, PartialKeyPath<T>)>()
    let ok = enumerateFields(of: type, using: {
        all.append(($0, $1))
    })
    return ok ? all : nil
}

func enumerateFields<T>(of type: T.Type = T.self, using block: (String, PartialKeyPath<T>) -> Void) -> Bool {
    var options: EachFieldOptions = [.ignoreUnknown]
    return forEachFieldWithKeyPath(of: type, options: &options, body: { label, keyPath in
        let string = String(cString: label)
        block(string, keyPath)
        return true
    })
}

extension AnyKeyPath {
    internal var erasedRootType: any Any.Type { type(of: self).rootType }
    internal var erasedValueType: any Any.Type { type(of: self).valueType }
}

struct Field {
    let name: String
    let offset: Int
    let type: Any.Type
}

func storedFields(of type: Any.Type) throws -> [Field] {
    var fields: [Field] = []
    var options: EachFieldOptions = []
    let ok = forEachField(of: type, options: &options) { name, offset, fieldType, kind in
        fields.append(Field(name: String(cString: name), offset: offset, type: fieldType))
        return true
    }
    guard ok else { throw ConstructionError.noReflectionMetadata(type) }
    return fields
}

internal struct EachFieldOptions: OptionSet {
    static let classType = Self(rawValue: 1 << 0)
    static let ignoreUnknown = Self(rawValue: 1 << 1)
    
    let rawValue: UInt32
    
    init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

// the original is technically an enum, but they're bitwise compatible
internal struct MetadataKind: RawRepresentable {
    // With "flags":
    // runtimePrivate = 0x100
    // nonHeap = 0x200
    // nonType = 0x400
    
    static let `class` = Self(rawValue: 0)
    static let `struct` = Self(rawValue: 0x200)                     // 0 | nonHeap
    static let `enum` = Self(rawValue: 0x201)                       // 1 | nonHeap
    static let optional = Self(rawValue: 0x202)                     // 2 | nonHeap
    static let foreignClass = Self(rawValue: 0x203)                 // 3 | nonHeap
    static let opaque = Self(rawValue: 0x300)                       // 0 | runtimePrivate | nonHeap
    static let tuple = Self(rawValue: 0x301)                        // 1 | runtimePrivate | nonHeap
    static let function = Self(rawValue: 0x302)                     // 2 | runtimePrivate | nonHeap
    static let existential = Self(rawValue: 0x303)                  // 3 | runtimePrivate | nonHeap
    static let metatype = Self(rawValue: 0x304)                     // 4 | runtimePrivate | nonHeap
    static let objcClassWrapper = Self(rawValue: 0x305)             // 5 | runtimePrivate | nonHeap
    static let existentialMetatype = Self(rawValue: 0x306)          // 6 | runtimePrivate | nonHeap
    static let heapLocalVariable = Self(rawValue: 0x400)            // 0 | nonType
    static let heapGenericLocalVariable = Self(rawValue: 0x500)     // 0 | nonType | runtimePrivate
    static let errorObject = Self(rawValue: 0x501)                  // 1 | nonType | runtimePrivate
    static let unknown = Self(rawValue: 0xffff)
    
    let rawValue: UInt
}

@discardableResult
@_silgen_name("$ss24_forEachFieldWithKeyPath2of7options4bodySbxm_s01_bC7OptionsVSbSPys4Int8VG_s07PartialeF0CyxGtXEtlF")
private func forEachFieldWithKeyPath<Root>(of type: Root.Type,
                                           options: inout EachFieldOptions,
                                           body: (UnsafePointer<CChar>, PartialKeyPath<Root>) -> Bool) -> Bool



// libswiftCore: Swift._forEachField(of:options:body:)
// _EachFieldOptions and _MetadataKind are non-frozen stdlib types, so both are passed
// indirectly: options as a pointer to its UInt32 raw value, the kind as a pointer.
@discardableResult
@_silgen_name("$ss13_forEachField2of7options4bodySbypXp_s01_bC7OptionsVSbSPys4Int8VG_SiypXps13_MetadataKindOtXEtF")
private func forEachField(of type: Any.Type,
                          options: inout EachFieldOptions,
                          body: (UnsafePointer<CChar>, Int, Any.Type, MetadataKind) -> Bool) -> Bool
