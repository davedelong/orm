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
    private let connection: SQLExecutor
    private let migrator: any StoreMigrator
    
    internal var sqlTableNames: Set<Name<Table>> {
        get throws {
            let tables = try connection.tableDefinitions
            return Set(tables.keys)
        }
    }

    /// Opens (or creates) the database at `location` and creates any of the schema's tables that don't exist yet.
    public init(schema: Schema, location: Location = .memory) throws(StoreError) {
        self.schema = schema
        self.location = location
        self.tables = schema.storedTables
        self.migrator = DefaultMigrator()

        do {
            let connection = try Connection(location: location)
            self.connection = connection
            
            let existingTables = try self.connection.tableDefinitions
            try migrator.migrate(existingTables: existingTables, schema: schema, using: connection)
        } catch {
            throw .init(error)
        }
        
    }

    /// Inserts each value, along with every value it references, in a single transaction.
    ///
    /// Each value's type must be part of the schema. An `Identifiable` value whose id is already stored
    /// updates that row and replaces its collections; one that appears more than once in a call is written once.
    /// If anything fails, nothing from the call is kept.
    public func save<A, each T>(_ first: A, _ others: repeat each T) throws(StoreError) {
        var allValuesToSave: Array<Any> = [first]
        repeat allValuesToSave.append(each others)
        
        // check every value before writing any, so a bad one doesn't leave the others half-done
        var resolved = Array<(value: Any, type: TypeDescriptor)>()
        for value in allValuesToSave {
            guard let unwrapped = unwrap(value) else { throw .cannotSaveNilValue(type(of: value)) }
            
            let descriptor = TypeDescriptor.for(type(of: unwrapped))
            guard schema.directTable(for: descriptor.id) != nil else { throw .typeNotPartOfSchema(descriptor.rawType) }
            resolved.append((unwrapped, descriptor))
        }
        
        do {
            try connection.transaction { executor in
                var inserter = ValueInserter(schema: schema, executor: executor)
                for (value, type) in resolved {
                    try inserter.add(value, as: type)
                }
                try inserter.write()
            }
        } catch {
            throw .init(error)
        }
    }
    
    /// Every stored value of `type`, in the order they were first saved.
    ///
    /// `type` must be one the schema stores directly: one of its types, or a type one of them refers to.
    public func fetchAll<T>(_ type: T.Type = T.self) throws(StoreError) -> Array<T> {
        let descriptor = TypeDescriptor.for(type)
        guard schema.directTable(for: descriptor.id) != nil else { throw .typeNotPartOfSchema(type) }

        do {
            let values = try connection.transaction(deferred: true) { executor in
                try ValueFetcher(schema: schema, executor: executor).fetchAll(descriptor)
            }
            return values.map { $0 as! T }
        } catch {
            throw .init(error)
        }
    }
    
    /// Every row `sql` produces. For tests and debugging.
    internal func rows(_ sql: String, _ bindings: Array<SQLiteValue> = []) throws(StoreError) -> Array<Array<SQLiteValue>> {
        do {
            return try connection.query(sql, bindings)
        } catch {
            throw .sqlite(error)
        }
    }
}
