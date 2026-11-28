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
                          body: (UnsafePointer<CChar>, Int, Any.Type, UnsafeRawPointer) -> Bool) -> Bool
