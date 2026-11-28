//
//  Store.swift
//  ORM
//
//  Created by Dave DeLong on 11/25/26.
//

import Foundation
import SQLiteSyntax
import SQLite3

public actor Store {

    public enum Location: Sendable {
        /// A private, temporary database that is discarded when the store is deallocated.
        case memory
        /// A database file, which is created if it doesn't already exist.
        case file(URL)
    }

    public let schema: Schema
    public let location: Location

    private let tables: Array<StoredTable>
    private let connection: Connection

    /// Opens (or creates) the database at `location` and creates any of the schema's tables that don't exist yet.
    public init(schema: Schema, location: Location = .memory) throws(StoreError) {
        self.schema = schema
        self.location = location
        self.tables = schema.storedTables

        do {
            self.connection = try Connection(location: location)
            let existing = try self.connection.tables
            print(existing)
            try self.connection.transaction { handle in
                for table in tables {
                    let sql = try table.create.sql()
                    try handle.execute(sql)
                }
            }
        } catch {
            throw .init(error)
        }
        
    }

    public func save<A, each T>(_ first: A, _ others: repeat each T) {
        
    }
}
