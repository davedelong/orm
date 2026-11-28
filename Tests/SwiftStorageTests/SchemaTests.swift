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
    
    @Test func constructionDoesNotValidateFields() throws {
        // field-level validation happens when creating a Store (see StoreTests),
        // so an otherwise-invalid type still produces a Schema
        struct S {
            let name: String??
        }
        let s = try Schema(S.self)
        #expect(s.coreTypes.count == 1)
    }
    
}
