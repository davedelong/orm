//
//  StoreTests.swift
//  ORM
//
//  Created by Dave DeLong on 11/27/26.
//

import Foundation
import Testing
@testable import SwiftStorage

// Field validation and table generation happen when constructing the `Schema`; see SchemaTests.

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
    
}
