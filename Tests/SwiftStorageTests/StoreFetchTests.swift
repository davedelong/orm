//
//  StoreFetchTests.swift
//  ORM
//
//  Created by Dave DeLong on 12/1/26.
//

import Foundation
import Testing
@testable import SwiftStorage

// Declared at file scope so their table names are stable (see RelationshipTableTests).

struct FetchIntegers: Equatable {
    let int8: Int8
    let int16: Int16
    let int32: Int32
    let int64: Int64
    let int: Int
    let uint8: UInt8
    let uint16: UInt16
    let uint32: UInt32
    let uint64: UInt64
    let uint: UInt

    static let minimums = FetchIntegers(int8: .min, int16: .min, int32: .min, int64: .min, int: .min,
                                        uint8: .min, uint16: .min, uint32: .min, uint64: .min, uint: .min)
    static let maximums = FetchIntegers(int8: .max, int16: .max, int32: .max, int64: .max, int: .max,
                                        uint8: .max, uint16: .max, uint32: .max, uint64: .max, uint: .max)
}

struct FetchMoney: Equatable {
    let amount: Decimal
    let tip: Decimal?
}

struct FetchText: Equatable {
    let string: String
    let character: Character
    let optional: String?
}

/// Has state its initializer and public API don't expose, which fetching must restore anyway.
struct FetchSecretive: Equatable {
    let name: String
    private let secret: Int
    var flag: Bool = true

    var revealed: Int { secret }

    init(name: String, secret: Int) {
        self.name = name
        self.secret = secret
    }
}

struct StoreFetchTests {

    // MARK: - Basic values

    @Test
    func emptyTableFetchesNothing() async throws {
        let store = try Store(schema: try Schema(SaveNote.self))
        #expect(try await store.fetchAll(SaveNote.self).isEmpty)
    }

    @Test
    func fetchesSavedValuesInTheOrderTheyWereSaved() async throws {
        let notes = [
            SaveNote(text: "b", pinned: true, rating: 4.5),
            SaveNote(text: "a", pinned: false, rating: nil),
            SaveNote(text: "c", pinned: false, rating: -1),
        ]
        let store = try Store(schema: try Schema(SaveNote.self))
        try await store.save(notes[0], notes[1])
        try await store.save(notes[2])

        #expect(try await store.fetchAll(SaveNote.self) == notes)
    }

    @Test
    func typeCanBeInferred() async throws {
        let store = try Store(schema: try Schema(SaveNote.self))
        try await store.save(SaveNote(text: "x", pinned: true, rating: nil))
        let notes: Array<SaveNote> = try await store.fetchAll()
        #expect(notes.map(\.text) == ["x"])
    }

    @Test
    func fetchesIdentifiableValues() async throws {
        let people = [
            SavePerson(id: "zed", name: "Zed", nickname: nil),
            SavePerson(id: "ada", name: "Ada", nickname: "Countess"),
        ]
        let store = try Store(schema: try Schema(SavePerson.self))
        try await store.save(people[0], people[1])

        // save order, not id order
        #expect(try await store.fetchAll(SavePerson.self) == people)
    }

