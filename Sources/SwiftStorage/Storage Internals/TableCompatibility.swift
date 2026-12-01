//
//  TableCompatibility.swift
//  ORM
//
//  Created by Dave DeLong on 11/28/26.
//

import SQLiteSyntax

/// A reason a table already in the database can't be used to store what the schema describes.
public enum TableIncompatibility: Equatable, Sendable, CustomStringConvertible {
    /// The existing table's `CREATE TABLE` statement couldn't be parsed.
    case unreadableDefinition(sql: String)
    
    /// The schema needs a column the existing table doesn't have.
    case missingColumn(Name<Column>)
    
    case cannotAlterPrimaryKey
    
    /// The existing table has a column the schema doesn't know about, and rows can't be inserted without a value for it.
    case cannotAddRequiredColumn(ColumnDefinition)
    
    case invalidColumnType(Name<Column>, oldType: TypeName?, newType: TypeName?)
    
    case cannotAlterColumnNullability(ColumnDefinition)
    
    /// The table-level constraints (such as a composite primary key) differ.
    case mismatchedTableConstraints(existing: Array<TableConstraint>, expected: Array<TableConstraint>)
    
    /// The table options (such as `STRICT`) differ.
    case mismatchedTableOptions(existing: Array<TableOptions.OptionsElement>, expected: Array<TableOptions.OptionsElement>)

    public var description: String {
        switch self {
            case .unreadableDefinition(let sql):
                return "unable to parse existing definition: \(sql)"
            case .missingColumn(let name):
                return "missing column '\(name.value)'"
            case .cannotAlterPrimaryKey:
                return "The primary key of a table cannot be altered"
            case .cannotAddRequiredColumn(let name):
                return "Adding column '\(name)' requires it be nullable or provide a default value"
            case .invalidColumnType(let name, oldType: let old, newType: let new):
                return "Cannot change type of column '\(name.value)' from \(old?.sqlDescription ?? "none") to \(new?.sqlDescription ?? "none")"
            case .cannotAlterColumnNullability(let col):
                return "Cannot alter nullability of \(col.name.value)"
            case .mismatchedTableConstraints(let existing, let expected):
                return "table constraints are \(existing), expected \(expected)"
            case .mismatchedTableOptions(let existing, let expected):
                return "table options are \(existing), expected \(expected)"
        }
    }
}

extension CreateTableStatement {
    
    func diff(from existingSQL: String) -> (Array<TableIncompatibility>, Array<AlterTableStatement>) {
        guard let existing = try? CreateTableStatement(parsing: existingSQL) else {
            return ([.unreadableDefinition(sql: existingSQL)], [])
        }
        
        var problems = Array<TableIncompatibility>()
        var alterations = Array<AlterTableStatement>()
        
        let oldColumns = existing.columns.keyed(by: \.name)
        let newColumns = self.columns.keyed(by: \.name)
        
        // columns that aren't needed anymore can be safely dropped, mostly
        let columnsToDrop = Set(oldColumns.keys).subtracting(newColumns.keys)
        for drop in columnsToDrop {
            let oldCol = oldColumns[drop]!
            
            // the primary key cannot be removed
            if oldCol.isPrimaryKey {
                problems.append(.cannotAlterPrimaryKey)
                continue
            }
            
            let alter = AlterTableStatement(tableName: self.tableName, action: .drop(column: drop))
            alterations.append(alter)
        }
        
        let columnsToAdd = Set(newColumns.keys).subtracting(oldColumns.keys)
        for add in columnsToAdd {
            let def = newColumns[add]!
            
            // a primary key cannot be added
            if def.isPrimaryKey {
                problems.append(.cannotAlterPrimaryKey)
                continue
            }
            
            // columns can be added if they are nullable, have a default value, or are generated
            guard def.isNullable || def.hasDefaultValue || def.isGenerated else {
                problems.append(.cannotAddRequiredColumn(def))
                continue
            }
            
            let alter = AlterTableStatement(tableName: self.tableName, action: .add(column: def))
            alterations.append(alter)
        }
        
        let columnsToCheck = Set(newColumns.keys).intersection(oldColumns.keys)
        for col in columnsToCheck {
            let oldCol = oldColumns[col]!
            let newCol = newColumns[col]!
            
            // make sure types match
            var columnTypeIsOK = true
            switch (oldCol.typeName, newCol.typeName) {
                case (.none, .none):
                    // this is ok
                    break
                case (.none, .some(let newType)):
                    // missing column type has blob affinity,
                    // so *adding* a type to an un-typed column must match affinity
                    if newType != .blob {
                        columnTypeIsOK = false
                        problems.append(.invalidColumnType(col, oldType: nil, newType: newType))
                    }
                case (.some(let oldType), .some(let newType)):
                    if oldType != newType {
                        columnTypeIsOK = false
                        problems.append(.invalidColumnType(col, oldType: oldType, newType: newType))
                    }
                case (.some(let oldType), .none):
                    if oldType != .blob {
                        columnTypeIsOK = false
                        problems.append(.invalidColumnType(col, oldType: oldType, newType: nil))
                    }
            }
            guard columnTypeIsOK else { continue }
            
            // can add nullability but not remove it
            switch (oldCol.isNullable, newCol.isNullable) {
                case (false, false):
                    break
                case (false, true):
                    // a column may become nullable
                    alterations.append(AlterTableStatement(tableName: self.tableName, action: .alter(column: col, change: .dropNotNull)))
                    break
                case (true, true):
                    break
                case (true, false):
                    // TODO: this is ok if all existing values are non-null
                    problems.append(.cannotAlterColumnNullability(newCol))
                    continue
            }
        }
        
        if Set(existing.constraints) != Set(self.constraints) {
            problems.append(.mismatchedTableConstraints(existing: existing.constraints, expected: self.constraints))
        }
        
        if Set(existing.options) != Set(self.options) {
            problems.append(.mismatchedTableOptions(existing: existing.options, expected: self.options))
        }
        
        return (problems, alterations)
        
    }
}

extension ColumnDefinition {
    
    private func hasAnyConstraint(where matches: (ColumnConstraint.Constraint) -> Bool) -> Bool {
        constraints.lazy.compactMap(\.constraint).contains(where: matches)
    }
    
    /// A column is nullable unless it has a `NOT NULL` constraint.
    fileprivate var isNullable: Bool { hasAnyConstraint(where: \.isNotNull) == false }
    fileprivate var hasDefaultValue: Bool { hasAnyConstraint(where: \.isDefaultValue) }
    fileprivate var isPrimaryKey: Bool { hasAnyConstraint(where: \.isPrimaryKey) }
    fileprivate var isForeignKey: Bool { hasAnyConstraint(where: \.isForeignKey) }
    fileprivate var isGenerated: Bool { hasAnyConstraint(where: \.isGenerated) }
}

extension ColumnConstraint.Constraint {
    var isKey: Bool { isPrimaryKey || isForeignKey }
    
    var isNotNull: Bool {
        if case .notNull = self { return true }
        return false
    }
    
    var isPrimaryKey: Bool {
        if case .primaryKey = self { return true }
        return false
    }
    
    var isAutoincrementing: Bool {
        if case .primaryKey(_, _, let autoincrement) = self { return autoincrement }
        return false
    }
    
    var isForeignKey: Bool {
        if case .foreignKey = self { return true }
        return false
    }
    
    var isGenerated: Bool {
        if case .generated = self { return true }
        return false
    }
    
    var isDefaultValue: Bool {
        if case .default = self { return true }
        return false
    }
}

extension Syntax {
    fileprivate var sqlDescription: String { (try? sql()) ?? String(describing: self) }
}
