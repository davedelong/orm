//
//  StoreTests.swift
//  ORM
//
//  Created by Dave DeLong on 11/27/26.
//

import Foundation
import Testing
@testable import SwiftStorage
import SQLiteSyntax

// Declared at file scope (and not fileprivate) so that `String(reflecting:)`,
// and therefore the generated table names, is stable and readable.
struct StorePerson: Identifiable {
    let id: Int
    let name: String
    let nickname: String?
}

struct StoreNote {
    let text: String
    let pinned: Bool
}

struct StoreTagged {
    let title: String
    let tags: Set<Int>
}

struct StoreLabeled {
    let title: String
    let labels: Set<String>
}

struct StoreTests {

    // MARK: - Store

    @Test
    func createStoreWithSingleType() throws {
        let schema = try Schema(StoreNote.self)
        let types = schema.coreTypes.map(ObjectIdentifier.init)
        _ = try Store(schema: schema)

        #expect(types == [ObjectIdentifier(StoreNote.self)])
    }

    @Test
    func createStoreWithMultipleTypes() throws {
        let schema = try Schema(StorePerson.self, StoreNote.self)
        let types = Set(schema.coreTypes.map(ObjectIdentifier.init))
        _ = try Store(schema: schema)

        #expect(types == [ObjectIdentifier(StorePerson.self), ObjectIdentifier(StoreNote.self)])
    }

    @Test
    func createStoreWithMultiValueField() throws {
        // multi-value fields don't (yet) produce columns, but they shouldn't prevent store creation
        let schema = try Schema(StoreTagged.self)
        _ = try Store(schema: schema)
    }

    @Test
    func createStoreWithStringSetField() throws {
        // `String` is a `Sequence`, but must not be treated as a nested multi-value
        let schema = try Schema(StoreLabeled.self)
        _ = try Store(schema: schema)
    }

    // MARK: - Validation
    // Schema construction doesn't validate fields; creating the Store does.

    @Test func emptyType() {
        struct S { }
        expectStore(for: S.self, toThrow: .emptyType(S.self))
    }

    @Test func invalidIDType() {
        struct S: Identifiable {
            let id: ID
        }
        struct ID: Hashable { }
        expectStore(for: S.self, toThrow: .invalidIdentifierType(S.self))
    }

    @Test func optionalIDType() {
        struct S: Identifiable {
            let id: String?
        }
        expectStore(for: S.self, toThrow: .identifierCannotBeOptional(S.self))
    }

    @Test func nestedOptional() {
        struct S {
            let name: String??
        }
        expectStore(for: S.self, toThrow: .invalidNestedOptional(S.self, "name"))
    }

    @Test func optionalSet() {
        struct S {
            var names: Set<String>?
        }
        expectStore(for: S.self, toThrow: .multiValueFieldsCannotBeOptional(S.self, "names"))
    }

    @Test func nestedSet() {
        struct S {
            var names: Set<Set<String>>
        }
        expectStore(for: S.self, toThrow: .multiValueFieldsCannotBeNested(S.self, "names"))
    }

    @Test func nestedOptionalsSet() {
        struct S {
            var names: Set<String?>
        }
        expectStore(for: S.self, toThrow: .multiValueFieldsCannotNestOptionals(S.self, "names"))
    }

    @Test func optionalKeys() {
        struct S {
            var names: Dictionary<String?, String>
        }
        expectStore(for: S.self, toThrow: .dictionaryKeyCannotBeOptional(S.self, "names"))
    }

    @Test func primitiveKeys() {
        struct S {
            var names: Dictionary<A, String>
        }
        struct A: Hashable {
            let a: String
        }
        expectStore(for: S.self, toThrow: .dictionaryKeyMustBePrimitive(S.self, "names"))
    }

    // MARK: - Table generation

    @Test
    func identifiableTypeTable() throws {
        let table = try SwiftStorage.StoredTable(type: TypeDescriptor(type: StorePerson.self))

        #expect(table.name.value == "Q_SwiftStorageTests.StorePerson")

        let columns = try columnDefinitions(of: table)
        #expect(columns.map { $0.name.value } == ["id", "name", "nickname"])
    }

    @Test
    func unidentifiedTypeTable() throws {
        let table = try SwiftStorage.StoredTable(type: TypeDescriptor(type: StoreNote.self))

        let columns = try columnDefinitions(of: table)
        #expect(columns.map { $0.name.value } == ["id", "text", "pinned"])
    }

    @Test
    func idColumnIsMovedFirst() throws {
        struct Late: Identifiable {
            let name: String
            let id: String
        }
        let table = try SwiftStorage.StoredTable(type: TypeDescriptor(type: Late.self))
        let columns = try columnDefinitions(of: table)
        #expect(columns.first?.name.value == "id")
    }

    @Test
    func createTableSQL() throws {
        let table = try SwiftStorage.StoredTable(type: TypeDescriptor(type: StorePerson.self))
        let sql = try table.create.sql()

        #expect(sql.hasPrefix("CREATE TABLE IF NOT EXISTS"))
        #expect(sql.contains("Q_SwiftStorageTests.StorePerson"))
        #expect(sql.contains("PRIMARY KEY"))
        #expect(sql.contains("NOT NULL"))
        #expect(sql.hasSuffix("STRICT"))
    }

    @Test
    func dropTableSQL() throws {
        let table = try SwiftStorage.StoredTable(type: TypeDescriptor(type: StoreNote.self))
        let sql = try table.drop.sql()

        #expect(sql.hasPrefix("DROP TABLE IF EXISTS"))
        #expect(sql.contains("Q_SwiftStorageTests.StoreNote"))
    }

    @Test
    func tableRejectsEmptyType() {
        struct Empty { }
        #expect(throws: SchemaError.emptyType(Empty.self)) {
            try SwiftStorage.StoredTable(type: TypeDescriptor(type: Empty.self))
        }
    }

    @Test
    func tableRejectsClass() {
        class C { var a = "" }
        #expect(throws: SchemaError.unsupportedType(C.self)) {
            try SwiftStorage.StoredTable(type: TypeDescriptor(type: C.self))
        }
    }

    // MARK: - Helpers

    /// Asserts that `type` produces a `Schema` without error, but that creating a `Store` from it throws `expected`.
    private func expectStore(for type: any Any.Type, toThrow expected: SchemaError, sourceLocation: SourceLocation = #_sourceLocation) {
        let schema: SwiftStorage.Schema
        do {
            schema = try Schema(type)
        } catch {
            Issue.record("Schema construction should not validate fields, but threw \(error)", sourceLocation: sourceLocation)
            return
        }
        // `Schema` isn't Sendable, so it can't be captured by `#expect(throws:)` and then sent to the actor
        do {
            _ = try Store(schema: schema)
            Issue.record("Expected Store creation to throw \(expected)", sourceLocation: sourceLocation)
        } catch {
            #expect(error == expected, sourceLocation: sourceLocation)
        }
    }

    private func columnDefinitions(of table: SwiftStorage.StoredTable) throws -> Array<ColumnDefinition> {
        guard case .columns(let columns, _, _) = table.create.definition else {
            Issue.record("Expected a column-based table definition")
            return []
        }
        return Array(columns)
    }

}
