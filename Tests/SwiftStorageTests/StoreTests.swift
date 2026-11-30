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
import SQLite3

struct StoreTests {
    
    @Test
    func createStoreWithSingleType() throws {
        let schema = try Schema(SchemaNote.self)
        let types = schema.coreTypes.map(ObjectIdentifier.init)
        _ = try Store(schema: schema)
        
        #expect(types == [ObjectIdentifier(SchemaNote.self)])
    }
    
    @Test
    func createStoreWithMultipleTypes() throws {
        let schema = try Schema(SchemaPerson.self, SchemaNote.self)
        let types = Set(schema.coreTypes.map(ObjectIdentifier.init))
        _ = try Store(schema: schema)
        
        #expect(types == [ObjectIdentifier(SchemaPerson.self), ObjectIdentifier(SchemaNote.self)])
    }
    
    @Test
    func createStoreWithMultiValueField() throws {
        let schema = try Schema(SchemaTagged.self)
        _ = try Store(schema: schema)
    }
    
    @Test
    func createStoreWithRelationships() throws {
        let schema = try Schema(Book.self)
        _ = try Store(schema: schema)
    }

    // MARK: - Database file

    @Test
    func fileStoreCreatesDatabaseWithTables() async throws {
        try await withTemporaryDatabase { url in
            let schema = try Schema(Book.self)
            let expected = Set(schema.storedTables.map(\.tableName))
            let store = try Store(schema: schema, location: .file(url))

            #expect(FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
            #expect(try await store.sqlTableNames == expected)
        }
    }

    @Test
    func fileStoreReopensExistingDatabase() async throws {
        // existing tables that already match the schema are left alone
        try await withTemporaryDatabase { url in
            _ = try Store(schema: try Schema(SchemaPerson.self), location: .file(url))
            let store = try Store(schema: try Schema(SchemaPerson.self), location: .file(url))
            #expect(try await store.sqlTableNames == ["Q_SchemaPerson"])
        }
    }

