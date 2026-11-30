//
//  TableDiffTests.swift
//  ORM
//
//  Created by Dave DeLong on 11/29/26.
//

import Foundation
import Testing
@testable import SwiftStorage
import SQLiteSyntax

// Tests for `CreateTableStatement.diff(from:)`, which compares a table already in the database
// with the table the schema wants, producing the alterations that migrate one to the other,
// or the reasons it can't.
//
// SchemaPerson's table is `id INTEGER NOT NULL PRIMARY KEY, name TEXT NOT NULL, nickname TEXT`, STRICT.

struct TableDiffTests {

    // MARK: - No changes

    @Test
    func identicalTableNeedsNoChanges() throws {
        let table = try baseTable(for: SchemaPerson.self)
        let result = table.create.diff(from: try table.create.sql())

        #expect(result.0 == [])
        #expect(result.1 == [])
    }

    @Test
    func columnOrderAndFormattingDoNotMatter() throws {
        let result = try diff(SchemaPerson.self, from: """
            create table Q_SchemaPerson (nickname text, name   TEXT not null, id INTEGER not null primary key) strict
            """)
        #expect(result.problems == [])
        #expect(result.alterations == [])
    }

    // MARK: - Adding columns

    @Test
    func optionalColumnIsAdded() throws {
        let table = try baseTable(for: SchemaPerson.self)
        let nickname = try #require(table.columnDefinition("nickname"))

        let result = try diff(SchemaPerson.self, from: """
            CREATE TABLE Q_SchemaPerson (id INTEGER NOT NULL PRIMARY KEY, name TEXT NOT NULL) STRICT
            """)
        #expect(result.problems == [])
        #expect(result.alterations == [AlterTableStatement(tableName: table.tableName, action: .add(column: nickname))])
    }

    @Test
    func requiredColumnCannotBeAdded() throws {
        // existing rows would have no value for it
        let table = try baseTable(for: SchemaPerson.self)
        let name = try #require(table.columnDefinition("name"))

        let result = try diff(SchemaPerson.self, from: """
            CREATE TABLE Q_SchemaPerson (id INTEGER NOT NULL PRIMARY KEY, nickname TEXT) STRICT
            """)
        #expect(result.problems == [.cannotAddRequiredColumn(name)])
    }

    // MARK: - Dropping columns

    @Test
    func unusedColumnIsDropped() throws {
        let table = try baseTable(for: SchemaPerson.self)

        let result = try diff(SchemaPerson.self, from: """
            CREATE TABLE Q_SchemaPerson (id INTEGER NOT NULL PRIMARY KEY, name TEXT NOT NULL, nickname TEXT, age INTEGER NOT NULL) STRICT
            """)
        #expect(result.problems == [])
        #expect(result.alterations == [AlterTableStatement(tableName: table.tableName, action: .drop(column: "age"))])
    }

    // MARK: - Primary keys

    @Test
    func primaryKeyCannotBeReplaced() throws {
        // dropping `pk` and adding `id` would both change the primary key
        let result = try diff(SchemaPerson.self, from: """
            CREATE TABLE Q_SchemaPerson (pk INTEGER NOT NULL PRIMARY KEY, name TEXT NOT NULL, nickname TEXT) STRICT
            """)
        #expect(result.problems == [.cannotAlterPrimaryKey, .cannotAlterPrimaryKey])
    }

    // MARK: - Column types

    @Test
    func columnTypeCannotChange() throws {
        let result = try diff(SchemaPerson.self, from: """
            CREATE TABLE Q_SchemaPerson (id INTEGER NOT NULL PRIMARY KEY, name INTEGER NOT NULL, nickname TEXT) STRICT
            """)
        #expect(result.problems == [.invalidColumnType("name", oldType: .integer, newType: .text)])
    }

    @Test
    func untypedColumnCannotGainNonBlobType() throws {
        // an untyped column has BLOB affinity
        let result = try diff(SchemaPerson.self, from: """
            CREATE TABLE Q_SchemaPerson (id INTEGER NOT NULL PRIMARY KEY, name NOT NULL, nickname TEXT) STRICT
            """)
        #expect(result.problems == [.invalidColumnType("name", oldType: nil, newType: .text)])
    }

    // MARK: - Nullability

    @Test
    func requiredColumnCanBecomeOptional() throws {
        let table = try baseTable(for: SchemaPerson.self)

        let result = try diff(SchemaPerson.self, from: """
            CREATE TABLE Q_SchemaPerson (id INTEGER NOT NULL PRIMARY KEY, name TEXT NOT NULL, nickname TEXT NOT NULL) STRICT
            """)
        #expect(result.problems == [])
        #expect(result.alterations == [AlterTableStatement(tableName: table.tableName, action: .alter(column: "nickname", change: .dropNotNull))])
    }

    @Test
    func optionalColumnCannotBecomeRequired() throws {
        // existing rows may hold NULL
        let table = try baseTable(for: SchemaPerson.self)
        let name = try #require(table.columnDefinition("name"))

        let result = try diff(SchemaPerson.self, from: """
            CREATE TABLE Q_SchemaPerson (id INTEGER NOT NULL PRIMARY KEY, name TEXT, nickname TEXT) STRICT
            """)
        #expect(result.problems == [.cannotAlterColumnNullability(name)])
    }

    // MARK: - Table constraints and options

    @Test
    func tableOptionsMustMatch() throws {
        let table = try baseTable(for: SchemaPerson.self)

        let result = try diff(SchemaPerson.self, from: """
            CREATE TABLE Q_SchemaPerson (id INTEGER NOT NULL PRIMARY KEY, name TEXT NOT NULL, nickname TEXT)
            """)
        #expect(result.problems == [.mismatchedTableOptions(existing: [], expected: table.create.options)])
    }

    @Test
    func tableConstraintsMustMatch() throws {
        let schema = try Schema(Book.self)
        let tags = try schema.relatedTable(for: Book.self, field: "tags")

        // same columns, but keyed only by owner
        let result = tags.create.diff(from: """
            CREATE TABLE "\(tags.tableName.value)" (owner INTEGER NOT NULL REFERENCES "Q_Book" (id) ON DELETE CASCADE, value TEXT NOT NULL, PRIMARY KEY (owner)) STRICT
            """)
        #expect(result.0.count == 1)
        guard case .mismatchedTableConstraints = result.0.first else {
            Issue.record("expected mismatched table constraints, got \(result.0)")
            return
        }
    }

    // MARK: - Unreadable definitions

    @Test
    func unparseableDefinitionIsReported() throws {
        let result = try diff(SchemaPerson.self, from: "this is not SQL")
        #expect(result.problems == [.unreadableDefinition(sql: "this is not SQL")])
        #expect(result.alterations == [])
    }

    // MARK: - Helpers

    private func diff(_ type: any Any.Type, from existingSQL: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> (problems: Array<TableIncompatibility>, alterations: Array<AlterTableStatement>) {
        let table = try baseTable(for: type, sourceLocation: sourceLocation)
        let (problems, alterations) = table.create.diff(from: existingSQL)
        return (problems, alterations)
    }
}
