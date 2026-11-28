//
//  SchemaTests.swift
//  ORM
//
//  Created by Dave DeLong on 11/22/26.
//

import Foundation
import Testing
@testable import SwiftStorage
import SQLiteSyntax

// Declared at file scope (and not fileprivate) so that `String(reflecting:)`,
// and therefore the generated table names, is stable and readable.
struct SchemaPerson: Identifiable {
    let id: Int
    let name: String
    let nickname: String?
}

struct SchemaNote {
    let text: String
    let pinned: Bool
}

struct SchemaTagged {
    let title: String
    let tags: Set<Int>
}

struct SchemaLabeled {
    let title: String
    let labels: Set<String>
}

struct SchemaTests {
    
    // MARK: - Core types
    
    @Test
    func singleCoreType() throws {
        struct A {
            let a: String
        }
        
        let s = try Schema(A.self)
        #expect(s.coreTypes.count == 1)
    }
    
    @Test
    func multipleCoreType() throws {
        struct A {
            let a: String
        }
        struct B {
            let b: String
        }
        
        let s = try Schema(A.self, B.self)
        #expect(s.coreTypes.count == 2)
    }
    
    @Test
    func transitiveCoreType() throws {
        struct A {
            let a: String
            let b: B
        }
        struct B {
            let b: String
        }
        
        let s = try Schema(A.self)
        #expect(s.coreTypes.count == 2)
    }
    
    @Test func emptySchema() {
        #expect(throws: SchemaError.emptySchema, performing: { try Schema(String.self) })
    }
    
    @Test func invalidSchema() {
        class C { }
        #expect(throws: SchemaError.unsupportedType(C.self), performing: { try Schema(C.self) })
    }
    
    // MARK: - Field validation
    
    @Test func emptyType() {
        struct S { }
        #expect(throws: SchemaError.emptyType(S.self), performing: { try Schema(S.self) })
    }
    
    @Test func invalidIDType() {
        struct S: Identifiable {
            let id: ID
        }
        struct ID: Hashable { }
        // the error carries the offending id type, not the type that declares it
        #expect(throws: SchemaError.invalidIdentifierType(ID.self), performing: { try Schema(S.self) })
    }
    
    @Test func optionalIDType() {
        struct S: Identifiable {
            let id: String?
        }
        #expect(throws: SchemaError.identifierCannotBeOptional(S.self), performing: { try Schema(S.self) })
    }
    
    @Test func nestedOptional() {
        struct S {
            let name: String??
        }
        #expect(throws: SchemaError.invalidNestedOptional(S.self, "name"), performing: { try Schema(S.self) })
    }
    
    @Test func optionalSet() {
        struct S {
            var names: Set<String>?
        }
        #expect(throws: SchemaError.multiValueFieldsCannotBeOptional(S.self, "names"), performing: { try Schema(S.self) })
    }
    
    @Test func nestedSet() {
        struct S {
            var names: Set<Set<String>>
        }
        #expect(throws: SchemaError.multiValueFieldsCannotBeNested(S.self, "names"), performing: { try Schema(S.self) })
    }
    
    @Test func nestedOptionalsSet() {
        struct S {
            var names: Set<String?>
        }
        #expect(throws: SchemaError.multiValueFieldsCannotNestOptionals(S.self, "names"), performing: { try Schema(S.self) })
    }
    
    @Test func optionalKeys() {
        struct S {
            var names: Dictionary<String?, String>
        }
        #expect(throws: SchemaError.dictionaryKeyCannotBeOptional(S.self, "names"), performing: { try Schema(S.self) })
    }
    
    @Test func primitiveKeys() {
        struct S {
            var names: Dictionary<A, String>
        }
        struct A: Hashable {
            let a: String
        }
        #expect(throws: SchemaError.dictionaryKeyMustBePrimitive(S.self, "names"), performing: { try Schema(S.self) })
    }
    
    @Test func invalidTransitiveTypeFailsSchema() {
        // validation covers types pulled in transitively, not just the ones passed in
        struct Outer {
            let inner: Inner
        }
        struct Inner {
            let name: String??
        }
        #expect(throws: SchemaError.invalidNestedOptional(Inner.self, "name"), performing: { try Schema(Outer.self) })
    }
    
    // MARK: - Stored tables
    