    @Test
    func unopenableLocationThrows() throws {
        let url = URL(filePath: "/this/directory/does/not/exist/db.sqlite")
        #expect(throws: StoreError.self) {
            _ = try Store(schema: try Schema(SchemaNote.self), location: .file(url))
        }
    }

    // MARK: - Migrating existing tables
    // The decisions themselves are covered by TableDiffTests; these check that the store applies them.
    // SchemaPerson's table is `id INTEGER NOT NULL PRIMARY KEY, name TEXT NOT NULL, nickname TEXT`, STRICT

    @Test
    func migrationAddsNewOptionalColumn() throws {
        try withTemporaryDatabase { url in
            try seed(url, "CREATE TABLE Q_SchemaPerson (id INTEGER NOT NULL PRIMARY KEY, name TEXT NOT NULL) STRICT")
            _ = try Store(schema: try Schema(SchemaPerson.self), location: .file(url))
            #expect(try columnNames(of: "Q_SchemaPerson", in: url) == ["id", "name", "nickname"])
        }
    }

    @Test
    func migrationDropsUnusedColumn() throws {
        try withTemporaryDatabase { url in
            try seed(url, "CREATE TABLE Q_SchemaPerson (id INTEGER NOT NULL PRIMARY KEY, name TEXT NOT NULL, nickname TEXT, age INTEGER) STRICT")
            _ = try Store(schema: try Schema(SchemaPerson.self), location: .file(url))
            #expect(try columnNames(of: "Q_SchemaPerson", in: url) == ["id", "name", "nickname"])
        }
    }

    @Test
    func migrationKeepsExistingRows() throws {
        try withTemporaryDatabase { url in
            try seed(url, """
                CREATE TABLE Q_SchemaPerson (id INTEGER NOT NULL PRIMARY KEY, name TEXT NOT NULL) STRICT;
                INSERT INTO Q_SchemaPerson (id, name) VALUES (1, 'Ada');
                """)
            _ = try Store(schema: try Schema(SchemaPerson.self), location: .file(url))
            #expect(try rowCount(of: "Q_SchemaPerson", in: url) == 1)
        }
    }

    @Test
    func migrationCreatesMissingTables() async throws {
        try await withTemporaryDatabase { url in
            try seed(url, "CREATE TABLE Q_SchemaPerson (id INTEGER NOT NULL PRIMARY KEY, name TEXT NOT NULL, nickname TEXT) STRICT")
            let store = try Store(schema: try Schema(SchemaPerson.self, SchemaNote.self), location: .file(url))
            #expect(try await store.sqlTableNames == ["Q_SchemaPerson", "Q_SchemaNote"])
        }
    }

    @Test
    func unrelatedExistingTablesAreLeftAlone() async throws {
        try await withTemporaryDatabase { url in
            try seed(url, "CREATE TABLE Other (whatever BLOB NOT NULL)")
            let store = try Store(schema: try Schema(SchemaPerson.self), location: .file(url))
            #expect(try await store.sqlTableNames == ["Other", "Q_SchemaPerson"])
        }
    }

    @Test
    func incompatibleTableThrows() throws {
        try withTemporaryDatabase { url in
            // `name` is required, so it can't be added to existing rows
            try seed(url, "CREATE TABLE Q_SchemaPerson (id INTEGER NOT NULL PRIMARY KEY, nickname TEXT) STRICT")
            let name = try #require(try baseTable(for: SchemaPerson.self).columnDefinition("name"))

            let failure = try #require(try storeFailure(schema: try Schema(SchemaPerson.self), url: url))
            #expect(failure.table == "Q_SchemaPerson")
            #expect(failure.problems == [.cannotAddRequiredColumn(name)])
        }
    }

    @Test
    func incompatibilityChangesNothing() throws {
        // the Person table can't be migrated, so neither its droppable column nor the Note table may be touched
        try withTemporaryDatabase { url in
            try seed(url, "CREATE TABLE Q_SchemaPerson (id INTEGER NOT NULL PRIMARY KEY, nickname TEXT, age INTEGER) STRICT")

            #expect(try storeFailure(schema: try Schema(SchemaPerson.self, SchemaNote.self), url: url) != nil)

            let connection = try Connection(location: .file(url))
            #expect(Set(try connection.tableDefinitions.keys) == ["Q_SchemaPerson"])
            #expect(try columnNames(of: "Q_SchemaPerson", in: url) == ["id", "nickname", "age"])
        }
    }

    // MARK: - Helpers

    /// Runs `sql` against the database at `url` using a separate connection.
    private func seed(_ url: URL, _ sql: String) throws {
        try Connection(location: .file(url)).execute(sql)
    }

    /// The columns of `table` in the database at `url`, in declaration order.
    private func columnNames(of table: String, in url: URL, sourceLocation: SourceLocation = #_sourceLocation) throws -> Array<String> {
        let definitions = try Connection(location: .file(url)).tableDefinitions
        let sql = try #require(definitions[Name(table)], "no table \(table)", sourceLocation: sourceLocation)
        return try CreateTableStatement(parsing: sql).columns.map(\.name.value)
    }

    private func rowCount(of table: String, in url: URL) throws -> Int {
        let connection = try Connection(location: .file(url))
        return try connection.withHandle { handle in
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(handle, "SELECT COUNT(*) FROM \"\(table)\"", -1, &statement, nil) == SQLITE_OK else {
                throw SQLiteError(code: nil, message: nil, handle: handle)
            }
            defer { sqlite3_finalize(statement) }
            guard sqlite3_step(statement) == SQLITE_ROW else { throw SQLiteError(code: nil, message: nil, handle: handle) }
            return Int(sqlite3_column_int64(statement, 0))
        }
    }

    /// Opens a store over the database at `url`, returning the incompatibility it threw, or `nil` if it opened.
    private func storeFailure(schema: sending SwiftStorage.Schema, url: URL) throws -> (table: String, problems: Array<TableIncompatibility>)? {
        do {
            _ = try Store(schema: schema, location: .file(url))
            return nil
        } catch .incompatibleTable(let table, let problems) {
            return (table, problems)
        }
    }

    private func withTemporaryDatabase(_ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory.appending(path: "store.sqlite"))
    }

    private func withTemporaryDatabase(_ body: (URL) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try await body(directory.appending(path: "store.sqlite"))
    }
}
