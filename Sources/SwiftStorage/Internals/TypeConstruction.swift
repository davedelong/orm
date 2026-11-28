//
//  File.swift
//  ORM
//
//  Created by Dave DeLong on 11/27/26.
//

import Darwin
import Foundation

enum ConstructionError: Error, CustomStringConvertible {
    case notAStruct(Any.Type)
    case noReflectionMetadata(Any.Type)
    case missingValue(field: String)
    case typeMismatch(field: String, expected: Any.Type, got: Any.Type)
    case unexpectedValues(Set<String>)
    var description: String {
        switch self {
            case .notAStruct(let t): "\(t) is not a struct"
            case .noReflectionMetadata(let t): "\(t) has no reflection metadata"
            case .missingValue(let f): "missing value for \(f)"
            case .typeMismatch(let f, let e, let g): "\(f): expected \(e), got \(g)"
            case .unexpectedValues(let s): "no stored fields named \(s.sorted())"
        }
    }
}

/// Writes `value` into uninitialized memory at `p` as `fieldType`, using `as?` so that
/// e.g. an `Int` can fill an `Int?` field. Returns a closure that deinitializes it.
func initializeField(_ p: UnsafeMutableRawPointer, as fieldType: Any.Type, with value: Any, name: String) throws -> () -> Void {
    func go<F>(_: F.Type) throws -> () -> Void {
        guard let v = value as? F else {
            throw ConstructionError.typeMismatch(field: name, expected: F.self, got: Swift.type(of: value))
        }
        let typed = p.assumingMemoryBound(to: F.self)
        typed.initialize(to: v)
        return { typed.deinitialize(count: 1) }
    }
    return try _openExistential(fieldType, do: go)
}

func construct(_ type: Any.Type, values: [String: Any]) throws -> Any {
    func go<T>(_: T.Type) throws -> Any {
        let fields = try storedFields(of: T.self)
        let extra = Set(values.keys).subtracting(fields.map(\.name))
        guard extra.isEmpty else { throw ConstructionError.unexpectedValues(extra) }
        
        let storage = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { storage.deallocate() }
        let raw = UnsafeMutableRawPointer(storage)
        var cleanups: [() -> Void] = []
        do {
            for field in fields {
                guard let value = values[field.name] else { throw ConstructionError.missingValue(field: field.name) }
                cleanups.append(try initializeField(raw + field.offset, as: field.type, with: value, name: field.name))
            }
        } catch {
            cleanups.forEach { $0() }   // undo partial initialization so nothing leaks
            throw error
        }
        return storage.move()          // every field is initialized: the T is now whole
    }
    guard _isStruct(type) else { throw ConstructionError.notAStruct(type) }
    return try _openExistential(type, do: go)
}

func _isStruct(_ t: Any.Type) -> Bool {
    // MetadataKind for struct is 0x200
    unsafeBitCast(t, to: UnsafePointer<Int>.self).pointee == 0x200
}

enum TypeConstruction {
    
    final class Tracker {
        nonisolated(unsafe) static var live = 0
        init() { Tracker.live += 1 }
        deinit { Tracker.live -= 1 }
    }
    
    static func run() async throws {
        setvbuf(stdout, nil, _IONBF, 0)
        // ---------- tests ----------
        struct Address { var city: String; var zip: Int }
        @propertyWrapper struct Clamped { var wrappedValue: Int }
        struct User {
            let id: Int64
            var name: String = "anon"
            var email: String?
            var tags: [String]
            var address: Address
            private var secret: Double
            var flag: Bool
            var tracker: Tracker
            @Clamped var score: Int
            func reveal() -> Double { secret }
        }
        struct Box<T> { var a: UInt8; var value: T; var b: UInt8 }
        
        print("fields:", try storedFields(of: User.self).map { "\($0.name)@\($0.offset): \($0.type)" })
        
        let u = try construct(User.self, values: [
            "id": Int64(7), "name": "Dave", "email": "d@example.com", "tags": ["a", "b"],
            "address": Address(city: "SLC", zip: 84101), "secret": 3.14, "flag": true,
            "tracker": Tracker(), "_score": Clamped(wrappedValue: 99),
        ]) as! User
        print(u.id, u.name, u.email as Any, u.tags, u.address, u.reveal(), u.flag, u.score, "live trackers:", Tracker.live)
        
        let b = try construct(Box<String>.self, values: ["a": UInt8(1), "value": "generic", "b": UInt8(2)]) as! Box<String>
        print(b)
        
        for bad: [String: Any] in [["id": 1], ["id": "x"], ["bogus": 1]] {
            do { _ = try construct(User.self, values: bad) } catch { print("error:", error) }
        }
        // partial-init cleanup: tracker written, then a later field missing
        do {
            var v: [String: Any] = ["id": Int64(1), "name": "n", "email": nil as String? as Any, "tags": [String](),
                                    "address": Address(city: "", zip: 0), "secret": 0.0, "flag": false, "tracker": Tracker()]
            _ = try construct(User.self, values: v); v = [:]
        } catch { print("error:", error) }
        print("live trackers after failed construct (expect 1 = u's):", Tracker.live)
        do { _ = try construct(Int.self, values: [:]) } catch { print("error:", error) }
    }
}
