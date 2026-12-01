//
//  StoreDeleteTests.swift
//  ORM
//
//  Created by Dave DeLong on 12/1/26.
//

import Foundation
import Testing
@testable import SwiftStorage

/// Identifiable, but through a computed `id`, so its rows are keyed by a generated id instead.
struct DeleteComputedID: Identifiable {
    let name: String
    var id: String { name }
}

struct StoreDeleteTests {

    // MARK: - Deleting rows

    @Test
    func deletesOnlyTheGivenValue() async throws {
        let ada = SavePerson(id: "ada", name: "Ada", nickname: nil)
        let bob = SavePerson(id: "bob", name: "Bob", nickname: nil)
        let store = try Store(schema: try Schema(SavePerson.self))
        try await store.save(ada, bob)
        try await store.delete(ada)

        #expect(try await store.fetchAll(SavePerson.self) == [bob])
    }

    @Test
    func deletesByIDNotByContents() async throws {
        // the row is found by id, even if the value passed in has changed since it was saved
        let store = try Store(schema: try Schema(SavePerson.self))
        try await store.save(SavePerson(id: "ada", name: "Ada", nickname: nil))
        try await store.delete(SavePerson(id: "ada", name: "Someone else", nickname: "?"))

        #expect(try await store.fetchAll(SavePerson.self).isEmpty)
    }

    @Test
    func deletesSeveralValuesOfSeveralTypes() async throws {
        let ada = SavePerson(id: "ada", name: "Ada", nickname: nil)
        let bob = SavePerson(id: "bob", name: "Bob", nickname: nil)
        let shelf = SaveShelf(id: 1, labels: ["x"])
        let store = try Store(schema: try Schema(SavePerson.self, SaveShelf.self))
        try await store.save(ada, bob, shelf, SaveShelf(id: 2, labels: []))
        try await store.delete(ada, shelf, bob)

        #expect(try await store.fetchAll(SavePerson.self).isEmpty)
        #expect(try await store.fetchAll(SaveShelf.self) == [SaveShelf(id: 2, labels: [])])
    }

    @Test
    func deletingAnUnsavedValueDoesNothing() async throws {
        let store = try Store(schema: try Schema(SavePerson.self))
        try await store.save(SavePerson(id: "ada", name: "Ada", nickname: nil))
        try await store.delete(SavePerson(id: "nobody", name: "", nickname: nil))

        #expect(try await store.fetchAll(SavePerson.self).count == 1)
    }

    @Test
    func deletedValuesCanBeSavedAgain() async throws {
        let ada = SavePerson(id: "ada", name: "Ada", nickname: nil)
        let store = try Store(schema: try Schema(SavePerson.self))
        try await store.save(ada)
        try await store.delete(ada)
        try await store.save(ada)

        #expect(try await store.fetchAll(SavePerson.self) == [ada])
    }

    // MARK: - What a deleted value owned

    @Test
    func deletingAnOwnerDeletesItsCollectionsAndNonIdentifiableValues() async throws {
        let ada = Author(id: "ada", name: "Ada")
        let bob = Author(id: "bob", name: "Bob")
        let book = Book(id: 1, title: "T", author: ada, editor: bob, tags: ["a"],
                        chapters: [Chapter(title: "1"), Chapter(title: "2")], ratings: ["r": 1], reviewers: [ada, bob])
        let store = try Store(schema: try Schema(Book.self))
        try await store.save(book)
        try await store.delete(book)

        for table in ["Q_Book", "Q_Book_author", "Q_Book_editor", "Q_Book_tags", "Q_Book_chapters",
                      "Q_Book_ratings", "Q_Book_reviewers", "Q_Chapter"] {
            #expect(try await store.rows("SELECT COUNT(*) FROM \(table)") == [[.integer(0)]], "\(table)")
        }
        // authors exist in their own right
        #expect(Set(try await store.fetchAll(Author.self)) == [ada, bob])
    }

    @Test
    func deletingAnOwnerLeavesOtherOwnersAlone() async throws {
        let ada = Author(id: "ada", name: "Ada")
        let first = Book(id: 1, title: "1", author: ada, editor: nil, tags: ["a"], chapters: [Chapter(title: "c1")], ratings: [:], reviewers: [ada])
        let second = Book(id: 2, title: "2", author: ada, editor: ada, tags: ["b"], chapters: [Chapter(title: "c2")], ratings: [:], reviewers: [ada])
        let store = try Store(schema: try Schema(Book.self))
        try await store.save(first, second)
        try await store.delete(first)

        #expect(try await store.fetchAll(Book.self) == [second])
    }

    @Test
    func deletingANodeKeepsTheNodesItReferenced() async throws {
        let leaf = SaveNode(id: 2, children: [], links: [:])
        let root = SaveNode(id: 1, children: [leaf], links: ["leaf": leaf])
        let store = try Store(schema: try Schema(SaveNode.self))
        try await store.save(root)
        try await store.delete(root)

        #expect(try await store.fetchAll(SaveNode.self) == [leaf])
        #expect(try await store.rows("SELECT COUNT(*) FROM Q_SaveNode_children") == [[.integer(0)]])
        #expect(try await store.rows("SELECT COUNT(*) FROM Q_SaveNode_links") == [[.integer(0)]])
    }

