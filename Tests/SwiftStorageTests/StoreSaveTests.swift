//
//  StoreSaveTests.swift
//  ORM
//
//  Created by Dave DeLong on 11/30/26.
//

import Foundation
import Testing
@testable import SwiftStorage
import SQLiteSyntax
import SQLite3

// Declared at file scope so their table names are stable (see RelationshipTableTests).

struct SaveNote: Equatable {
    let text: String
    let pinned: Bool
    let rating: Double?
}

struct SavePerson: Identifiable, Equatable {
    let id: String
    let name: String
    let nickname: String?
}

enum SaveMood: String {
    case happy, grumpy
}

enum SavePriority: Int {
    case low = 1
    case high = 9
}

struct SavePrimitives: Equatable {
    let bool: Bool
    let int8: Int8
    let int: Int
    let uint64: UInt64
    let float: Float
    let double: Double
    let date: Date
    let character: Character
    let string: String
    let uuid: UUID
    let url: URL
    let data: Data
    let mood: SaveMood
    let priority: SavePriority?
    let missing: Int?
}

struct SavePlace {
    let city: String
}

struct SaveTrip {
    let name: String
    let from: SavePlace
    let to: SavePlace?
}

struct SaveFolder {
    let name: String
    let children: Array<SaveFolder>
}

struct SaveNode: Identifiable {
    let id: Int
    let children: Array<SaveNode>
    let links: Dictionary<String, SaveNode>
}

struct SaveShelf: Identifiable {
    let id: Int
    let labels: Set<String>
}

struct SaveAlbum: Identifiable {
    let id: Int
    let tracks: Array<String>
    let credits: Dictionary<String, Author>
    let venues: Dictionary<String, SavePlace>
}

struct SaveResident: Identifiable {
    let id: Int
    let home: SavePlace?
}

struct StoreSaveTests {

    // MARK: - Generated statements

    @Test
    func insertBindsEveryColumnIncludingGeneratedIDs() throws {
        // ids are assigned before writing, since a multi-row insert returns its rows in no particular order
        let table = try baseTable(for: SaveNote.self)
        #expect(table.insertColumns.map(\.name.value) == ["id", "text", "pinned", "rating"])
        #expect(try table.insert(rowCount: 1).sql() == "INSERT INTO Q_SaveNote ( id , text , pinned , rating ) VALUES ( ? , ? , ? , ? )")
    }

    @Test
    func insertWritesSeveralRowsAtOnce() throws {
        let table = try baseTable(for: SaveNote.self)
        #expect(try table.insert(rowCount: 3).sql() == "INSERT INTO Q_SaveNote ( id , text , pinned , rating ) VALUES ( ? , ? , ? , ? ) , ( ? , ? , ? , ? ) , ( ? , ? , ? , ? )")
    }

    @Test
    func identifiableInsertIncludesItsID() throws {
        let table = try baseTable(for: SavePerson.self)
        #expect(table.insertColumns.map(\.name.value) == ["id", "name", "nickname"])
    }

    @Test
    func identifiableInsertUpsertsOnItsID() throws {
        let table = try baseTable(for: SavePerson.self)
        #expect(try table.insert(rowCount: 2).sql() == "INSERT INTO Q_SavePerson ( id , name , nickname ) VALUES ( ? , ? , ? ) , ( ? , ? , ? ) ON CONFLICT ( id ) DO UPDATE SET name = excluded.name , nickname = excluded.nickname")
    }

    @Test
    func identifiableWithOnlyAnIDStillUpserts() throws {
        let table = try baseTable(for: SaveShelf.self)
        #expect(try table.insert(rowCount: 1).sql() == "INSERT INTO Q_SaveShelf ( id ) VALUES ( ? ) ON CONFLICT ( id ) DO UPDATE SET id = excluded.id")
    }

    @Test
    func nonIdentifiableInsertDoesNotUpsert() throws {
        #expect(try baseTable(for: SaveNote.self).insert(rowCount: 1).sql().contains("ON CONFLICT") == false)
    }

    @Test
    func multiValueTablesDeleteByOwner() throws {
        let table = try relatedTable(for: Book.self, field: "tags")
        #expect(try table.deleteOwned(ownerCount: 2)?.sql() == "DELETE FROM Q_Book_tags WHERE owner IN ( ? , ? )")
        #expect(try baseTable(for: Book.self).deleteOwned(ownerCount: 1) == nil)
    }

    @Test
    func typeWithOnlyCollectionsInsertsJustItsID() throws {
        let table = try baseTable(for: RelScrapbook.self)
        #expect(try table.insert(rowCount: 1).sql() == "INSERT INTO Q_RelScrapbook ( id ) VALUES ( ? )")
    }

    @Test
    func multiValueInsertColumns() throws {
        let table = try relatedTable(for: Book.self, field: "chapters")
        #expect(table.insertColumns.map(\.name.value) == ["owner", "order", "value"])
    }

    // MARK: - Converting values

