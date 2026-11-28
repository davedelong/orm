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
        #expect(d.fields?.count == 1)
        #expect(d.fields?[0].name == "name")
        #expect(d.fields?[0].keyPath == \T.name)
        #expect(d.fields?[0].type.isOptional == false)
        #expect(d.fields?[0].type.isPrimitive == true)
        #expect(d.fields?[0].type.resolvedType == String.self)
//        #expect(d.fields?[0].referencedType == (String.self) as any Any.Type)
    }
    
    @Test
    func optionalPrimitiveTypeDescriptor() {
        struct T {
            let name: String?
        }
        
        let d = TypeDescriptor(type: T.self)
        #expect(d.fields?.count == 1)
        #expect(d.fields?[0].name == "name")
        #expect(d.fields?[0].keyPath == \T.name)
        #expect(d.fields?[0].type.isOptional == true)
        #expect(d.fields?[0].type.isPrimitive == true)
        #expect(d.fields?[0].type.resolvedType == String.self)
        //        #expect(d.fields?[0].referencedType == (String.self) as any Any.Type)
    }
    
    @Test
    func setPrimitiveTypeDescriptor() {
        struct T {
            let name: Set<String>?
        }
        
        let d = TypeDescriptor(type: T.self)
        #expect(d.fields?.count == 1)
        #expect(d.fields?[0].name == "name")
        #expect(d.fields?[0].keyPath == \T.name)
        #expect(d.fields?[0].type.isOptional == true)
        #expect(d.fields?[0].type.isCollection == true)
        //        #expect(d.fields?[0].referencedType == (String.self) as any Any.Type)
    }
    
    @Test
    func arrayPrimitiveTypeDescriptor() {
        struct T {
            let name: Array<String>?
        }
        
        let d = TypeDescriptor(type: T.self)
        #expect(d.fields?.count == 1)
        #expect(d.fields?[0].name == "name")
        #expect(d.fields?[0].keyPath == \T.name)
        #expect(d.fields?[0].type.isOptional == true)
        #expect(d.fields?[0].type.isCollection == true)
        //        #expect(d.fields?[0].referencedType == (String.self) as any Any.Type)
    }
    
    @Test
    func dictionaryPrimitiveTypeDescriptor() {
        struct T {
            let name: Dictionary<String, String>?
        }
        
        let d = TypeDescriptor(type: T.self)
        #expect(d.fields?.count == 1)
        #expect(d.fields?[0].name == "name")
        #expect(d.fields?[0].keyPath == \T.name)
        #expect(d.fields?[0].type.isOptional == true)
        #expect(d.fields?[0].type.isCollection == true)
        //        #expect(d.fields?[0].referencedType == (String.self) as any Any.Type)
    }
    
    @Test
    func tupleTypeDescriptor() {
        
        let d = TypeDescriptor(type: (Int, String).self)
        #expect(d.name == "(Swift.Int, Swift.String)")
        
        #expect(d.fields?.count == 2)
        #expect(d.fields?[0].name == ".0")
        #expect(d.fields?[0].keyPath == \(Int, String).0)
        #expect(d.fields?[0].type.isOptional == false)
        #expect(d.fields?[0].type.resolvedType == Int.self)
        
        #expect(d.fields?[1].name == ".1")
        #expect(d.fields?[1].keyPath == \(Int, String).1)
        #expect(d.fields?[1].type.isOptional == false)
        #expect(d.fields?[1].type.resolvedType == String.self)
    }
    
}
