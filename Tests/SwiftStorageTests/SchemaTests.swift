//
//  SchemaTests.swift
//  ORM
//
//  Created by Dave DeLong on 11/22/26.
//

import Foundation
import Testing
@testable import SwiftStorage

struct SchemaTests {
    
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
    
    @Test func emptyType() {
        struct S { }
        #expect(throws: SchemaError.emptyType(S.self), performing: { try Schema(S.self) })
    }
    
    @Test func invalidIDType() {
        struct S: Identifiable {
            let id: ID
        }
        struct ID: Hashable { }
        #expect(throws: SchemaError.invalidIdentifierType(S.self), performing: { try Schema(S.self) })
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
    
    @Test func primitiveValues() {
        struct S {
            var names: Dictionary<A, String>
        }
        struct A: Hashable {
            let a: String
        }
        #expect(throws: SchemaError.dictionaryKeyMustBePrimitive(S.self, "names"), performing: { try Schema(S.self) })
    }
    
    
}