    @Test
    func primitivesConvertToTheirStorageClass() throws {
        let uuid = UUID()
        #expect(SQLiteValue(primitive: true) == .integer(1))
        #expect(SQLiteValue(primitive: Int8(-3)) == .integer(-3))
        #expect(SQLiteValue(primitive: UInt64.max) == .integer(-1))
        #expect(SQLiteValue(primitive: Float(1.5)) == .real(1.5))
        #expect(SQLiteValue(primitive: Date(timeIntervalSince1970: 86400)) == .real(86400))
        #expect(SQLiteValue(primitive: Decimal(string: "0.1")!) == .text("0.1"))
        #expect(SQLiteValue(primitive: Character("é")) == .text("é"))
        #expect(SQLiteValue(primitive: uuid) == .text(uuid.uuidString))
        #expect(SQLiteValue(primitive: URL(string: "https://example.com/a")!) == .text("https://example.com/a"))
        #expect(SQLiteValue(primitive: Data([1, 2])) == .blob(Data([1, 2])))
    }

    @Test
    func optionalsAndRawValuesUnwrap() throws {
        #expect(SQLiteValue(primitive: Optional<Int>.none as Any) == .null)
        #expect(SQLiteValue(primitive: Optional(Optional(4)) as Any) == .integer(4))
        #expect(SQLiteValue(primitive: SaveMood.grumpy) == .text("grumpy"))
        #expect(SQLiteValue(primitive: Optional(SavePriority.high) as Any) == .integer(9))
    }

    @Test
    func nonPrimitivesDontConvert() throws {
        #expect(SQLiteValue(primitive: SavePlace(city: "Paris")) == nil)
    }

    // MARK: - Simple rows

