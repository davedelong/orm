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
    
    public init(storing first: any Any.Type, _ others: any Any.Type..., location: Location = .memory) throws(StoreError) {
        do {
            let types = [first] + others
            let schema = try Schema(types: types)
            try self.init(schema: schema, location: location)
        } catch {
            throw StoreError(error)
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
    
    /// Every stored value of `type`, including ones only saved as part of another value.
    ///
    /// `type` must be one the schema stores directly: one of its types, or a type one of them refers to.
    /// Values come back in the order they were first saved, except an `Identifiable` type with an integer id,
    /// whose id is its row's position, comes back in id order.
    public func fetchAll<T>(_ type: T.Type = T.self) throws(StoreError) -> sending Array<T> {
        let descriptor = TypeDescriptor.for(type)
        guard schema.directTable(for: descriptor.id) != nil else { throw .typeNotPartOfSchema(type) }

        do {
            let values = try connection.transaction(deferred: true) { executor in
                var fetcher = ValueFetcher(schema: schema, executor: executor)
                return try fetcher.fetchAll(descriptor)
            }
            // freshly built structs whose fields are all value types (the schema rejects classes),
            // so nothing in them is shared with the store
            nonisolated(unsafe) let fetched = values.map { $0 as! T }
            return fetched
        } catch {
            throw .init(error)
        }
    }
    
    /// Deletes each value's row, along with its collections and any non-Identifiable values it holds,
    /// in a single transaction. A value that isn't stored is ignored.
    ///
    /// Collections and optional relationships that held a deleted value simply lose it. Deleting a value
    /// that another stored value requires (a non-optional to-one relationship) throws, and nothing is deleted.
    public func delete<A: Identifiable, each T: Identifiable>(_ first: A, _ others: repeat each T) throws(StoreError) {
        var values: Array<Any> = [first]
        repeat values.append(each others)
        
        do {
            var deleter = ValueDeleter(schema: schema)
            // find every row before deleting any, so a bad value doesn't leave the others half-done
            for value in values {
                try deleter.add(value, as: TypeDescriptor.for(type(of: value)))
            }
            try connection.transaction { executor in
                try deleter.delete(using: executor)
            }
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
