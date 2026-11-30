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

    public func save<A, each T>(_ first: A, _ others: repeat each T) throws(StoreError) {
        // first, get an array of all the values
        var allValuesToSave: Array<Any> = [first]
        repeat allValuesToSave.append(each others)
        
        // unwrap optionals etc
        var valuesGroupedByResolvedTypeID = Dictionary<ObjectIdentifier, [Any]>()
        for value in allValuesToSave {
            let t = type(of: value)
            guard let unwrapped = unwrap(value) else { throw .cannotSaveNilValue(t) }
            
            let id = ObjectIdentifier(t)
            valuesGroupedByResolvedTypeID[id, default: []].append(unwrapped)
        }
        
        // make sure all the types are known, non-relational types
        for (typeID, values) in valuesGroupedByResolvedTypeID {
            guard let table = schema.storedTables.first(where: { $0.directTypeDescriptor?.id == typeID }) else {
                throw .typeNotPartOfSchema(type(of: values[0]))
            }
        }
    }
}
