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

// Helpers for locating and inspecting the tables `StoredTable.tables(for:)` produces.

func storedTables(for type: any Any.Type) throws -> Array<StoredTable> {
    try StoredTable.tables(for: TypeDescriptor.for(type))
}

/// The table that stores `type` itself.
func baseTable(for type: any Any.Type, sourceLocation: SourceLocation = #_sourceLocation) throws -> StoredTable {
    let kind = StoredTable.Kind.direct(TypeDescriptor.for(type))
    return try #require(try storedTables(for: type).first(where: { $0.kind == kind }), sourceLocation: sourceLocation)
}

/// The tables that store `type`'s multi-value fields.
func relatedTables(for type: any Any.Type) throws -> Array<StoredTable> {
    try storedTables(for: type).filter {
        if case .multiValue = $0.kind { return true }
        return false
    }
}

/// The table that stores `type`'s multi-value field named `field`.
func relatedTable(for type: any Any.Type, field: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> StoredTable {
    let kind = StoredTable.Kind.multiValue(TypeDescriptor.for(type), field)
    return try #require(try storedTables(for: type).first(where: { $0.kind == kind }), sourceLocation: sourceLocation)
}

extension StoredTable {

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
