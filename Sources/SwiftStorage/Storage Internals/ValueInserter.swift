//
//  ValueInserter.swift
//  ORM
//
//  Created by Dave DeLong on 11/30/26.
//

import SQLite3
import SQLiteSyntax

/// Inserts values, and everything they reference, for the duration of a single save.
internal struct ValueInserter {

    private struct WrittenKey: Hashable {
        let type: ObjectIdentifier
        let id: SQLiteValue
    }

    let schema: Schema
    let executor: any SQLExecutor

    /// Identifiable values already written by this save, so one referenced from several places gets a single row.
    private var written = Dictionary<WrittenKey, SQLiteValue>()
    private var sql = Dictionary<StoredTable.Kind, String>()
    private var deleteSQL = Dictionary<StoredTable.Kind, String>()

    init(schema: Schema, executor: any SQLExecutor) {
        self.schema = schema
        self.executor = executor
    }

    /// Inserts `value`, whose resolved type is `type`, and returns the id foreign keys use to refer to it.
    @discardableResult
    mutating func insert(_ value: Any, as type: TypeDescriptor) throws -> SQLiteValue {
        guard let table = schema.directTable(for: type.id), let fields = type.fields else {
            throw StoreError.typeNotPartOfSchema(type.rawType)
        }

        var writtenKey: WrittenKey?
        if let idField = type.idField {
            let key = WrittenKey(type: type.id, id: try primitive(try self.field(idField, of: value)))
            if let existing = written[key] { return existing }
            writtenKey = key
        }

        let fieldsByName = fields.keyedBy(\.name)
        var bindings = Array<SQLiteValue>()
        for column in table.insertColumns {
            guard let field = fieldsByName[column.name.value] else { throw StoreError.typeNotPartOfSchema(type.rawType) }
            let fieldValue = try self.field(field, of: value)

            switch column {
                case .primaryKey, .direct:
                    bindings.append(try primitive(fieldValue))
                case .foreignKey(_, let target, _):
                    // the referenced row has to exist before this one can point at it
                    if let referenced = unwrap(fieldValue) {
                        bindings.append(try insert(referenced, as: target))
                    } else {
                        bindings.append(.null)
                    }
            }
        }

        let rows = try executor.query(try statement(for: table), bindings)
        guard let id = rows.first?.first else {
            throw SQLiteError(code: SQLITE_ERROR, message: "inserting into \(table.tableName.value) returned no id", handle: nil)
        }
        if let writtenKey { written[writtenKey] = id }

        // multi-value rows point back at this one, so they come after it
        for related in schema.multiValueTables(for: type.id) {
            // only an Identifiable can already have rows; anything else was just created
            if writtenKey != nil, let delete = related.deleteOwned {
                try executor.query(try statement(for: delete, of: related), [id])
            }
            try insertElements(of: value, into: related, owner: id)
        }

        return id
    }

    private mutating func insertElements(of value: Any, into table: StoredTable, owner: SQLiteValue) throws {
        guard case .multiValue(let ownerType, let fieldName) = table.kind,
              let field = ownerType.fields?.first(where: { $0.name == fieldName }) else {
            throw StoreError.typeNotPartOfSchema(Swift.type(of: value))
        }
        let collection = try self.field(field, of: value)

        // (key, order, element) for each row; key and order are only present for the table shapes that have those columns
        let entries: Array<(key: Any?, order: Int?, element: Any)>
        switch collection {
            // a to-one relationship is a single row, whose value may be nil
            case _ where field.type.isComposite:
                entries = [(nil, nil, collection)]
            case let array as any ArrayType:
                entries = array.anyElements.enumerated().map { (nil, $0.offset, $0.element) }
            case let set as any SetType:
                entries = set.anyElements.map { (nil, nil, $0) }
            case let dictionary as any DictionaryType:
                entries = dictionary.anyPairs.map { ($0.key, nil, $0.value) }
            default:
                throw StoreError.typeNotPartOfSchema(Swift.type(of: collection))
        }

        let sql = try statement(for: table)
        for entry in entries {
            var bindings = Array<SQLiteValue>()
            for column in table.insertColumns {
                switch (column.name.value, column) {
                    case ("owner", _):
                        bindings.append(owner)
                    case ("key", _):
                        bindings.append(try primitive(entry.key as Any))
                    case ("order", _):
                        bindings.append(.integer(Int64(entry.order ?? 0)))
                    case (_, .foreignKey(_, let target, _)):
                        // the referenced row has to exist before this one can point at it
                        if let element = unwrap(entry.element) {
                            bindings.append(try insert(element, as: target))
                        } else {
                            bindings.append(.null)
                        }
                    default:
                        bindings.append(try primitive(entry.element))
                }
            }
            try executor.query(sql, bindings)
        }
    }

    private func field(_ field: TypeDescriptor.Field, of value: Any) throws -> Any {
        guard let fieldValue = value[keyPath: field.keyPath] else {
            throw StoreError.typeNotPartOfSchema(Swift.type(of: value))
        }
        return fieldValue
    }

    private func primitive(_ value: Any) throws -> SQLiteValue {
        guard let converted = SQLiteValue(primitive: value) else {
            throw StoreError.typeNotPartOfSchema(Swift.type(of: value))
        }
        return converted
    }

    private mutating func statement(for table: StoredTable) throws -> String {
        if let cached = sql[table.kind] { return cached }
        let text = try table.insert.sql()
        sql[table.kind] = text
        return text
    }

    private mutating func statement(for delete: DeleteStatement, of table: StoredTable) throws -> String {
        if let cached = deleteSQL[table.kind] { return cached }
        let text = try delete.sql()
        deleteSQL[table.kind] = text
        return text
    }
}
