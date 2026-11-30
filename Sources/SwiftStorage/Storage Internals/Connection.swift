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
    
    internal init(code: Int32?, message: String?, handle: OpaquePointer?) {
        let resolvedCode = code ?? handle.map { sqlite3_errcode($0) } ?? SQLITE_ERROR
        let resolvedMsg = message ?? handle.map { String(cString: sqlite3_errmsg($0)) } ?? String(cString: sqlite3_errstr(resolvedCode))
        
        self.code = resolvedCode
        self.message = resolvedMsg
    }
}

protocol SQLExecutor {
    func withHandle<T>(_ perform: (OpaquePointer) throws -> T) throws(SQLiteError) -> T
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
        
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX
        let rc = sqlite3_open_v2(path, &handle, flags, nil)
        
        guard rc == SQLITE_OK, let handle else {
            // sqlite3_open_v2 usually returns a handle even on failure, purely so the error can be read from it
            let error = SQLiteError(code: rc, message: nil, handle: handle)
            sqlite3_close_v2(handle)
            throw error
        }
        
        self.handle = handle
        sqlite3_extended_result_codes(handle, 1)
        
        // foreign key enforcement is off by default, per connection
        try execute("PRAGMA foreign_keys = ON")
        // a cleanup trigger deleting a nested value cascades into the same join table, which needs the trigger to fire again
        try execute("PRAGMA recursive_triggers = ON")
    }
    
    deinit {
        sqlite3_close_v2(handle)
    }
    
    func withHandle<T>(_ perform: (OpaquePointer) throws -> T) throws(SQLiteError) -> T {
        do {
            return try perform(handle)
        } catch let err as SQLiteError {
            throw err
        } catch {
            throw .init(code: SQLITE_ERROR, message: "\(error)", handle: nil)
        }
    }
    
    
}

extension SQLExecutor {
    
    /// Executes one or more SQL statements that produce no results.
    func execute(_ sql: String) throws(SQLiteError) {
        try withHandle { handle in
            var errorMessage: UnsafeMutablePointer<CChar>?
            let rc = sqlite3_exec(handle, sql, nil, nil, &errorMessage)
            guard rc == SQLITE_OK else {
                let message = errorMessage.map { String(cString: $0) }
                sqlite3_free(errorMessage)
                throw SQLiteError(code: rc, message: message, handle: handle)
            }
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
    
    /// The most parameters one statement may bind (`SQLITE_LIMIT_VARIABLE_NUMBER`).
    var maximumParameterCount: Int {
        get throws(SQLiteError) {
            try withHandle { Int(sqlite3_limit($0, SQLITE_LIMIT_VARIABLE_NUMBER, -1)) }
        }
    }

    /// Runs a single statement with `bindings` as its parameters, returning every row it produces.
    @discardableResult
    func query(_ sql: String, _ bindings: Array<SQLiteValue> = []) throws(SQLiteError) -> Array<Array<SQLiteValue>> {
        return try withHandle { handle -> Array<Array<SQLiteValue>> in
            var prepared: OpaquePointer?
            var rc = sqlite3_prepare_v2(handle, sql, -1, &prepared, nil)
            guard rc == SQLITE_OK, let statement = prepared else {
                throw SQLiteError(code: rc, message: nil, handle: handle)
            }
            defer { sqlite3_finalize(statement) }

            for (offset, value) in bindings.enumerated() {
                rc = value.bind(to: statement, at: Int32(offset + 1))
                guard rc == SQLITE_OK else { throw SQLiteError(code: rc, message: nil, handle: handle) }
            }

            let columnCount = sqlite3_column_count(statement)
            var results = Array<Array<SQLiteValue>>()
            rc = sqlite3_step(statement)
            while rc == SQLITE_ROW {
                results.append((0 ..< columnCount).map { SQLiteValue(column: $0, of: statement) })
                rc = sqlite3_step(statement)
            }
            guard rc == SQLITE_DONE else { throw SQLiteError(code: rc, message: nil, handle: handle) }
            return results
        }
    }

    /// The `CREATE TABLE` text of each table in the database, keyed by lowercased table name.
    /// SQLite's internal tables (like `sqlite_sequence`) are excluded.
    var tableDefinitions: Dictionary<Name<Table>, String> {
        get throws(SQLiteError) {
            var definitions = Dictionary<Name<Table>, String>()
            for row in try rows("SELECT name, sql FROM sqlite_schema WHERE type = 'table'") {
                guard let name = row[0], let sql = row[1], name.hasPrefix("sqlite_") == false else { continue }
                definitions[Name(name)] = sql
            }
            return definitions
        }
    }
    
    /// Every column of each row `sql` produces, as text (`nil` for NULL).
    private func rows(_ sql: String) throws(SQLiteError) -> Array<Array<String?>> {
        return try withHandle { handle -> Array<Array<String?>> in
            var statement: OpaquePointer?
            var rc = sqlite3_prepare_v2(handle, sql, -1, &statement, nil)
            guard rc == SQLITE_OK else {
                throw SQLiteError(code: rc, message: nil, handle: handle)
            }
            defer { sqlite3_finalize(statement) }
            
            let columnCount = sqlite3_column_count(statement)
            var results = Array<Array<String?>>()
            rc = sqlite3_step(statement)
            while rc == SQLITE_ROW {
                results.append((0 ..< columnCount).map { i in
                    sqlite3_column_text(statement, i).map { String(cString: $0) }
                })
                rc = sqlite3_step(statement)
            }
            guard rc == SQLITE_DONE else { throw SQLiteError(code: rc, message: nil, handle: handle) }
            return results
        }
    }
}
