//
//  StoreError.swift
//  ORM
//
//  Created by Dave DeLong on 11/28/26.
//

public enum StoreError: Error {
    
    case schema(SchemaError)
    case sqlite(SQLiteError)
    case unknown(any Error)
    
    internal init(_ error: any Error) {
        if let schema = error as? SchemaError {
            self = .schema(schema)
        } else if let sqlite = error as? SQLiteError {
            self = .sqlite(sqlite)
        } else {
            self = .unknown(error)
        }
    }
    
}
