//
//  File.swift
//  ORM
//
//  Created by Dave DeLong on 11/22/26.
//

import Foundation

public struct Schema {
    
    internal var types: Array<TypeDescriptor>
    
    public init(_ first: any Any.Type, _ others: any Any.Type...) {
        var unprocessed = [first] + others
        var seen = Set<TypeDescriptor.ID>()
        
        self.types = []
        
        while unprocessed.isEmpty == false {
            let next = unprocessed.removeFirst()
            if isAnyPrimitiveType(next) { continue }
            
            let t = TypeDescriptor(type: next)
            guard seen.insert(t.id).inserted == true else { continue }
            self.types.append(t)
            
            let additional = t.fields.flatMap(\.transitiveTypes)
            unprocessed.append(contentsOf: additional)
        }
        
        print(self.types)
    }
    
}
