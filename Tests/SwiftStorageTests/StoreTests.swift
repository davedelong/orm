//
//  StoreTests.swift
//  ORM
//
//  Created by Dave DeLong on 11/27/26.
//

import Foundation
import Testing
@testable import SwiftStorage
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
    func fileStoreCreatesDatabaseWithTables() throws {
        try withTemporaryDatabase { url in
            let schema = try Schema(Book.self)
            let expected = Set(schema.storedTables.map(\.tableName.value))
            _ = try Store(schema: schema, location: .file(url))

            #expect(FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
            #expect(try tableNames(in: url) == expected)
        }
    }

    @Test
    func fileStoreReopensExistingDatabase() throws {
        // tables are created with IF NOT EXISTS, so opening the same file again must succeed
        try withTemporaryDatabase { url in
            _ = try Store(schema: try Schema(SchemaPerson.self), location: .file(url))
            _ = try Store(schema: try Schema(SchemaPerson.self), location: .file(url))
            #expect(try tableNames(in: url) == ["Q_SchemaPerson"])
        }
    }

    @Test
    func unopenableLocationThrows() throws {
        let url = URL(filePath: "/this/directory/does/not/exist/db.sqlite")
        #expect(throws: SQLiteError.self) {
            _ = try Store(schema: try Schema(SchemaNote.self), location: .file(url))
        }
    }

    // MARK: - Helpers

    private func withTemporaryDatabase(_ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory.appending(path: "store.sqlite"))
    }

    /// Reads the table names from the database file at `url` using a separate connection,
    /// ignoring SQLite's internal tables (e.g. `sqlite_sequence`, created for AUTOINCREMENT ids).
    private func tableNames(in url: URL) throws -> Set<String> {
        let connection = try Connection(location: .file(url))
        return Set(try connection.strings("SELECT name FROM sqlite_schema WHERE type = 'table'")).filter { $0.hasPrefix("sqlite_") == false }
    }

}

extension Connection {
    
    /// The first column of each row `sql` produces, as text.
    func strings(_ sql: String) throws -> Array<String> {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else {
            throw SQLiteError(code: sqlite3_errcode(handle), message: String(cString: sqlite3_errmsg(handle)))
        }
        defer { sqlite3_finalize(statement) }
        
        var results = Array<String>()
        while sqlite3_step(statement) == SQLITE_ROW {
            results.append(String(cString: sqlite3_column_text(statement, 0)))
        }
        return results
    }
}