    @Test
    func savesNonIdentifiableValueWithGeneratedIDs() async throws {
        let store = try Store(schema: try Schema(SaveNote.self))
        try await store.save(SaveNote(text: "one", pinned: true, rating: 4.5))
        try await store.save(SaveNote(text: "two", pinned: false, rating: nil))

        #expect(try await store.rows("SELECT id, text, pinned, rating FROM Q_SaveNote ORDER BY id") == [
            [.integer(1), .text("one"), .integer(1), .real(4.5)],
            [.integer(2), .text("two"), .integer(0), .null],
        ])
    }

    @Test
    func savesIdentifiableValueUsingItsID() async throws {
        let store = try Store(schema: try Schema(SavePerson.self))
        try await store.save(SavePerson(id: "ada", name: "Ada", nickname: nil))

        #expect(try await store.rows("SELECT id, name, nickname FROM Q_SavePerson") == [
            [.text("ada"), .text("Ada"), .null],
        ])
    }

    @Test
    func savesEveryPrimitiveType() async throws {
        let uuid = UUID()
        let value = SavePrimitives(bool: true, int8: -8, int: 42, uint64: .max, float: 0.5, double: 2.25,
                                   date: Date(timeIntervalSince1970: 1000), character: "x", string: "hi\0there",
                                   uuid: uuid, url: URL(string: "file:///tmp")!, data: Data(),
                                   mood: .happy, priority: .low, missing: nil)
        let store = try Store(schema: try Schema(SavePrimitives.self))
        try await store.save(value)

        let rows = try await store.rows("""
            SELECT bool, int8, int, uint64, float, double, date, character, string, uuid, url, data, mood, priority, missing
            FROM Q_SavePrimitives
            """)
        #expect(rows == [[
            .integer(1), .integer(-8), .integer(42), .integer(-1), .real(0.5), .real(2.25), .real(1000),
            .text("x"), .text("hi\0there"), .text(uuid.uuidString), .text("file:///tmp"),
            // empty, not NULL
            .blob(Data()),
            .text("happy"), .integer(1), .null,
        ]])
    }

    @Test
    func savesSeveralValuesOfDifferentTypesAtOnce() async throws {
        let store = try Store(schema: try Schema(SaveNote.self, SavePerson.self))
        try await store.save(SaveNote(text: "a", pinned: false, rating: nil),
                             SavePerson(id: "p", name: "P", nickname: "pp"),
                             SaveNote(text: "b", pinned: true, rating: 1))

        #expect(try await store.rows("SELECT text FROM Q_SaveNote ORDER BY id") == [[.text("a")], [.text("b")]])
        #expect(try await store.rows("SELECT COUNT(*) FROM Q_SavePerson") == [[.integer(1)]])
    }

    @Test
    func savesOptionalValuesByUnwrappingThem() async throws {
        let store = try Store(schema: try Schema(SaveNote.self))
        let note: SaveNote? = SaveNote(text: "maybe", pinned: false, rating: nil)
        try await store.save(note)
        #expect(try await store.rows("SELECT text FROM Q_SaveNote") == [[.text("maybe")]])
    }

    // MARK: - Rejected values

    @Test
    func nilValueThrowsAndSavesNothing() async throws {
        let store = try Store(schema: try Schema(SaveNote.self))
        let missing: SaveNote? = nil

        await #expect {
            try await store.save(SaveNote(text: "kept?", pinned: false, rating: nil), missing)
        } throws: { error in
            guard case .cannotSaveNilValue = error as? StoreError else { return false }
            return true
        }
        #expect(try await store.rows("SELECT COUNT(*) FROM Q_SaveNote") == [[.integer(0)]])
    }

    @Test
    func unknownTypeThrowsAndSavesNothing() async throws {
        let store = try Store(schema: try Schema(SaveNote.self))

        await #expect {
            try await store.save(SaveNote(text: "kept?", pinned: false, rating: nil), SavePlace(city: "Rome"))
        } throws: { error in
            guard case .typeNotPartOfSchema(let type) = error as? StoreError else { return false }
            return type == SavePlace.self
        }
        #expect(try await store.rows("SELECT COUNT(*) FROM Q_SaveNote") == [[.integer(0)]])
    }

    @Test
    func primitiveValueIsNotPartOfSchema() async throws {
        let store = try Store(schema: try Schema(SaveNote.self))
        await #expect(throws: StoreError.self) { try await store.save("just a string") }
    }

    @Test
    func failureRollsBackTheWholeSave() async throws {
        let store = try Store(schema: try Schema(SavePerson.self, SaveNote.self))
        let _ = try await store.rows("CREATE TEMP TRIGGER boom BEFORE INSERT ON Q_SaveNote WHEN NEW.text = 'boom' BEGIN SELECT RAISE(ABORT, 'boom'); END")

        await #expect {
            try await store.save(SavePerson(id: "ada", name: "Ada", nickname: nil),
                                 SaveNote(text: "boom", pinned: false, rating: nil))
        } throws: { error in
            guard case .sqlite(let sqlite) = error as? StoreError else { return false }
            return sqlite.message == "boom"
        }
        #expect(try await store.rows("SELECT COUNT(*) FROM Q_SavePerson") == [[.integer(0)]])
    }

    // MARK: - Re-saving an existing id

    @Test
    func savingAnExistingIDUpdatesItsRow() async throws {
        let store = try Store(schema: try Schema(SavePerson.self))
        try await store.save(SavePerson(id: "ada", name: "Ada", nickname: nil))
        try await store.save(SavePerson(id: "ada", name: "Ada Lovelace", nickname: "Countess"))

        #expect(try await store.rows("SELECT id, name, nickname FROM Q_SavePerson") == [
            [.text("ada"), .text("Ada Lovelace"), .text("Countess")],
        ])
    }

    @Test
    func updatingCanClearAnOptionalField() async throws {
        let store = try Store(schema: try Schema(SavePerson.self))
        try await store.save(SavePerson(id: "ada", name: "Ada", nickname: "A"))
        try await store.save(SavePerson(id: "ada", name: "Ada", nickname: nil))

        #expect(try await store.rows("SELECT nickname FROM Q_SavePerson") == [[.null]])
    }

    @Test
    func updatingAReferencedValueKeepsWhatReferencesIt() async throws {
        // REPLACE would delete the author row, and the delete would cascade to the book
        let store = try Store(schema: try Schema(Book.self))
        try await store.save(Book(id: 1, title: "Engines", author: Author(id: "ada", name: "Ada"), editor: nil,
                                  tags: [], chapters: [], ratings: [:], reviewers: []))
        try await store.save(Author(id: "ada", name: "Ada Lovelace"))

        #expect(try await store.rows("SELECT owner, value FROM Q_Book_author") == [[.integer(1), .text("ada")]])
        #expect(try await store.rows("SELECT name FROM Q_Author") == [[.text("Ada Lovelace")]])
    }

    @Test
    func resavingReplacesCollections() async throws {
        let ada = Author(id: "ada", name: "Ada")
        let bob = Author(id: "bob", name: "Bob")
        let store = try Store(schema: try Schema(Book.self))
        try await store.save(Book(id: 1, title: "Draft", author: ada, editor: nil,
                                  tags: ["a", "b"], chapters: [Chapter(title: "Old")],
                                  ratings: ["ada": 2], reviewers: [ada]))
        try await store.save(Book(id: 1, title: "Final", author: ada, editor: bob,
                                  tags: ["c"], chapters: [Chapter(title: "New 1"), Chapter(title: "New 2")],
                                  ratings: ["bob": 5], reviewers: [bob]))

        #expect(try await store.rows("SELECT id, title FROM Q_Book") == [[.integer(1), .text("Final")]])
        // one row per owner, now pointing at the new editor
        #expect(try await store.rows("SELECT owner, value FROM Q_Book_editor") == [[.integer(1), .text("bob")]])
        #expect(try await store.rows("SELECT value FROM Q_Book_tags") == [[.text("c")]])
        #expect(try await store.rows("SELECT key, value FROM Q_Book_ratings") == [[.text("bob"), .integer(5)]])
        #expect(try await store.rows("SELECT value FROM Q_Book_reviewers") == [[.text("bob")]])
        #expect(try await store.rows("""
            SELECT c.title FROM Q_Book_chapters bc JOIN Q_Chapter c ON c.id = bc.value ORDER BY bc."order"
            """) == [[.text("New 1")], [.text("New 2")]])
    }

    @Test
    func resavingCanClearASingleRelationship() async throws {
        let store = try Store(schema: try Schema(Book.self))
        let ada = Author(id: "ada", name: "Ada")
        try await store.save(Book(id: 1, title: "T", author: ada, editor: ada, tags: [], chapters: [], ratings: [:], reviewers: []))
        try await store.save(Book(id: 1, title: "T", author: ada, editor: nil, tags: [], chapters: [], ratings: [:], reviewers: []))

        #expect(try await store.rows("SELECT owner, value FROM Q_Book_editor") == [[.integer(1), .null]])
        #expect(try await store.rows("SELECT owner, value FROM Q_Book_author") == [[.integer(1), .text("ada")]])
    }

    @Test
    func resavingLeavesOtherOwnersCollectionsAlone() async throws {
        let store = try Store(schema: try Schema(SaveShelf.self))
        try await store.save(SaveShelf(id: 1, labels: ["x"]), SaveShelf(id: 2, labels: ["y"]))
        try await store.save(SaveShelf(id: 1, labels: ["z"]))

        #expect(try await store.rows("SELECT owner, value FROM Q_SaveShelf_labels ORDER BY owner") == [
            [.integer(1), .text("z")],
            [.integer(2), .text("y")],
        ])
    }

    // MARK: - Single relationships

    @Test
    func singleRelationshipsAreLinkedThroughJoinTables() async throws {
        let store = try Store(schema: try Schema(SaveTrip.self))
        try await store.save(SaveTrip(name: "away", from: SavePlace(city: "Oslo"), to: SavePlace(city: "Lima")))

        #expect(try await store.rows("SELECT id, city FROM Q_SavePlace ORDER BY id") == [
            [.integer(1), .text("Oslo")],
            [.integer(2), .text("Lima")],
        ])
        #expect(try await store.rows("SELECT id, name FROM Q_SaveTrip") == [[.integer(1), .text("away")]])
        #expect(try await store.rows("SELECT owner, value FROM Q_SaveTrip_from") == [[.integer(1), .integer(1)]])
        #expect(try await store.rows("SELECT owner, value FROM Q_SaveTrip_to") == [[.integer(1), .integer(2)]])
    }

    @Test
    func missingOptionalRelationshipIsNull() async throws {
        let store = try Store(schema: try Schema(SaveTrip.self))
        try await store.save(SaveTrip(name: "stay", from: SavePlace(city: "Oslo"), to: nil))

        // the row exists, recording that the relationship is empty
        #expect(try await store.rows("SELECT owner, value FROM Q_SaveTrip_to") == [[.integer(1), .null]])
        #expect(try await store.rows("SELECT owner, value FROM Q_SaveTrip_from") == [[.integer(1), .integer(1)]])
        #expect(try await store.rows("SELECT COUNT(*) FROM Q_SavePlace") == [[.integer(1)]])
    }

    @Test
    func equalNonIdentifiableValuesGetSeparateRows() async throws {
        // without an id, two equal values are still two values
        let store = try Store(schema: try Schema(SaveTrip.self))
        let home = SavePlace(city: "Oslo")
        try await store.save(SaveTrip(name: "loop", from: home, to: home))

        #expect(try await store.rows("SELECT COUNT(*) FROM Q_SavePlace") == [[.integer(2)]])
    }

    // MARK: - Multi-value relationships

    @Test
    func savesEveryKindOfRelationship() async throws {
        let ada = Author(id: "ada", name: "Ada")
        let bob = Author(id: "bob", name: "Bob")
        let book = Book(id: 7, title: "Engines", author: ada, editor: bob,
                        tags: ["math"], chapters: [Chapter(title: "One"), Chapter(title: "Two")],
                        ratings: ["ada": 5], reviewers: [ada, bob])
        let store = try Store(schema: try Schema(Book.self))
        try await store.save(book)

        // ada and bob are each referenced twice but stored once
        #expect(try await store.rows("SELECT id, name FROM Q_Author ORDER BY id") == [
            [.text("ada"), .text("Ada")],
            [.text("bob"), .text("Bob")],
        ])
        #expect(try await store.rows("SELECT b.id, a.value, e.value FROM Q_Book b JOIN Q_Book_author a ON a.owner = b.id JOIN Q_Book_editor e ON e.owner = b.id") == [
            [.integer(7), .text("ada"), .text("bob")],
        ])
        #expect(try await store.rows("SELECT owner, value FROM Q_Book_tags") == [[.integer(7), .text("math")]])
        #expect(try await store.rows("SELECT owner, key, value FROM Q_Book_ratings") == [
            [.integer(7), .text("ada"), .integer(5)],
        ])
        #expect(try await store.rows("SELECT owner, value FROM Q_Book_reviewers ORDER BY value") == [
            [.integer(7), .text("ada")],
            [.integer(7), .text("bob")],
        ])
        #expect(try await store.rows("""
            SELECT bc.owner, bc."order", c.title
            FROM Q_Book_chapters bc JOIN Q_Chapter c ON c.id = bc.value
            ORDER BY bc."order"
            """) == [
            [.integer(7), .integer(0), .text("One")],
            [.integer(7), .integer(1), .text("Two")],
        ])
    }

    @Test
    func emptyCollectionsInsertNoRows() async throws {
        let book = Book(id: 1, title: "Blank", author: Author(id: "a", name: "A"), editor: nil,
                        tags: [], chapters: [], ratings: [:], reviewers: [])
        let store = try Store(schema: try Schema(Book.self))
        try await store.save(book)

        #expect(try await store.rows("SELECT owner, value FROM Q_Book_editor") == [[.integer(1), .null]])
        for table in ["Q_Book_tags", "Q_Book_chapters", "Q_Book_ratings", "Q_Book_reviewers", "Q_Chapter"] {
            #expect(try await store.rows("SELECT COUNT(*) FROM \(table)") == [[.integer(0)]], "\(table)")
        }
    }

    @Test
    func arraysKeepDuplicatesInOrder() async throws {
        let store = try Store(schema: try Schema(RelScrapbook.self))
        try await store.save(RelScrapbook(pages: [3, 1, 3]))

        #expect(try await store.rows("SELECT id FROM Q_RelScrapbook") == [[.integer(1)]])
        #expect(try await store.rows(#"SELECT owner, "order", value FROM Q_RelScrapbook_pages ORDER BY "order""#) == [
            [.integer(1), .integer(0), .integer(3)],
            [.integer(1), .integer(1), .integer(1)],
            [.integer(1), .integer(2), .integer(3)],
        ])
    }

    @Test
    func sharedAuthorAcrossBooksInOneSaveIsWrittenOnce() async throws {
        let ada = Author(id: "ada", name: "Ada")
        let first = Book(id: 1, title: "First", author: ada, editor: nil, tags: [], chapters: [], ratings: [:], reviewers: [])
        let second = Book(id: 2, title: "Second", author: ada, editor: ada, tags: [], chapters: [], ratings: [:], reviewers: [ada])
        let store = try Store(schema: try Schema(Book.self))
        try await store.save(first, second)

        #expect(try await store.rows("SELECT COUNT(*) FROM Q_Author") == [[.integer(1)]])
        #expect(try await store.rows("SELECT b.id, a.value, e.value FROM Q_Book b JOIN Q_Book_author a ON a.owner = b.id JOIN Q_Book_editor e ON e.owner = b.id ORDER BY b.id") == [
            [.integer(1), .text("ada"), .null],
            [.integer(2), .text("ada"), .text("ada")],
        ])
    }

    // MARK: - Shrinking collections on re-save
    // Re-saving an Identifiable owner must leave only the new collection's rows behind.

    @Test
    func removedSetElementsAreDeleted() async throws {
        let store = try Store(schema: try Schema(Book.self))
        try await store.save(book(tags: ["a", "b", "c"]))
        try await store.save(book(tags: ["b"]))

        #expect(try await store.rows("SELECT owner, value FROM Q_Book_tags") == [[.integer(1), .text("b")]])
    }

    @Test
    func removedIdentifiableSetElementsAreDeletedButKeepTheirRows() async throws {
        let ada = Author(id: "ada", name: "Ada")
        let bob = Author(id: "bob", name: "Bob")
        let store = try Store(schema: try Schema(Book.self))
        try await store.save(book(reviewers: [ada, bob]))
        try await store.save(book(reviewers: [bob]))

        #expect(try await store.rows("SELECT value FROM Q_Book_reviewers") == [[.text("bob")]])
        // an Identifiable value exists in its own right; dropping it from one collection doesn't delete it
        #expect(try await store.rows("SELECT id FROM Q_Author ORDER BY id") == [[.text("ada")], [.text("bob")], [.text("x")]])
    }

    @Test
    func removedPrimitiveArrayElementsAreDeletedAndOrderIsRenumbered() async throws {
        let store = try Store(schema: try Schema(SaveAlbum.self))
        try await store.save(SaveAlbum(id: 1, tracks: ["a", "b", "c", "a"], credits: [:], venues: [:]))
        try await store.save(SaveAlbum(id: 1, tracks: ["c"], credits: [:], venues: [:]))

        #expect(try await store.rows(#"SELECT owner, "order", value FROM Q_SaveAlbum_tracks"#) == [[.integer(1), .integer(0), .text("c")]])
    }

    @Test
    func removedCompositeArrayElementsAreDeleted() async throws {
        let store = try Store(schema: try Schema(Book.self))
        try await store.save(book(chapters: [Chapter(title: "1"), Chapter(title: "2"), Chapter(title: "3")]))
        try await store.save(book(chapters: [Chapter(title: "2")]))

        #expect(try await store.rows("""
            SELECT bc."order", c.title FROM Q_Book_chapters bc JOIN Q_Chapter c ON c.id = bc.value
            """) == [[.integer(0), .text("2")]])
    }

    @Test
    func removedCompositeArrayElementsLeaveNoOrphans() async throws {
        let store = try Store(schema: try Schema(Book.self))
        try await store.save(book(chapters: [Chapter(title: "1"), Chapter(title: "2"), Chapter(title: "3")]))
        try await store.save(book(chapters: [Chapter(title: "2")]))

        // a Chapter has no identity of its own, so one nothing points at could never be reached again
        #expect(try await store.rows("SELECT COUNT(*) FROM Q_Chapter") == [[.integer(1)]])
    }

    @Test
    func removedDictionaryKeysAreDeletedAndChangedValuesUpdated() async throws {
        let store = try Store(schema: try Schema(Book.self))
        try await store.save(book(ratings: ["ada": 1, "bob": 2, "cy": 3]))
        try await store.save(book(ratings: ["bob": 5]))

        #expect(try await store.rows("SELECT key, value FROM Q_Book_ratings") == [[.text("bob"), .integer(5)]])
    }

    @Test
    func removedIdentifiableDictionaryValuesAreDeleted() async throws {
        let ada = Author(id: "ada", name: "Ada")
        let bob = Author(id: "bob", name: "Bob")
        let store = try Store(schema: try Schema(SaveAlbum.self))
        try await store.save(SaveAlbum(id: 1, tracks: [], credits: ["vocals": ada, "drums": bob], venues: [:]))
        try await store.save(SaveAlbum(id: 1, tracks: [], credits: ["drums": ada], venues: [:]))

        #expect(try await store.rows("SELECT key, value FROM Q_SaveAlbum_credits") == [[.text("drums"), .text("ada")]])
        #expect(try await store.rows("SELECT COUNT(*) FROM Q_Author") == [[.integer(2)]])
    }

    @Test
    func removedCompositeDictionaryValuesAreDeleted() async throws {
        let store = try Store(schema: try Schema(SaveAlbum.self))
        try await store.save(SaveAlbum(id: 1, tracks: [], credits: [:],
                                       venues: ["opening": SavePlace(city: "Oslo"), "closing": SavePlace(city: "Lima")]))
        try await store.save(SaveAlbum(id: 1, tracks: [], credits: [:], venues: ["closing": SavePlace(city: "Rome")]))

        #expect(try await store.rows("""
            SELECT v.key, p.city FROM Q_SaveAlbum_venues v JOIN Q_SavePlace p ON p.id = v.value
            """) == [[.text("closing"), .text("Rome")]])
        #expect(try await store.rows("SELECT COUNT(*) FROM Q_SavePlace") == [[.integer(1)]])
    }

    @Test
    func emptiedCollectionsDeleteEverything() async throws {
        let ada = Author(id: "ada", name: "Ada")
        let store = try Store(schema: try Schema(Book.self))
        try await store.save(book(tags: ["a"], chapters: [Chapter(title: "1")], ratings: ["r": 1], reviewers: [ada]))
        try await store.save(book())

        for table in ["Q_Book_tags", "Q_Book_chapters", "Q_Book_ratings", "Q_Book_reviewers"] {
            #expect(try await store.rows("SELECT COUNT(*) FROM \(table)") == [[.integer(0)]], "\(table)")
        }
    }

    @Test
    func shrinkingOneOwnerLeavesOthersAlone() async throws {
        let store = try Store(schema: try Schema(SaveAlbum.self))
        try await store.save(SaveAlbum(id: 1, tracks: ["a", "b"], credits: [:], venues: [:]),
                             SaveAlbum(id: 2, tracks: ["c", "d"], credits: [:], venues: [:]))
        try await store.save(SaveAlbum(id: 1, tracks: [], credits: [:], venues: [:]))

        #expect(try await store.rows(#"SELECT owner, value FROM Q_SaveAlbum_tracks ORDER BY "order""#) == [
            [.integer(2), .text("c")],
            [.integer(2), .text("d")],
        ])
    }

    @Test
    func shrinkingSeveralOwnersInOneSave() async throws {
        let store = try Store(schema: try Schema(SaveAlbum.self))
        try await store.save(SaveAlbum(id: 1, tracks: ["a", "b"], credits: [:], venues: [:]),
                             SaveAlbum(id: 2, tracks: ["c", "d"], credits: [:], venues: [:]))
        try await store.save(SaveAlbum(id: 1, tracks: ["b"], credits: [:], venues: [:]),
                             SaveAlbum(id: 2, tracks: ["d"], credits: [:], venues: [:]))

        #expect(try await store.rows(#"SELECT owner, "order", value FROM Q_SaveAlbum_tracks ORDER BY owner"#) == [
            [.integer(1), .integer(0), .text("b")],
            [.integer(2), .integer(0), .text("d")],
        ])
    }

    @Test
    func replacedToOneValueLeavesNoOrphan() async throws {
        let store = try Store(schema: try Schema(SaveResident.self))
        try await store.save(SaveResident(id: 1, home: SavePlace(city: "Oslo")))
        try await store.save(SaveResident(id: 1, home: SavePlace(city: "Lima")))

        #expect(try await store.rows("SELECT city FROM Q_SavePlace") == [[.text("Lima")]])
    }

    @Test
    func clearedToOneValueLeavesNoOrphan() async throws {
        let store = try Store(schema: try Schema(SaveResident.self))
        try await store.save(SaveResident(id: 1, home: SavePlace(city: "Oslo")))
        try await store.save(SaveResident(id: 1, home: nil))

        #expect(try await store.rows("SELECT owner, value FROM Q_SaveResident_home") == [[.integer(1), .null]])
        #expect(try await store.rows("SELECT COUNT(*) FROM Q_SavePlace") == [[.integer(0)]])
    }

    // MARK: - Cleaning up non-Identifiable values

    @Test
    func onlyJoinTablesToNonIdentifiableValuesHaveCleanup() throws {
        let schema = try Schema(Book.self)
        #expect(try schema.relatedTable(for: Book.self, field: "chapters").cleanup?.sql() ==
                "CREATE TRIGGER IF NOT EXISTS Q_Book_chapters_cleanup AFTER DELETE ON Q_Book_chapters FOR EACH ROW BEGIN DELETE FROM Q_Chapter WHERE id == OLD.value ; END")
        for field in ["tags", "ratings", "reviewers", "author", "editor"] {
            #expect(try schema.relatedTable(for: Book.self, field: field).cleanup == nil, "\(field)")
        }
        #expect(try schema.baseTable(for: Book.self).cleanup == nil)
    }

    @Test
    func deletingAnOwnerDeletesItsNonIdentifiableValues() async throws {
        let ada = Author(id: "ada", name: "Ada")
        let store = try Store(schema: try Schema(Book.self))
        try await store.save(book(chapters: [Chapter(title: "1"), Chapter(title: "2")], reviewers: [ada]))
        try await store.rows("DELETE FROM Q_Book WHERE id = 1")

        // the join rows cascade from the book, and their values follow them
        #expect(try await store.rows("SELECT COUNT(*) FROM Q_Book_chapters") == [[.integer(0)]])
        #expect(try await store.rows("SELECT COUNT(*) FROM Q_Chapter") == [[.integer(0)]])
        #expect(try await store.rows("SELECT id FROM Q_Author ORDER BY id") == [[.text("ada")], [.text("x")]])
    }

    @Test
    func deletingANestedValueDeletesEverythingBelowIt() async throws {
        let tree = SaveFolder(name: "root", children: [
            SaveFolder(name: "a", children: [SaveFolder(name: "a1", children: [SaveFolder(name: "a1x", children: [])])]),
            SaveFolder(name: "b", children: []),
        ])
        let store = try Store(schema: try Schema(SaveFolder.self))
        try await store.save(tree, SaveFolder(name: "unrelated", children: []))
        try await store.rows("DELETE FROM Q_SaveFolder WHERE name = 'root'")

        #expect(try await store.rows("SELECT name FROM Q_SaveFolder") == [[.text("unrelated")]])
        #expect(try await store.rows("SELECT COUNT(*) FROM Q_SaveFolder_children") == [[.integer(0)]])
    }

    @Test
    func topLevelNonIdentifiableValuesAreNotCleanedUp() async throws {
        // a chapter saved directly has no join row, so nothing removes it
        let store = try Store(schema: try Schema(Book.self))
        try await store.save(Chapter(title: "standalone"), book(chapters: [Chapter(title: "1")]))
        try await store.save(book(chapters: []))

        #expect(try await store.rows("SELECT title FROM Q_Chapter") == [[.text("standalone")]])
    }

    @Test
    func reopeningAStoreKeepsOneCleanupTrigger() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "store.sqlite")

        _ = try Store(schema: try Schema(Book.self), location: .file(url))
        _ = try Store(schema: try Schema(Book.self), location: .file(url))

        let triggers = try Connection(location: .file(url)).query("SELECT name FROM sqlite_schema WHERE type = 'trigger'")
        #expect(triggers == [[.text("Q_Book_chapters_cleanup")]])
    }

    /// Book 1, varying only the parts a test cares about.
    private func book(editor: Author? = nil, tags: Set<String> = [], chapters: Array<Chapter> = [],
                       ratings: Dictionary<String, Int> = [:], reviewers: Set<Author> = []) -> Book {
        Book(id: 1, title: "T", author: Author(id: "x", name: "X"), editor: editor,
             tags: tags, chapters: chapters, ratings: ratings, reviewers: reviewers)
    }

    // MARK: - Recursive types

    @Test
    func recursiveTypesHaveTablesReferencingThemselves() throws {
        let table = try relatedTable(for: SaveFolder.self, field: "children")
        #expect(table.columns == [
            .foreignKey(name: "owner", target: TypeDescriptor.for(SaveFolder.self), canBeOptional: false),
            .direct(name: "order", type: .integer, canBeOptional: false),
            .foreignKey(name: "value", target: TypeDescriptor.for(SaveFolder.self), canBeOptional: false),
        ])
    }

    @Test
    func savesNestedValuesOfTheSameType() async throws {
        let tree = SaveFolder(name: "root", children: [
            SaveFolder(name: "a", children: [SaveFolder(name: "a1", children: [])]),
            SaveFolder(name: "b", children: []),
        ])
        let store = try Store(schema: try Schema(SaveFolder.self))
        try await store.save(tree)

        #expect(try await store.rows("SELECT COUNT(*) FROM Q_SaveFolder") == [[.integer(4)]])
        #expect(try await store.rows("""
            SELECT parent.name, c."order", child.name
            FROM Q_SaveFolder_children c
            JOIN Q_SaveFolder parent ON parent.id = c.owner
            JOIN Q_SaveFolder child ON child.id = c.value
            ORDER BY parent.name, c."order"
            """) == [
            [.text("a"), .integer(0), .text("a1")],
            [.text("root"), .integer(0), .text("a")],
            [.text("root"), .integer(1), .text("b")],
        ])
    }

    @Test
    func identifiableRecursiveValuesAreWrittenOnce() async throws {
        // the same leaf reached through two paths gets one row
        let leaf = SaveNode(id: 3, children: [], links: [:])
        let root = SaveNode(id: 1, children: [leaf], links: ["mid": SaveNode(id: 2, children: [leaf], links: [:])])
        let store = try Store(schema: try Schema(SaveNode.self))
        try await store.save(root)

        #expect(try await store.rows("SELECT id FROM Q_SaveNode ORDER BY id") == [[.integer(1)], [.integer(2)], [.integer(3)]])
        #expect(try await store.rows("SELECT owner, value FROM Q_SaveNode_children ORDER BY owner") == [
            [.integer(1), .integer(3)],
            [.integer(2), .integer(3)],
        ])
        #expect(try await store.rows("SELECT owner, key, value FROM Q_SaveNode_links") == [[.integer(1), .text("mid"), .integer(2)]])
    }

    // MARK: - Batching

    @Test
    func valuesOfOneTypeAreInsertedTogether() throws {
        let notes = (1...100).map { SaveNote(text: "\($0)", pinned: false, rating: nil) }
        let (statements, connection) = try writing(notes, schema: try Schema(SaveNote.self))

        #expect(statements.filter { $0.hasPrefix("INSERT") }.count == 1)
        #expect(try connection.query("SELECT COUNT(*), MIN(id), MAX(id) FROM Q_SaveNote") == [[.integer(100), .integer(1), .integer(100)]])
    }

    @Test
    func batchesStayWithinTheParameterLimit() throws {
        // 4 columns per note and room for 9 parameters: 2 rows per statement
        let notes = (1...5).map { SaveNote(text: "\($0)", pinned: false, rating: nil) }
        let (statements, connection) = try writing(notes, schema: try Schema(SaveNote.self), parameterLimit: 9)

        #expect(statements.filter { $0.hasPrefix("INSERT") }.count == 3)
        #expect(try connection.query("SELECT text FROM Q_SaveNote ORDER BY id") == (1...5).map { [.text("\($0)")] })
    }

    @Test
    func baseRowsAreWrittenBeforeJoinRows() throws {
        let books = (1...3).map {
            Book(id: $0, title: "\($0)", author: Author(id: "a\($0)", name: "A"), editor: nil,
                 tags: ["t"], chapters: [Chapter(title: "c")], ratings: ["r": 1], reviewers: [])
        }
        let (statements, _) = try writing(books, schema: try Schema(Book.self))
        let inserts = statements.filter { $0.hasPrefix("INSERT") }

        // one statement per table that has rows: Book, Author, Chapter, and the author, editor, tags, chapters and ratings joins
        #expect(inserts.count == 8)
        // "INSERT INTO Q_<Type>[_<field>] ..."
        let isJoin = { (sql: String) in sql.split(separator: " ")[2].dropFirst(2).contains("_") }
        let lastBase = try #require(inserts.lastIndex { isJoin($0) == false })
        let firstJoin = try #require(inserts.firstIndex(where: isJoin))
        #expect(lastBase < firstJoin)
    }

    @Test
    func resavingSeveralOwnersClearsTheirRowsTogether() throws {
        let shelves = (1...4).map { SaveShelf(id: $0, labels: ["x\($0)"]) }
        let schema = try Schema(SaveShelf.self)
        let connection = try Connection(location: .memory)
        try DefaultMigrator().migrate(existingTables: [:], schema: schema, using: connection)
        _ = try writing(shelves, schema: schema, connection: connection)

        let replacements = (1...4).map { SaveShelf(id: $0, labels: ["y\($0)"]) }
        let (statements, _) = try writing(replacements, schema: schema, connection: connection)

        #expect(statements.filter { $0.hasPrefix("DELETE") }.count == 1)
        #expect(try connection.query("SELECT value FROM Q_SaveShelf_labels ORDER BY owner") == (1...4).map { [.text("y\($0)")] })
    }

    @Test
    func generatedIDsNeverReuseDeletedOnes() async throws {
        let store = try Store(schema: try Schema(SaveNote.self))
        try await store.save(SaveNote(text: "1", pinned: false, rating: nil), SaveNote(text: "2", pinned: false, rating: nil))
        try await store.rows("DELETE FROM Q_SaveNote WHERE id = 2")
        try await store.save(SaveNote(text: "3", pinned: false, rating: nil))

        // AUTOINCREMENT's promise: 2 was issued once, so it's never issued again
        #expect(try await store.rows("SELECT id, text FROM Q_SaveNote ORDER BY id") == [
            [.integer(1), .text("1")],
            [.integer(3), .text("3")],
        ])
    }

    @Test
    func generatedIDsFollowRowsInsertedElsewhere() async throws {
        let store = try Store(schema: try Schema(SaveNote.self))
        try await store.rows("INSERT INTO Q_SaveNote (id, text, pinned) VALUES (41, 'manual', 0)")
        try await store.save(SaveNote(text: "next", pinned: false, rating: nil))

        #expect(try await store.rows("SELECT id FROM Q_SaveNote WHERE text = 'next'") == [[.integer(42)]])
    }

    // MARK: - Helpers

    /// Saves `values` through a `ValueInserter`, returning the SQL of every statement it ran, in order.
    private func writing(_ values: Array<Any>, schema: SwiftStorage.Schema, connection existing: Connection? = nil,
                         parameterLimit: Int? = nil) throws -> (statements: Array<String>, connection: Connection) {
        let connection = try existing ?? {
            let c = try Connection(location: .memory)
            try DefaultMigrator().migrate(existingTables: [:], schema: schema, using: c)
            return c
        }()
        let executor = LimitedExecutor(base: connection, maximumParameterCount: parameterLimit ?? connection.maximumParameterCount)

        final class Log { var statements = Array<String>() }
        let log = Log()
        let context = Unmanaged.passUnretained(log).toOpaque()
        try connection.withHandle { handle in
            sqlite3_trace_v2(handle, UInt32(SQLITE_TRACE_STMT), { _, context, _, sql in
                let log = Unmanaged<Log>.fromOpaque(context!).takeUnretainedValue()
                log.statements.append(String(cString: sql!.assumingMemoryBound(to: CChar.self)))
                return 0
            }, context)
        }
        defer { _ = try? connection.withHandle { sqlite3_trace_v2($0, 0, nil, nil) } }

        try executor.transaction { executor in
            var inserter = ValueInserter(schema: schema, executor: executor)
            for value in values {
                try inserter.add(value, as: TypeDescriptor.for(type(of: value)))
            }
            try inserter.write()
        }
        return (withExtendedLifetime(log) { log.statements }, connection)
    }
}

/// A connection that reports a lower parameter limit, so batching can be tested with a handful of rows.
private struct LimitedExecutor: SQLExecutor {
    let base: Connection
    let maximumParameterCount: Int

    func withHandle<T>(_ perform: (OpaquePointer) throws -> T) throws(SQLiteError) -> T {
        try base.withHandle(perform)
    }
}
