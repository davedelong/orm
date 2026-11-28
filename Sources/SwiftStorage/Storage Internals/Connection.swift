//
//  Connection.swift
//  ORM
//
//  Created by Dave DeLong on 11/28/26.
//

import Foundation
import SQLite3
import SQLiteSyntax

/// An error reported by SQLite.
public struct SQLiteError: Error, CustomStringConvertible {
    /// The SQLite result code, e.g. `SQLITE_CANTOPEN`.
    public let code: Int32
    public let message: String

    public var description: String { "SQLite error \(code): \(message)" }
}

protocol SQLExecutor {
    func execute(_ sql: String) throws(SQLiteError)
}

/// An open `sqlite3` database handle.
///
/// Not thread-safe: it is opened with `SQLITE_OPEN_NOMUTEX`, and relies on its owner
/// (the `Store` actor) to serialize access.
internal final class Connection: SQLExecutor {

    let handle: OpaquePointer

    init(location: Store.Location) throws(SQLiteError) {
        let path: String
        switch location {
            case .memory: path = ":memory:"
            case .file(let url): path = url.path(percentEncoded: false)
        }

        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX
        let rc = sqlite3_open_v2(path, &db, flags, nil)

        guard rc == SQLITE_OK, let db else {
            // sqlite3_open_v2 usually returns a handle even on failure, purely so the error can be read from it
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? String(cString: sqlite3_errstr(rc))
            sqlite3_close_v2(db)
            throw SQLiteError(code: rc, message: message)
        }

        self.handle = db
        sqlite3_extended_result_codes(db, 1)

        // foreign key enforcement is off by default, per connection
        try execute("PRAGMA foreign_keys = ON")
    }

    deinit {
        sqlite3_close_v2(handle)
    }
    
    var tables: Array<CreateTableStatement> {
        get throws(SQLiteError) {
            let strs = try strings("SELECT sql FROM sqlite_schema WHERE type = 'table'")
            var statements = Array<CreateTableStatement>()
            for str in strs {
                do {
                    let stmt = try CreateTableStatement(parsing: str)
                    statements.append(stmt)
                } catch {
                    print("ERROR", error)
                }
            }
            return statements
        }
    }

    /// Executes one or more SQL statements that produce no results.
    func execute(_ sql: String) throws(SQLiteError) {
        var errorMessage: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(handle, sql, nil, nil, &errorMessage)
        guard rc == SQLITE_OK else {
            let message = errorMessage.map { String(cString: $0) } ?? lastErrorMessage
            sqlite3_free(errorMessage)
            throw SQLiteError(code: rc, message: message)
        }
    }

    /// Runs `body` inside a transaction, committing if it succeeds and rolling back if it throws.
    func transaction<T>(_ body: (SQLExecutor) throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE TRANSACTION")
        do {
            let result = try body(self)
            try execute("COMMIT TRANSACTION")
            return result
        } catch {
            try? execute("ROLLBACK TRANSACTION")
            throw error
        }
    }

    private var lastErrorMessage: String { String(cString: sqlite3_errmsg(handle)) }
    
    /// The first column of each row `sql` produces, as text.
    private func strings(_ sql: String) throws(SQLiteError) -> Array<String> {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else {
            throw SQLiteError(code: sqlite3_errcode(handle), message: String(cString: sqlite3_errmsg(handle)))
        }
        defer { sqlite3_finalize(statement) }
        
        var results = Array<String>()
        while sqlite3_step(statement) == SQLITE_ROW {
            results.append(String(cString: sqlite3_column_text(statement, 0)))
        }
        return results
    }
}
