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

struct Chapter: Equatable {
    let title: String
}

struct Book: Identifiable, Equatable {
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

struct RelScrapbook: Equatable {
    let pages: Array<Int>
}

struct RelationshipTableTests {

    // MARK: - Which fields produce relationship tables

    @Test
    func relationshipFieldsProduceRelationshipTables() throws {
        let tables = try relatedTables(for: Book.self)
        #expect(tables.map(\.tableName.value).sorted() == [
            "Q_Book_author",
            "Q_Book_chapters",
            "Q_Book_editor",
            "Q_Book_ratings",
            "Q_Book_reviewers",
            "Q_Book_tags",
        ])
    }

    @Test
    func baseTableComesFirst() throws {
        let tables = try Schema(Book.self).tables(for: Book.self)
        #expect(tables.first?.kind == .direct(TypeDescriptor.for(Book.self)))
        #expect(tables.count == 7)
    }

    @Test
    func typeWithoutMultiValueFieldsHasNoRelationshipTables() throws {
        #expect(try relatedTables(for: Author.self).isEmpty)
    }

    // MARK: - Join table shapes

    @Test
    func unorderedPrimitiveTable() throws {
        let table = try relatedTable(for: Book.self, field: "tags")

        #expect(table.columns == [
            .foreignKey(name: "owner", target: TypeDescriptor.for(Book.self), canBeOptional: false),
            .direct(name: "value", type: .text, canBeOptional: false),
        ])
    }

    @Test
    func orderedTableHasOrderColumn() throws {
        let table = try relatedTable(for: Book.self, field: "chapters")

        #expect(table.columns == [
            .foreignKey(name: "owner", target: TypeDescriptor.for(Book.self), canBeOptional: false),
            .direct(name: "order", type: .integer, canBeOptional: false),
            .foreignKey(name: "value", target: TypeDescriptor.for(Chapter.self), canBeOptional: false),
        ])
    }

    @Test
    func keyedTableHasKeyColumn() throws {
        let table = try relatedTable(for: Book.self, field: "ratings")

        #expect(table.columns == [
            .foreignKey(name: "owner", target: TypeDescriptor.for(Book.self), canBeOptional: false),
            .direct(name: "key", type: .text, canBeOptional: false),
            .direct(name: "value", type: .integer, canBeOptional: false),
        ])
    }

    // MARK: - Owner column (generated SQL)

    @Test
    func ownerColumnReferencesOwnerTable() throws {
        let table = try relatedTable(for: Book.self, field: "tags")
        let owner = try #require(table.columnDefinition("owner"))
        let sql = try owner.sql()

        #expect(owner.typeName == .integer)
        #expect(sql.contains("NOT NULL"))
        #expect(sql.contains("REFERENCES Q_Book"))
        #expect(sql.contains("ON DELETE CASCADE"))
    }

    @Test
    func ownerColumnUsesUnidentifiedOwnersImplicitID() throws {
        // non-Identifiable types get an INTEGER autoincrement id
        let table = try relatedTable(for: RelScrapbook.self, field: "pages")
        #expect(table.columnDefinition("owner")?.typeName == .integer)
    }

    // MARK: - Value column (generated SQL)

    @Test
    func primitiveValuesAreStoredInline() throws {
        let table = try relatedTable(for: Book.self, field: "tags")
        let value = try #require(table.columnDefinition("value"))
        let sql = try value.sql()

        #expect(sql.contains("NOT NULL"))
        #expect(sql.contains("REFERENCES") == false)
    }

    @Test
    func identifiedValuesReferenceTheirTable() throws {
        let table = try relatedTable(for: Book.self, field: "reviewers")
        let value = try #require(table.columnDefinition("value"))
        let sql = try value.sql()

        // Author's id is a String
        #expect(value.typeName == .text)
        #expect(sql.contains("REFERENCES Q_Author"))
        #expect(sql.contains("ON DELETE CASCADE"))
    }

    @Test
    func unidentifiedValuesReferenceTheirImplicitID() throws {
        let table = try relatedTable(for: Book.self, field: "chapters")
        let value = try #require(table.columnDefinition("value"))
        let sql = try value.sql()

        #expect(value.typeName == .integer)
        #expect(sql.contains("REFERENCES Q_Chapter"))
    }

    // MARK: - Single relationships (join tables, one row per owner)

    @Test
    func singleRelationshipsAreNotColumnsOnTheBaseTable() throws {
        let table = try baseTable(for: Book.self)
        #expect(table.columns == [
            .primaryKey(name: "id", type: .integer, autoincrement: false),
            .direct(name: "title", type: .text, canBeOptional: false),
        ])
    }

    @Test
    func requiredSingleRelationshipTable() throws {
        let table = try relatedTable(for: Book.self, field: "author")
        #expect(table.columns == [
            .foreignKey(name: "owner", target: TypeDescriptor.for(Book.self), canBeOptional: false),
            .foreignKey(name: "value", target: TypeDescriptor.for(Author.self), canBeOptional: false),
        ])
        #expect(table.primaryKeyNames == ["owner"])

        let sql = try #require(table.columnDefinition("value")).sql()
        #expect(sql.contains("NOT NULL"))
        #expect(sql.contains("REFERENCES Q_Author"))
        #expect(sql.contains("ON DELETE CASCADE"))
    }

    @Test
    func optionalSingleRelationshipTable() throws {
        let table = try relatedTable(for: Book.self, field: "editor")
        #expect(table.columns == [
            .foreignKey(name: "owner", target: TypeDescriptor.for(Book.self), canBeOptional: false),
            .foreignKey(name: "value", target: TypeDescriptor.for(Author.self), canBeOptional: true),
        ])
        #expect(table.primaryKeyNames == ["owner"])

        let sql = try #require(table.columnDefinition("value")).sql()
        #expect(sql.contains("NOT NULL") == false)
        #expect(sql.contains("REFERENCES Q_Author"))
        #expect(sql.contains("ON DELETE SET NULL"))
    }

    @Test
    func singleRelationshipOwnerIsRequired() throws {
        let sql = try #require(try relatedTable(for: Book.self, field: "editor").columnDefinition("owner")).sql()
        #expect(sql.contains("NOT NULL"))
        #expect(sql.contains("REFERENCES Q_Book"))
    }

    @Test
    func singleRelationshipColumnMatchesTargetIDType() throws {
        // Author's id is a String, so the foreign key column must be TEXT under STRICT
        #expect(try relatedTable(for: Book.self, field: "author").columnDefinition("value")?.typeName == .text)
        #expect(try relatedTable(for: Book.self, field: "editor").columnDefinition("value")?.typeName == .text)
    }

    @Test
    func singleRelationshipToUnidentifiedTypeIsInteger() throws {
        struct Bookmark {
            let chapter: Chapter
        }
        #expect(try relatedTable(for: Bookmark.self, field: "chapter").columnDefinition("value")?.typeName == .integer)
    }

    // MARK: - SQL

    @Test
    func relationshipTablesProduceSQL() throws {
        for table in try relatedTables(for: Book.self) {
            let create = try table.create.sql()
            #expect(create.hasPrefix("CREATE TABLE IF NOT EXISTS"))
            #expect(create.contains(table.tableName.value))
            #expect(create.hasSuffix("STRICT"))
        }
    }

    // MARK: - Primary keys

    @Test(arguments: [
        ("tags", ["owner", "value"]),       // Set: each value at most once per owner
        ("chapters", ["owner", "order"]),   // Array: values may repeat, positions may not
        ("ratings", ["owner", "key"]),      // Dictionary: each key once per owner
        ("reviewers", ["owner", "value"]),
        ("author", ["owner"]),            // to-one: one row per owner
        ("editor", ["owner"]),
    ])
    func relationshipTablePrimaryKey(field: String, expected: Array<String>) throws {
        let table = try relatedTable(for: Book.self, field: field)
        #expect(table.primaryKeyNames == expected)
        #expect(table.primaryKeyConstraintColumns == expected)
    }

    @Test
    func everyReferenceNamesATableInTheSchema() throws {
        let schema = try Schema(Book.self)
        let names = Set(schema.storedTables.map(\.tableName.value))
        for table in schema.storedTables {
            for column in table.create.columns {
                guard let target = column.referencedTable else { continue }
                #expect(names.contains(target), "\(table.tableName.value).\(column.name.value) references \(target)")
            }
        }
    }

}
