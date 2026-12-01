//
//  StoredTableSupport.swift
//  ORM
//
//  Created by Dave DeLong on 11/27/26.
//

import Foundation
import Testing
@testable import SwiftStorage
import SQLiteSyntax

// Helpers for locating and inspecting a schema's tables.
//
// Tables are always obtained by constructing a `Schema`, never from `StoredTable.tables(for:)`:
// the schema also renames the tables and resolves their statements against each other.

extension SwiftStorage.Schema {

    /// The tables owned by `type`: its base table, followed by the tables for its multi-value fields.
    func tables(for type: any Any.Type) -> Array<StoredTable> {
        let owner = TypeDescriptor.for(type).resolvedTypeDescriptor
        return storedTables.filter { $0.owner == owner }
    }

    /// The table that stores `type` itself.
    func baseTable(for type: any Any.Type, sourceLocation: SourceLocation = #_sourceLocation) throws -> StoredTable {
        let kind = StoredTable.Kind.direct(TypeDescriptor.for(type).resolvedTypeDescriptor)
        return try #require(storedTables.first(where: { $0.kind == kind }), "no table for \(type)", sourceLocation: sourceLocation)
    }

    /// The tables that store `type`'s multi-value fields.
    func relatedTables(for type: any Any.Type) -> Array<StoredTable> {
        tables(for: type).filter {
            if case .multiValue = $0.kind { return true }
            return false
        }
    }

    /// The table that stores `type`'s multi-value field named `field`.
    func relatedTable(for type: any Any.Type, field: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> StoredTable {
        let kind = StoredTable.Kind.multiValue(TypeDescriptor.for(type).resolvedTypeDescriptor, field)
        return try #require(storedTables.first(where: { $0.kind == kind }), "no table for \(type).\(field)", sourceLocation: sourceLocation)
    }
}

// Conveniences that build a schema rooted at `type`.

func baseTable(for type: any Any.Type, sourceLocation: SourceLocation = #_sourceLocation) throws -> StoredTable {
    try SwiftStorage.Schema(type).baseTable(for: type, sourceLocation: sourceLocation)
}

func relatedTables(for type: any Any.Type) throws -> Array<StoredTable> {
    try SwiftStorage.Schema(type).relatedTables(for: type)
}

func relatedTable(for type: any Any.Type, field: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> StoredTable {
    try SwiftStorage.Schema(type).relatedTable(for: type, field: field, sourceLocation: sourceLocation)
}

extension StoredTable {

    /// The type whose values (or multi-value field) this table stores.
    var owner: TypeDescriptor {
        switch kind {
            case .direct(let t): return t
            case .multiValue(let t, _): return t
        }
    }

    var columnNames: Array<String> {
        columns.map { column in
            switch column {
                case .primaryKey(let name, _, _): return name.value
                case .direct(let name, _, _): return name.value
                case .foreignKey(let name, _, _): return name.value
            }
        }
    }

    var primaryKeyNames: Array<String> { primaryKey.map(\.value) }

    /// The generated SQL column definition named `name`.
    func columnDefinition(_ name: String) -> ColumnDefinition? {
        create.columns.first(where: { $0.name.value == name })
    }

    /// The columns of the composite `PRIMARY KEY (…)` table constraint in the generated SQL, if any.
    var primaryKeyConstraintColumns: Array<String>? {
        for constraint in create.constraints {
            guard case .key(.list(.primaryKey, let columns), _) = constraint.constraint else { continue }
            return columns.map { column -> String in
                guard case .columnName(let name) = column.target else { return "<expr>" }
                return name.value
            }
        }
        return nil
    }
}

extension ColumnDefinition {

    /// The name of the table this column's `REFERENCES` clause points at, if any.
    var referencedTable: String? {
        for constraint in constraints {
            if case .foreignKey(let fk) = constraint.constraint { return fk.foreignTable.value }
        }
        return nil
    }
}

/// A connection that reports a lower parameter limit, so batching can be tested with a handful of rows.
struct LimitedExecutor: SQLExecutor {
    let base: Connection
    let maximumParameterCount: Int

    func withHandle<T>(_ perform: (OpaquePointer) throws -> T) throws(SQLiteError) -> T {
        try base.withHandle(perform)
    }
}