    // MARK: - Values that referenced a deleted value

    @Test
    func deletedValueLeavesOptionalRelationshipsEmpty() async throws {
        let ada = Author(id: "ada", name: "Ada")
        let editor = Author(id: "ed", name: "Ed")
        let store = try Store(schema: try Schema(Book.self))
        try await store.save(Book(id: 1, title: "T", author: ada, editor: editor, tags: [], chapters: [], ratings: [:], reviewers: []))
        try await store.delete(editor)

        #expect(try await store.fetchAll(Book.self).first?.editor == nil)
    }

    @Test
    func deletedValueLeavesCollections() async throws {
        let ada = Author(id: "ada", name: "Ada")
        let bob = Author(id: "bob", name: "Bob")
        let cy = Author(id: "cy", name: "Cy")
        let store = try Store(schema: try Schema(Book.self, SaveAlbum.self))
        try await store.save(Book(id: 1, title: "T", author: ada, editor: nil, tags: [], chapters: [], ratings: [:], reviewers: [bob, cy]),
                             SaveAlbum(id: 1, tracks: [], credits: ["vocals": bob, "drums": cy], venues: [:]))
        try await store.delete(bob)

        #expect(try await store.fetchAll(Book.self).first?.reviewers == [cy])
        #expect(try await store.fetchAll(SaveAlbum.self).first?.credits == ["drums": cy])
    }

    @Test
    func deletedValueLeavesArraysInOrder() async throws {
        let a = SaveNode(id: 1, children: [], links: [:])
        let b = SaveNode(id: 2, children: [], links: [:])
        let c = SaveNode(id: 3, children: [], links: [:])
        let root = SaveNode(id: 10, children: [a, b, c], links: [:])
        let store = try Store(schema: try Schema(SaveNode.self))
        try await store.save(root)
        try await store.delete(b)

        let fetched = try await store.fetchAll(SaveNode.self).first { $0.id == 10 }
        #expect(fetched?.children == [a, c])
    }

    // MARK: - Refused deletes

    @Test
    func deletingARequiredValueThrowsAndDeletesNothing() async throws {
        let ada = Author(id: "ada", name: "Ada")
        let other = SavePerson(id: "p", name: "P", nickname: nil)
        let book = Book(id: 1, title: "T", author: ada, editor: nil, tags: [], chapters: [], ratings: [:], reviewers: [])
        let store = try Store(schema: try Schema(Book.self, SavePerson.self))
        try await store.save(book, other)

        await #expect {
            try await store.delete(other, ada)
        } throws: { error in
            guard case .cannotDelete(let type, _) = error as? StoreError else { return false }
            return type == Author.self
        }
        #expect(try await store.fetchAll(Book.self) == [book])
        #expect(try await store.fetchAll(SavePerson.self) == [other])
    }

    @Test
    func deletingARequiredValueAlongWithItsOwnerIsFine() async throws {
        let ada = Author(id: "ada", name: "Ada")
        let book = Book(id: 1, title: "T", author: ada, editor: nil, tags: [], chapters: [], ratings: [:], reviewers: [])
        let store = try Store(schema: try Schema(Book.self))
        try await store.save(book)
        try await store.delete(ada, book)

        #expect(try await store.fetchAll(Book.self).isEmpty)
        #expect(try await store.fetchAll(Author.self).isEmpty)
    }

    @Test
    func typeNotInSchemaThrows() async throws {
        let store = try Store(schema: try Schema(SaveShelf.self))
        await #expect {
            try await store.delete(SavePerson(id: "a", name: "A", nickname: nil))
        } throws: { error in
            guard case .typeNotPartOfSchema(let type) = error as? StoreError else { return false }
            return type == SavePerson.self
        }
    }

    @Test
    func computedIDsCantBeDeleted() async throws {
        let value = DeleteComputedID(name: "n")
        let store = try Store(schema: try Schema(DeleteComputedID.self))
        try await store.save(value)

        await #expect {
            try await store.delete(value)
        } throws: { error in
            guard case .cannotDelete(let type, _) = error as? StoreError else { return false }
            return type == DeleteComputedID.self
        }
        #expect(try await store.rows("SELECT COUNT(*) FROM Q_DeleteComputedID") == [[.integer(1)]])
    }

    // MARK: - Batching

    @Test
    func deletesInBatchesWithinTheParameterLimit() throws {
        let people = (1...10).map { SavePerson(id: "\($0)", name: "\($0)", nickname: nil) }
        let schema = try Schema(SavePerson.self)
        let connection = try Connection(location: .memory)
        try DefaultMigrator().migrate(existingTables: [:], schema: schema, using: connection)
        try connection.transaction { executor in
            var inserter = ValueInserter(schema: schema, executor: executor)
            for person in people { try inserter.add(person, as: TypeDescriptor.for(SavePerson.self)) }
            try inserter.write()
        }

        var deleter = ValueDeleter(schema: schema)
        for person in people.dropLast() { try deleter.add(person, as: TypeDescriptor.for(SavePerson.self)) }
        try deleter.delete(using: LimitedExecutor(base: connection, maximumParameterCount: 3))

        #expect(try connection.query("SELECT id FROM Q_SavePerson") == [[.text("10")]])
    }
}
