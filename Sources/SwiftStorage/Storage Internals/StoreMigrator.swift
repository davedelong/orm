//
//  StoreMigrator.swift
//  ORM
//
//  Created by Dave DeLong on 11/28/26.
//

import SQLiteSyntax

internal protocol StoreMigrator {
    func migrate(existingTables: Dictionary<Name<Table>, String>, schema: Schema, using connection: any SQLExecutor) throws
}

struct DefaultMigrator: StoreMigrator {
    
    func migrate(existingTables: Dictionary<Name<Table>, String>, schema: Schema, using connection: any SQLExecutor) throws {
        let newTables = schema.storedTables
        
        var actions = Array<any Syntax>()
        
        for table in newTables {
            if let existingSQL = existingTables[table.tableName] {
                
                let (problems, alterations) = table.create.diff(from: existingSQL)
                if problems.isEmpty == false {
                    throw StoreError.incompatibleTable(table.tableName.value, problems)
                }
                actions.append(contentsOf: alterations)
            } else {
                // this is a brand-new table
                actions.append(table.create)
            }
            
        }
        
        // after every table, since a trigger can name any of them
        actions.append(contentsOf: newTables.compactMap(\.cleanup))
        
        var statements = Array<String>()
        // convert the changes to SQL before attempting to execute any
        // this will catch any version requirement mismatches
        for action in actions {
            let sql = try action.sql()
            statements.append(sql)
        }
        
        try connection.transaction { handle in
            try statements.forEach { try handle.execute($0) }
        }
    }
}
