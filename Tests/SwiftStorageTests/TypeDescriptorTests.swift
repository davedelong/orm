//
//  File.swift
//  ORM
//
//  Created by Dave DeLong on 11/22/26.
//

import Foundation
import Testing
@testable import SwiftStorage
import SQLiteSyntax

struct TypeDescriptorTests {
    
    @Test
    func primitiveTypeDescriptor() {
        struct T {
            let name: String
        }
        
        let d = TypeDescriptor(type: T.self)
        #expect(d.fields.count == 1)
        #expect(d.fields[0].name == "name")
        #expect(d.fields[0].keyPath == \T.name)
        #expect(d.fields[0].isOptional == false)
        #expect(d.fields[0].cardinality == .single)
        #expect(d.fields[0].primitiveType == .text)
//        #expect(d.fields[0].referencedType == (String.self) as any Any.Type)
    }
    
    @Test
    func optionalPrimitiveTypeDescriptor() {
        struct T {
            let name: String?
        }
        
        let d = TypeDescriptor(type: T.self)
        #expect(d.fields.count == 1)
        #expect(d.fields[0].name == "name")
        #expect(d.fields[0].keyPath == \T.name)
        #expect(d.fields[0].isOptional == true)
        #expect(d.fields[0].cardinality == .single)
        #expect(d.fields[0].primitiveType == .text)
        //        #expect(d.fields[0].referencedType == (String.self) as any Any.Type)
    }
    
    @Test
    func setPrimitiveTypeDescriptor() {
        struct T {
            let name: Set<String>?
        }
        
        let d = TypeDescriptor(type: T.self)
        #expect(d.fields.count == 1)
        #expect(d.fields[0].name == "name")
        #expect(d.fields[0].keyPath == \T.name)
        #expect(d.fields[0].isOptional == true)
        #expect(d.fields[0].cardinality == .manyUnordered)
        #expect(d.fields[0].primitiveType == nil)
        #expect(d.fields[0].transitiveTypes.count == 1)
        //        #expect(d.fields[0].referencedType == (String.self) as any Any.Type)
    }
    
    @Test
    func arrayPrimitiveTypeDescriptor() {
        struct T {
            let name: Array<String>?
        }
        
        let d = TypeDescriptor(type: T.self)
        #expect(d.fields.count == 1)
        #expect(d.fields[0].name == "name")
        #expect(d.fields[0].keyPath == \T.name)
        #expect(d.fields[0].isOptional == true)
        #expect(d.fields[0].cardinality == .manyOrdered)
        #expect(d.fields[0].primitiveType == nil)
        //        #expect(d.fields[0].referencedType == (String.self) as any Any.Type)
    }
    
    @Test
    func dictionaryPrimitiveTypeDescriptor() {
        struct T {
            let name: Dictionary<String, String>?
        }
        
        let d = TypeDescriptor(type: T.self)
        #expect(d.fields.count == 1)
        #expect(d.fields[0].name == "name")
        #expect(d.fields[0].keyPath == \T.name)
        #expect(d.fields[0].isOptional == true)
        #expect(d.fields[0].cardinality == .keyed(String.self))
        #expect(d.fields[0].primitiveType == nil)
        //        #expect(d.fields[0].referencedType == (String.self) as any Any.Type)
    }
    
    @Test
    func tupleTypeDescriptor() {
        
        let d = TypeDescriptor(type: (Int, String).self)
        #expect(d.name == "(Swift.Int, Swift.String)")
        
        #expect(d.fields.count == 2)
        #expect(d.fields[0].name == ".0")
        #expect(d.fields[0].keyPath == \(Int, String).0)
        #expect(d.fields[0].isOptional == false)
        #expect(d.fields[0].cardinality == .single)
        #expect(d.fields[0].primitiveType == .integer)
        
        #expect(d.fields[1].name == ".1")
        #expect(d.fields[1].keyPath == \(Int, String).1)
        #expect(d.fields[1].isOptional == false)
        #expect(d.fields[1].cardinality == .single)
        #expect(d.fields[1].primitiveType == .text)
    }
    
}