    @Test
    func updatedValuesKeepTheirPlace() async throws {
        let store = try Store(schema: try Schema(SavePerson.self))
        try await store.save(SavePerson(id: "a", name: "A", nickname: nil), SavePerson(id: "b", name: "B", nickname: nil))
        try await store.save(SavePerson(id: "a", name: "A2", nickname: "two"))

        #expect(try await store.fetchAll(SavePerson.self) == [
            SavePerson(id: "a", name: "A2", nickname: "two"),
            SavePerson(id: "b", name: "B", nickname: nil),
        ])
    }

    @Test
    func fetchesOnlyTheRequestedType() async throws {
        let store = try Store(schema: try Schema(SaveNote.self, SavePerson.self))
        try await store.save(SaveNote(text: "n", pinned: false, rating: nil), SavePerson(id: "p", name: "P", nickname: nil))

        #expect(try await store.fetchAll(SaveNote.self).count == 1)
        #expect(try await store.fetchAll(SavePerson.self).count == 1)
    }

    @Test
    func fetchesRowsWrittenOutsideTheStore() async throws {
        let store = try Store(schema: try Schema(SaveNote.self))
        try await store.rows("INSERT INTO Q_SaveNote (id, text, pinned, rating) VALUES (7, 'by hand', 1, 2.5)")

        #expect(try await store.fetchAll(SaveNote.self) == [SaveNote(text: "by hand", pinned: true, rating: 2.5)])
    }

    @Test
    func fetchesFromAReopenedFile() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "store.sqlite")

        let person = SavePerson(id: "ada", name: "Ada", nickname: nil)
        try await Store(schema: try Schema(SavePerson.self), location: .file(url)).save(person)

        let reopened = try Store(schema: try Schema(SavePerson.self), location: .file(url))
        #expect(try await reopened.fetchAll(SavePerson.self) == [person])
    }

    // MARK: - Round-tripping primitives

    @Test
    func everyPrimitiveTypeRoundTrips() async throws {
        let values = [
            SavePrimitives(bool: true, int8: -8, int: 42, uint64: .max, float: 0.1, double: .pi,
                           date: Date(timeIntervalSince1970: 1_234_567_890.5), character: "x", string: "hi\0there",
                           uuid: UUID(), url: URL(string: "https://example.com/a?b=c#d")!, data: Data([0, 1, 255]),
                           mood: .grumpy, priority: .high, missing: 3),
            SavePrimitives(bool: false, int8: 0, int: 0, uint64: 0, float: -0, double: -1e300,
                           date: Date(timeIntervalSince1970: -1), character: "é", string: "",
                           uuid: UUID(), url: URL(fileURLWithPath: "/tmp/a b"), data: Data(),
                           mood: .happy, priority: nil, missing: nil),
        ]
        let store = try Store(schema: try Schema(SavePrimitives.self))
        try await store.save(values[0], values[1])

        #expect(try await store.fetchAll(SavePrimitives.self) == values)
    }

    @Test
    func integerExtremesRoundTrip() async throws {
        let store = try Store(schema: try Schema(FetchIntegers.self))
        try await store.save(FetchIntegers.minimums, FetchIntegers.maximums)
        #expect(try await store.fetchAll(FetchIntegers.self) == [.minimums, .maximums])
    }

    @Test
    func decimalsKeepTheirPrecision() async throws {
        let values = [
            FetchMoney(amount: Decimal(string: "0.1")!, tip: Decimal(string: "12345678901234567890.123456789")!),
            FetchMoney(amount: Decimal(string: "-42")!, tip: nil),
        ]
        let store = try Store(schema: try Schema(FetchMoney.self))
        try await store.save(values[0], values[1])
        #expect(try await store.fetchAll(FetchMoney.self) == values)
    }

    @Test
    func textRoundTrips() async throws {
        let values = [
            FetchText(string: "👨‍👩‍👧 family", character: "👨‍👩‍👧", optional: "\0"),
            FetchText(string: "e\u{301}", character: "e\u{301}", optional: nil),
        ]
        let store = try Store(schema: try Schema(FetchText.self))
        try await store.save(values[0], values[1])
        #expect(try await store.fetchAll(FetchText.self) == values)
    }

    @Test
    func privateAndDefaultedFieldsAreRestored() async throws {
        var value = FetchSecretive(name: "n", secret: 99)
        value.flag = false
        let store = try Store(schema: try Schema(FetchSecretive.self))
        try await store.save(value)

        let fetched = try #require(try await store.fetchAll(FetchSecretive.self).first)
        #expect(fetched.revealed == 99)
        #expect(fetched.flag == false)
        #expect(fetched == value)
    }

    // MARK: - Errors

    @Test
    func typeNotInSchemaThrows() async throws {
        let store = try Store(schema: try Schema(SaveNote.self))
        await #expect {
            _ = try await store.fetchAll(SavePerson.self)
        } throws: { error in
            guard case .typeNotPartOfSchema(let type) = error as? StoreError else { return false }
            return type == SavePerson.self
        }
    }

    @Test
    func primitiveTypeIsNotPartOfSchema() async throws {
        let store = try Store(schema: try Schema(SaveNote.self))
        await #expect(throws: StoreError.self) { _ = try await store.fetchAll(String.self) }
    }

    @Test
    func optionalTypeIsNotPartOfSchema() async throws {
        let store = try Store(schema: try Schema(SaveNote.self))
        await #expect(throws: StoreError.self) { _ = try await store.fetchAll(Optional<SaveNote>.self) }
    }

    @Test
    func outOfRangeIntegerIsUnreadable() async throws {
        let store = try Store(schema: try Schema(FetchIntegers.self))
        try await store.rows("""
            INSERT INTO Q_FetchIntegers (id, int8, int16, int32, int64, "int", uint8, uint16, uint32, uint64, uint)
            VALUES (1, 1000, 0, 0, 0, 0, 0, 0, 0, 0, 0)
            """)

        await #expect {
            _ = try await store.fetchAll(FetchIntegers.self)
        } throws: { error in
            guard case .unreadableValue(_, let field) = error as? StoreError else { return false }
            return field == "int8"
        }
    }

    @Test
    func malformedTextIsUnreadable() async throws {
        let store = try Store(schema: try Schema(SavePrimitives.self))
        let value = SavePrimitives(bool: true, int8: 0, int: 0, uint64: 0, float: 0, double: 0, date: Date(), character: "x",
                                   string: "", uuid: UUID(), url: URL(string: "a:b")!, data: Data(), mood: .happy, priority: nil, missing: nil)
        try await store.save(value)
        try await store.rows("UPDATE Q_SavePrimitives SET uuid = 'not a uuid'")

        await #expect {
            _ = try await store.fetchAll(SavePrimitives.self)
        } throws: { error in
            guard case .unreadableValue(_, let field) = error as? StoreError else { return false }
            return field == "uuid"
        }
    }

    @Test
    func unknownEnumCaseIsUnreadable() async throws {
        let store = try Store(schema: try Schema(SavePrimitives.self))
        let value = SavePrimitives(bool: true, int8: 0, int: 0, uint64: 0, float: 0, double: 0, date: Date(), character: "x",
                                   string: "", uuid: UUID(), url: URL(string: "a:b")!, data: Data(), mood: .happy, priority: nil, missing: nil)
        try await store.save(value)
        try await store.rows("UPDATE Q_SavePrimitives SET mood = 'ecstatic', priority = 5")

        await #expect {
            _ = try await store.fetchAll(SavePrimitives.self)
        } throws: { error in
            guard case .unreadableValue(_, let field) = error as? StoreError else { return false }
            return field == "mood"
        }
    }

    // MARK: - Decoding

    @Test
    func decodingInvertsEncoding() throws {
        let uuid = UUID()
        let cases: Array<(Any, Any.Type)> = [
            (true, Bool.self), (Int8.min, Int8.self), (UInt64.max, UInt64.self), (UInt.max, UInt.self),
            (Float(1.5), Float.self), (Date(timeIntervalSince1970: 86400), Date.self),
            (Decimal(string: "0.1")!, Decimal.self), (Character("é"), Character.self),
            (uuid, UUID.self), (URL(string: "https://example.com")!, URL.self), (Data([1, 2]), Data.self),
            (SaveMood.grumpy, SaveMood.self), (SavePriority.high, SavePriority.self),
        ]
        for (value, type) in cases {
            let stored = try #require(SQLiteValue(primitive: value))
            let decoded = try #require(stored.decode(as: type), "\(type)")
            #expect(SQLiteValue(primitive: decoded) == stored, "\(type)")
            #expect(Swift.type(of: decoded) == type, "\(type)")
        }
    }

    @Test
    func nullDecodesOnlyAsOptional() throws {
        let decoded = try #require(SQLiteValue.null.decode(as: Optional<Int>.self))
        #expect((decoded as? Optional<Int>) == .some(nil))
        #expect(SQLiteValue.null.decode(as: Int.self) == nil)
    }

    @Test
    func mismatchedStorageClassesDontDecode() throws {
        #expect(SQLiteValue.text("1").decode(as: Int.self) == nil)
        #expect(SQLiteValue.integer(1).decode(as: String.self) == nil)
        #expect(SQLiteValue.integer(2).decode(as: Bool.self) == nil)
        #expect(SQLiteValue.text("ab").decode(as: Character.self) == nil)
        #expect(SQLiteValue.integer(-1).decode(as: UInt8.self) == nil)
    }
}