    @Test
    func schemaHasTablesForEveryCoreType() throws {
        let schema = try Schema(SchemaPerson.self, SchemaNote.self)
        #expect(Set(schema.storedTables.map(\.kind)) == [
            .direct(TypeDescriptor.for(SchemaPerson.self)),
            .direct(TypeDescriptor.for(SchemaNote.self)),
        ])
    }
    
    @Test
    func schemaHasTablesForTransitiveTypes() throws {
        let schema = try Schema(Book.self)
        let names = Set(schema.storedTables.map(\.tableName.value))
        #expect(names.isSuperset(of: [
            "Q_SwiftStorageTests.Book",
            "Q_SwiftStorageTests.Author",       // via a single relationship
            "Q_SwiftStorageTests.Chapter",      // only via `chapters: Array<Chapter>`
            "Q_SwiftStorageTests.Book_tags",
        ]))
    }
    
    @Test
    func schemaHasNoDuplicateTables() throws {
        // Author is reached as `Author`, `Author?`, and `Set<Author>`
        let schema = try Schema(Book.self)
        let names = schema.storedTables.map(\.tableName.value)
        #expect(names.count == Set(names).count, "\(names)")
    }
    
    @Test
    func schemaWithMultiValueFieldHasRelationshipTable() throws {
        let schema = try Schema(SchemaTagged.self)
        #expect(schema.storedTables.map(\.kind) == [
            .direct(TypeDescriptor.for(SchemaTagged.self)),
            .multiValue(TypeDescriptor.for(SchemaTagged.self), "tags"),
        ])
    }
    
    @Test
    func stringSetIsNotANestedMultiValue() throws {
        // `String` is a `Sequence`, but must not be treated as a nested multi-value
        let schema = try Schema(SchemaLabeled.self)
        #expect(schema.storedTables.count == 2)
    }
    
    // MARK: - Table generation
    
    @Test
    func typeWithoutCollectionsProducesOnlyABaseTable() throws {
        let tables = try storedTables(for: SchemaPerson.self)
        #expect(tables.map(\.kind) == [.direct(TypeDescriptor.for(SchemaPerson.self))])
    }
    
    @Test
    func nonCompositeTypeProducesNoTables() throws {
        #expect(try storedTables(for: String.self).isEmpty)
    }
    
    @Test
    func identifiableTypeTable() throws {
        let table = try baseTable(for: SchemaPerson.self)
        
        #expect(table.tableName.value == "Q_SwiftStorageTests.SchemaPerson")
        #expect(table.columns == [
            .primaryKey(name: "id", type: .integer, autoincrement: false),
            .direct(name: "name", type: .text, canBeOptional: false),
            .direct(name: "nickname", type: .text, canBeOptional: true),
        ])
        #expect(table.primaryKeyNames == ["id"])
    }
    
    @Test
    func unidentifiedTypeGetsImplicitID() throws {
        let table = try baseTable(for: SchemaNote.self)
        
        #expect(table.columns == [
            .primaryKey(name: "id", type: .integer, autoincrement: true),
            .direct(name: "text", type: .text, canBeOptional: false),
            .direct(name: "pinned", type: .integer, canBeOptional: false),
        ])
        #expect(table.primaryKeyNames == ["id"])
    }
    
    @Test
    func idColumnIsFirst() throws {
        struct Late: Identifiable {
            let name: String
            let id: String
        }
        let table = try baseTable(for: Late.self)
        #expect(table.columnNames.first == "id")
    }
    
    @Test
    func createTableSQL() throws {
        let table = try baseTable(for: SchemaPerson.self)
        let sql = try table.create.sql()
        
        #expect(sql.hasPrefix("CREATE TABLE IF NOT EXISTS"))
        #expect(sql.contains("Q_SwiftStorageTests.SchemaPerson"))
        #expect(sql.contains("PRIMARY KEY"))
        #expect(sql.contains("NOT NULL"))
        #expect(sql.hasSuffix("STRICT"))
    }
    
    @Test
    func baseTableHasNoCompositePrimaryKeyConstraint() throws {
        // the single "id" primary key is declared on the column itself
        let table = try baseTable(for: SchemaPerson.self)
        #expect(table.primaryKeyConstraintColumns == nil)
    }
    
}
