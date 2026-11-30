//
//  ValueInserter.swift
//  ORM
//
//  Created by Dave DeLong on 11/30/26.
//

import SQLite3
import SQLiteSyntax

/// Collects the rows for a single save, then writes each table's rows with as few statements as possible.
///
/// Every row's id is known before anything is written (an Identifiable's own id, or one allocated here),
/// so values can be gathered from the whole save first and the rows written table by table afterwards.
internal struct ValueInserter {

    private struct WrittenKey: Hashable {
        let type: ObjectIdentifier
        let id: SQLiteValue
    }

    private struct StatementKey: Hashable {
        let table: StoredTable.Kind
        let isDelete: Bool
        let count: Int
    }

    private struct PendingRows {
        let table: StoredTable
        var rows = Array<Array<SQLiteValue>>()
        /// Owners whose existing rows must go before `rows` are written.
        var ownersToClear = Array<SQLiteValue>()
    }

    let schema: Schema
    let executor: any SQLExecutor

    /// Identifiable values already gathered by this save, so one referenced from several places gets a single row.
    private var written = Set<WrittenKey>()
    private var nextID = Dictionary<StoredTable.Kind, Int64>()
    private var pending = Dictionary<StoredTable.Kind, PendingRows>()
    /// Tables in the order they were first reached, so the writes are deterministic.
    private var tableOrder = Array<StoredTable.Kind>()
    private var sql = Dictionary<StatementKey, String>()

    init(schema: Schema, executor: any SQLExecutor) {
        self.schema = schema
        self.executor = executor
    }

    /// Gathers the rows for `value`, whose resolved type is `type`, and everything it references.
    /// Returns the id that other rows use to refer to it.
    @discardableResult
    mutating func add(_ value: Any, as type: TypeDescriptor) throws -> SQLiteValue {
        guard let table = schema.directTable(for: type.id), let fields = type.fields else {
            throw StoreError.typeNotPartOfSchema(type.rawType)
        }

        let id: SQLiteValue
        let isIdentifiable: Bool
        if let idField = type.idField {
            id = try primitive(try self.field(idField, of: value))
            guard written.insert(WrittenKey(type: type.id, id: id)).inserted else { return id }
            isIdentifiable = true
        } else {
            id = try allocateID(in: table)
            isIdentifiable = false
        }

        let fieldsByName = fields.keyedBy(\.name)
        var row = Array<SQLiteValue>()
        for column in table.insertColumns {
            switch column {
                case .primaryKey:
                    row.append(id)
                case .direct(let name, _, _):
                    guard let field = fieldsByName[name.value] else { throw StoreError.typeNotPartOfSchema(type.rawType) }
                    row.append(try primitive(try self.field(field, of: value)))
                case .foreignKey:
                    // base tables are written before join tables, but in no particular order among themselves
                    preconditionFailure("relationships are stored in join tables, not on \(table.tableName.value)")
            }
        }
        append(row, to: table)

        for related in schema.multiValueTables(for: type.id) {
            // only an Identifiable can already have rows; anything else was just created
            if isIdentifiable {
                pending[related.kind, default: PendingRows(table: related)].ownersToClear.append(id)
            }
            try addElements(of: value, into: related, owner: id)
        }

        return id
    }

    /// Writes everything gathered so far.
    mutating func write() throws {
        let limit = try executor.maximumParameterCount
        // join rows reference both their owner and their value, so every base row has to exist first
        let direct = tableOrder.filter { pending[$0]?.table.directTypeDescriptor != nil }
        let related = pending.keys.filter { pending[$0]?.table.directTypeDescriptor == nil }
            .sorted { $0.orderingName < $1.orderingName }

        for kind in direct + related {
            guard let batch = pending[kind] else { continue }
            for owners in batch.ownersToClear.chunks(of: limit) {
                guard let delete = batch.table.deleteOwned(ownerCount: owners.count) else { continue }
                try executor.query(try statement(StatementKey(table: kind, isDelete: true, count: owners.count), delete), Array(owners))
            }

            let rowsPerStatement = max(1, limit / max(1, batch.table.insertColumns.count))
            for rows in batch.rows.chunks(of: rowsPerStatement) {
                let insert = batch.table.insert(rowCount: rows.count)
                try executor.query(try statement(StatementKey(table: kind, isDelete: false, count: rows.count), insert), rows.flatMap { $0 })
            }
        }
        pending.removeAll()
        tableOrder.removeAll()
    }

    private mutating func addElements(of value: Any, into table: StoredTable, owner: SQLiteValue) throws {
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

        for entry in entries {
            var row = Array<SQLiteValue>()
            for column in table.insertColumns {
                switch (column.name.value, column) {
                    case ("owner", _):
                        row.append(owner)
                    case ("key", _):
                        row.append(try primitive(entry.key as Any))
                    case ("order", _):
                        row.append(.integer(Int64(entry.order ?? 0)))
                    case (_, .foreignKey(_, let target, _)):
                        if let element = unwrap(entry.element) {
                            row.append(try add(element, as: target))
                        } else {
                            row.append(.null)
                        }
                    default:
                        row.append(try primitive(entry.element))
                }
            }
            append(row, to: table)
        }
    }

    private mutating func append(_ row: Array<SQLiteValue>, to table: StoredTable) {
        if tableOrder.contains(table.kind) == false { tableOrder.append(table.kind) }
        pending[table.kind, default: PendingRows(table: table)].rows.append(row)
    }

    /// The next id for a non-Identifiable row of `table`.
    private mutating func allocateID(in table: StoredTable) throws -> SQLiteValue {
        let id: Int64
        if let next = nextID[table.kind] {
            id = next
        } else {
            // AUTOINCREMENT never reuses an id, even a deleted one, so start past both the highest row and the highest ever issued.
            // The save's transaction is IMMEDIATE, so no other connection can claim these before they're written.
            let name = table.tableName.value
            let highest = try executor.query("""
                SELECT MAX(x) FROM (
                    SELECT MAX(id) AS x FROM "\(name)"
                    UNION ALL SELECT seq FROM sqlite_sequence WHERE name = ?
                )
                """, [.text(name)])
            if case .integer(let last) = highest.first?.first {
                id = last + 1
            } else {
                id = 1
            }
        }
        nextID[table.kind] = id + 1
        return .integer(id)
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

    private mutating func statement(_ key: StatementKey, _ syntax: some Syntax) throws -> String {
        if let cached = sql[key] { return cached }
        let text = try syntax.sql()
        sql[key] = text
        return text
    }
}

extension StoredTable.Kind {
    fileprivate var orderingName: String {
        switch self {
            case .direct(let t): return t.name
            case .multiValue(let t, let f): return "\(t.name).\(f)"
        }
    }
}

extension Array {
    fileprivate func chunks(of size: Int) -> Array<ArraySlice<Element>> {
        stride(from: 0, to: count, by: size).map { self[$0 ..< Swift.min($0 + size, count)] }
    }
}
