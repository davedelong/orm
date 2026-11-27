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

    // MARK: - Table generation

    @Test
    func identifiableTypeTable() throws {
        let table = try SwiftStorage.Table(type: TypeDescriptor(type: StorePerson.self))

        #expect(table.name.value == "SS_SwiftStorageTests.StorePerson")

        let columns = try columnDefinitions(of: table)
        #expect(columns.map { $0.name.value } == ["id", "name", "nickname"])
    }

    @Test
    func unidentifiedTypeTable() throws {
        let table = try SwiftStorage.Table(type: TypeDescriptor(type: StoreNote.self))

        let columns = try columnDefinitions(of: table)
        #expect(columns.map { $0.name.value } == ["id", "text", "pinned"])
    }

    @Test
    func idColumnIsMovedFirst() throws {
        struct Late: Identifiable {
            let name: String
            let id: String
        }
        let table = try SwiftStorage.Table(type: TypeDescriptor(type: Late.self))
        let columns = try columnDefinitions(of: table)
        #expect(columns.first?.name.value == "id")
    }

    @Test
    func createTableSQL() throws {
        let table = try SwiftStorage.Table(type: TypeDescriptor(type: StorePerson.self))
        let sql = try table.create.sql()

        #expect(sql.hasPrefix("CREATE TABLE IF NOT EXISTS"))
        #expect(sql.contains("SS_SwiftStorageTests.StorePerson"))
        #expect(sql.contains("PRIMARY KEY"))
        #expect(sql.contains("NOT NULL"))
        #expect(sql.hasSuffix("STRICT"))
    }

    @Test
    func dropTableSQL() throws {
        let table = try SwiftStorage.Table(type: TypeDescriptor(type: StoreNote.self))
        let sql = try table.drop.sql()

        #expect(sql.hasPrefix("DROP TABLE IF EXISTS"))
        #expect(sql.contains("SS_SwiftStorageTests.StoreNote"))
    }

    @Test
    func tableRejectsEmptyType() {
        struct Empty { }
        #expect(throws: SchemaError.emptyType(Empty.self)) {
            try SwiftStorage.Table(type: TypeDescriptor(type: Empty.self))
        }
    }

    @Test
    func tableRejectsClass() {
        class C { var a = "" }
        #expect(throws: SchemaError.unsupportedType(C.self)) {
            try SwiftStorage.Table(type: TypeDescriptor(type: C.self))
        }
    }

    // MARK: - Helpers

    private func columnDefinitions(of table: SwiftStorage.Table) throws -> Array<ColumnDefinition> {
        guard case .columns(let columns, _, _) = table.create.definition else {
            Issue.record("Expected a column-based table definition")
            return []
        }
        return Array(columns)
    }

}
