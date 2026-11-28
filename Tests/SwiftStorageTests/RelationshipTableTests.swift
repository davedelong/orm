//
//  RelationshipTableTests.swift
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

struct Author: Identifiable {
    let id: String
    let name: String
}

struct Chapter {
    let title: String
}

struct Book: Identifiable {
    let id: Int
    let title: String

    // single relationships
    let author: Author
    let editor: Author?

    // multi-value relationships
    let tags: Set<String>
    let chapters: Array<Chapter>
    let ratings: Dictionary<String, Int>
    let reviewers: Set<Author>
}

extension Author: Hashable { }

struct RelScrapbook {
    let pages: Array<Int>
}

struct RelationshipTableTests {

    // MARK: - Which fields produce relationship tables

    @Test
    func onlyMultiValueFieldsProduceRelationshipTables() throws {
        let tables = try relationshipTables(for: Book.self)
        #expect(tables.map(\.name.value).sorted() == [
            "Q_SwiftStorageTests.Book_chapters",
            "Q_SwiftStorageTests.Book_ratings",
            "Q_SwiftStorageTests.Book_reviewers",
            "Q_SwiftStorageTests.Book_tags",
        ])
    }

    @Test
    func typeWithoutMultiValueFieldsHasNoRelationshipTables() throws {
        let tables = try relationshipTables(for: Author.self)
        #expect(tables.isEmpty)
    }

    // MARK: - Join table shapes

    @Test
    func unorderedPrimitiveTable() throws {
        let table = try relationshipTable(Book.self, "tags")

        #expect(table.create.columns.map(\.name.value) == ["owner", "value"])
        #expect(column("value", in: table)?.typeName == .text)
    }

    @Test
    func orderedTableHasOrderColumn() throws {
        let table = try relationshipTable(Book.self, "chapters")

        #expect(table.create.columns.map(\.name.value) == ["owner", "order", "value"])
        #expect(column("order", in: table)?.typeName == .integer)
    }

    @Test
    func keyedTableHasKeyColumn() throws {
        let table = try relationshipTable(Book.self, "ratings")

        #expect(table.create.columns.map(\.name.value) == ["owner", "key", "value"])
        #expect(column("key", in: table)?.typeName == .text)
        #expect(column("value", in: table)?.typeName == .integer)
    }

    // MARK: - Owner column

    @Test
    func ownerColumnReferencesOwnerTable() throws {
        let table = try relationshipTable(Book.self, "tags")
        let owner = try #require(column("owner", in: table))
        let sql = try owner.sql()

        #expect(owner.typeName == .integer)
        #expect(sql.contains("NOT NULL"))
        #expect(sql.contains("REFERENCES \"Q_SwiftStorageTests.Book\""))
        #expect(sql.contains("ON DELETE CASCADE"))
    }

    @Test
    func ownerColumnUsesUnidentifiedOwnersImplicitID() throws {
        // non-Identifiable types get an INTEGER autoincrement id
        let table = try relationshipTable(RelScrapbook.self, "pages")
        #expect(column("owner", in: table)?.typeName == .integer)
    }

    // MARK: - Value column

    @Test
    func primitiveValuesAreStoredInline() throws {
        let table = try relationshipTable(Book.self, "tags")
        let value = try #require(column("value", in: table))
        let sql = try value.sql()

        #expect(sql.contains("NOT NULL"))
        #expect(sql.contains("REFERENCES") == false)
    }

    @Test
    func identifiedValuesReferenceTheirTable() throws {
        let table = try relationshipTable(Book.self, "reviewers")
        let value = try #require(column("value", in: table))
        let sql = try value.sql()

        // RelAuthor's id is a String
        #expect(value.typeName == .text)
        #expect(sql.contains("REFERENCES \"Q_SwiftStorageTests.Author\""))
        #expect(sql.contains("ON DELETE CASCADE"))
    }

    @Test
    func unidentifiedValuesReferenceTheirImplicitID() throws {
        let table = try relationshipTable(Book.self, "chapters")
        let value = try #require(column("value", in: table))
        let sql = try value.sql()

        #expect(value.typeName == .integer)
        #expect(sql.contains("REFERENCES \"Q_SwiftStorageTests.Chapter\""))
    }

    // MARK: - Single relationships (foreign key columns on the base table)

    @Test
    func requiredSingleRelationshipCascades() throws {
        let table = try SwiftStorage.StoredTable(type: TypeDescriptor(type: Book.self))
        let author = try #require(column("author", in: table))
        let sql = try author.sql()

        #expect(sql.contains("NOT NULL"))
        #expect(sql.contains("REFERENCES \"Q_SwiftStorageTests.Author\""))
        #expect(sql.contains("ON DELETE CASCADE"))
    }

    @Test
    func optionalSingleRelationshipSetsNull() throws {
        let table = try SwiftStorage.StoredTable(type: TypeDescriptor(type: Book.self))
        let editor = try #require(column("editor", in: table))
        let sql = try editor.sql()

        #expect(sql.contains("NOT NULL") == false)
        #expect(sql.contains("REFERENCES \"Q_SwiftStorageTests.Author\""))
        #expect(sql.contains("ON DELETE SET NULL"))
    }

    @Test
    func singleRelationshipColumnMatchesTargetIDType() throws {
        let table = try SwiftStorage.StoredTable(type: TypeDescriptor(type: Book.self))
        // RelAuthor's id is a String, so the foreign key column must be TEXT under STRICT
        #expect(column("author", in: table)?.typeName == .text)
        #expect(column("editor", in: table)?.typeName == .text)
    }

    @Test
    func singleRelationshipToUnidentifiedTypeIsInteger() throws {
        struct Bookmark {
            let chapter: Chapter
        }
        let table = try SwiftStorage.StoredTable(type: TypeDescriptor(type: Bookmark.self))
        #expect(column("chapter", in: table)?.typeName == .integer)
    }

    @Test
    func multiValueFieldsDoNotAddBaseTableColumns() throws {
        let table = try SwiftStorage.StoredTable(type: TypeDescriptor(type: Book.self))
        #expect(table.create.columns.map(\.name.value) == ["id", "title", "author", "editor"])
    }

    // MARK: - SQL

    @Test
    func relationshipTablesProduceSQL() throws {
        for table in try relationshipTables(for: Book.self) {
            let create = try table.create.sql()
            #expect(create.hasPrefix("CREATE TABLE IF NOT EXISTS"))
            #expect(create.contains(table.name.value))

            #expect(create.hasSuffix("STRICT"))

            let drop = try table.drop.sql()
            #expect(drop.hasPrefix("DROP TABLE IF EXISTS"))
            #expect(drop.contains(table.name.value))
        }
    }

    // MARK: - Primary keys

    @Test(arguments: [
        ("tags", ["owner", "value"]),       // Set: each value at most once per owner
        ("chapters", ["owner", "order"]),   // Array: values may repeat, positions may not
        ("ratings", ["owner", "key"]),      // Dictionary: each key once per owner
        ("reviewers", ["owner", "value"]),
    ])
    func relationshipTablePrimaryKey(field: String, expected: Array<String>) throws {
        let table = try relationshipTable(Book.self, field)
        #expect(primaryKeyColumns(of: table) == expected)
    }

    @Test
    func storeAcceptsSchemaWithRelationships() throws {
        let schema = try Schema(Book.self)
        _ = try Store(schema: schema)
    }

    // MARK: - Helpers

    private func relationshipTables(for type: any Any.Type) throws -> Array<SwiftStorage.StoredTable> {
        return try SwiftStorage.StoredTable.relationshipTables(for: TypeDescriptor(type: type))
    }

    private func relationshipTable(_ type: any Any.Type, _ fieldName: String) throws -> SwiftStorage.StoredTable {
        let owner = TypeDescriptor(type: type)
        let field = try #require(owner.fields?.first(where: { $0.name == fieldName }))
        return try SwiftStorage.StoredTable(owner: owner, field: field)
    }

    private func primaryKeyColumns(of table: SwiftStorage.StoredTable) -> Array<String>? {
        for constraint in table.create.constraints {
            guard case .key(.list(.primaryKey, let columns), _) = constraint.constraint else { continue }
            return columns.map { column -> String in
                guard case .columnName(let name) = column.target else { return "<expr>" }
                return name.value
            }
        }
        return nil
    }

    private func column(_ name: String, in table: SwiftStorage.StoredTable) -> ColumnDefinition? {
        table.create.columns.first(where: { $0.name.value == name })
    }

}
