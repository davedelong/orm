//
//  StoreError.swift
//  ORM
//
//  Created by Dave DeLong on 11/28/26.
//

public enum StoreError: Error {
    
    case schema(SchemaError)
    
    case sqlite(SQLiteError)
    
    /// A table the schema needs already exists in the database, but with an incompatible definition.
    case incompatibleTable(String, Array<TableIncompatibility>)
    
    case cannotSaveNilValue(_ type: any Any.Type)
    case typeNotPartOfSchema(_ type: any Any.Type)
    
    case unknown(any Error)
    
    internal init(_ error: any Error) {
        if let store = error as? StoreError {
            self = store
        } else if let schema = error as? SchemaError {
            self = .schema(schema)
        } else if let sqlite = error as? SQLiteError {
            self = .sqlite(sqlite)
        } else {
            self = .unknown(error)
        }
    }
    
}
