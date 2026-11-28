//
//  Store.swift
//  ORM
//
//  Created by Dave DeLong on 11/25/26.
//

import SQLiteSyntax

public actor Store {
    
    public let schema: Schema
    private let tables: Array<StoredTable>
    
    public init(schema: Schema) throws(SchemaError) {
        self.schema = schema
        
        var tables = Array<StoredTable>()
        for type in schema.types {
            tables.append(contentsOf: try StoredTable.tables(for: type))
        }
        self.tables = tables
        
        tables.forEach { print(try! $0.create.sql()) }
    }
    
}
