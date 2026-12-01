//
//  ValueFetcher.swift
//  ORM
//
//  Created by Dave DeLong on 12/1/26.
//

import SQLiteSyntax

/// Reads rows back out of the database and constructs the values they were saved from.
///
/// Fetching happens in two passes. The first reads every row the requested values need, following join tables
/// to the values they reference, with one query per table (per batch of ids). The second assembles values from
/// those rows, building each referenced value before the value that holds it.
internal struct ValueFetcher {

    private struct Key: Hashable {
        let type: ObjectIdentifier
        let id: SQLiteValue
    }

    private struct JoinRow {
        let key: SQLiteValue?
        let order: Int64?
        let value: SQLiteValue
    }

    private struct Record {
        let columns: Dictionary<String, SQLiteValue>
        /// Join rows by field name.
        var related = Dictionary<String, Array<JoinRow>>()
    }

    let schema: Schema
    let executor: any SQLExecutor

    private var records = Dictionary<Key, Record>()
    private var built = Dictionary<Key, Any>()
    /// Values being assembled, to catch rows that refer to each other in a cycle instead of recursing forever.
    private var building = Set<Key>()

    init(schema: Schema, executor: any SQLExecutor) {
        self.schema = schema
        self.executor = executor
    }

    /// Every stored value of `type`, in rowid order.
    mutating func fetchAll(_ type: TypeDescriptor) throws -> Array<Any> {
        let ids = try load(type, ids: nil)
        return try ids.map { try construct(type, id: $0) }
    }

    // MARK: - Reading rows

    /// Reads the rows of `type` (all of them, or just `ids`), plus everything they reference that isn't read yet.
    /// Returns the ids of the rows read, in save order.
    private mutating func load(_ type: TypeDescriptor, ids: Array<SQLiteValue>?) throws -> Array<SQLiteValue> {
        var loaded = Array<SQLiteValue>()
        var queue = [(type: type, ids: ids)]

        while queue.isEmpty == false {
            let (type, ids) = queue.removeFirst()
            guard let table = schema.directTable(for: type.id) else { throw StoreError.typeNotPartOfSchema(type.rawType) }

            let columns = table.columns.map(\.name)
            var newIDs = Array<SQLiteValue>()
            for row in try rows(columns, from: table, matching: "id", in: ids, orderBy: ["rowid"]) {
                let values = Dictionary(uniqueKeysWithValues: zip(columns.map(\.value), row))
                guard let id = values["id"] else { continue }
                records[Key(type: type.id, id: id)] = Record(columns: values)
                newIDs.append(id)
            }
            if loaded.isEmpty && ids == nil { loaded = newIDs }
            guard newIDs.isEmpty == false else { continue }

            // fetching everything already has every owner, so there's no need to name them
            let owners = ids == nil ? nil : newIDs
            var referenced = Dictionary<ObjectIdentifier, (type: TypeDescriptor, ids: Array<SQLiteValue>)>()

            for related in schema.multiValueTables(for: type.id) {
                guard case .multiValue(_, let fieldName) = related.kind else { continue }
                let columns = related.columns.map(\.name)
                let ordered = columns.contains("order")
                let target: TypeDescriptor? = related.columns.compactMap {
                    if case .foreignKey("value", let target, _) = $0 { return target }
                    return nil
                }.first

                for row in try rows(columns, from: related, matching: "owner", in: owners, orderBy: ordered ? ["owner", "order"] : []) {
                    let values = Dictionary(uniqueKeysWithValues: zip(columns.map(\.value), row))
                    guard let owner = values["owner"], let value = values["value"] else { continue }
                    let order: Int64? = if case .integer(let o)? = values["order"] { o } else { nil }
                    records[Key(type: type.id, id: owner)]?.related[fieldName, default: []]
                        .append(JoinRow(key: values["key"], order: order, value: value))

                    if let target, value != .null, records[Key(type: target.id, id: value)] == nil {
                        referenced[target.id, default: (target, [])].ids.append(value)
                    }
                }
            }

            for (_, next) in referenced {
                // a value referenced from several places, or already queued, only needs reading once
                var seen = Set<SQLiteValue>()
                let unread = next.ids.filter { seen.insert($0).inserted && records[Key(type: next.type.id, id: $0)] == nil }
                if unread.isEmpty == false { queue.append((next.type, unread)) }
            }
        }

        return loaded
    }

    /// Every row of `table`, or only those whose `column` is one of `values`, in batches the parameter limit allows.
    private func rows(_ columns: Array<Name<Column>>, from table: StoredTable, matching column: Name<Column>,
                      in values: Array<SQLiteValue>?, orderBy: Array<Name<Column>>) throws -> Array<Array<SQLiteValue>> {
        guard let values else {
            return try executor.query(try select(columns, from: table, where: nil, orderBy: orderBy))
        }

        var results = Array<Array<SQLiteValue>>()
        let batchSize = max(1, executor.maximumParameterCount)
        for start in stride(from: 0, to: values.count, by: batchSize) {
            let batch = Array(values[start ..< min(start + batchSize, values.count)])
            let condition = Expression.inExpression(.columnName(nil, nil, column), negated: false,
                                                    batch.map { _ in .bindParameter(.next) })
            results += try executor.query(try select(columns, from: table, where: condition, orderBy: orderBy), batch)
        }
        return results
    }

    private func select(_ columns: Array<Name<Column>>, from table: StoredTable, where condition: Expression?,
                        orderBy: Array<Name<Column>>) throws -> String {
        var select = Select.star(from: table.tableName)
        select.resultColumns = List(columns.map { ResultColumn.expression(expression: .columnName(nil, nil, $0)) })
        select.where = condition
        if orderBy.isEmpty == false {
            select.orderBy = OrderBy(terms: List(orderBy.map { OrderingTerm(expression: .columnName(nil, nil, $0)) }))
        }
        return try select.sql()
    }

    // MARK: - Assembling values

    private mutating func construct(_ type: TypeDescriptor, id: SQLiteValue) throws -> Any {
        let key = Key(type: type.id, id: id)
        if let existing = built[key] { return existing }

        guard let record = records[key], let fields = type.fields else {
            throw StoreError.cannotConstruct(type.rawType, reason: "no row with id \(id)")
        }
        guard building.insert(key).inserted else {
            throw StoreError.cannotConstruct(type.rawType, reason: "the row with id \(id) refers back to itself")
        }
        defer { building.remove(key) }

        let relatedTables = Dictionary(uniqueKeysWithValues: schema.multiValueTables(for: type.id).compactMap { table in
            if case .multiValue(_, let field) = table.kind { return (field, table) }
            return nil
        })

        var values = Dictionary<String, Any>()
        for field in fields {
            if let stored = record.columns[field.name] {
                guard let value = stored.decode(as: field.type.rawType) else {
                    throw StoreError.unreadableValue(type.rawType, field: field.name)
                }
                values[field.name] = value
            } else if let table = relatedTables[field.name] {
                values[field.name] = try relatedValue(of: field, owner: type, rows: record.related[field.name] ?? [], in: table)
            } else {
                throw StoreError.cannotConstruct(type.rawType, reason: "no storage for \(field.name)")
            }
        }

        let value: Any
        do {
            value = try SwiftStorage.construct(type.rawType, values: values)
        } catch {
            throw StoreError.cannotConstruct(type.rawType, reason: "\(error)")
        }
        built[key] = value
        return value
    }

    private mutating func relatedValue(of field: TypeDescriptor.Field, owner: TypeDescriptor,
                                       rows: Array<JoinRow>, in table: StoredTable) throws -> Any {
        let unreadable = StoreError.unreadableValue(owner.rawType, field: field.name)
        let target: TypeDescriptor? = table.columns.compactMap {
            if case .foreignKey("value", let target, _) = $0 { return target }
            return nil
        }.first

        func element(_ stored: SQLiteValue, as type: TypeDescriptor) throws -> Any {
            if let target { return try construct(target, id: stored) }
            guard let value = stored.decode(as: type.rawType) else { throw unreadable }
            return value
        }

        switch field.type.kind {
            case .composite:
                // a to-one relationship: one row, whose value is NULL when the relationship is empty
                guard rows.count <= 1, let target else { throw unreadable }
                guard let row = rows.first, row.value != .null else {
                    guard let optional = field.type.rawType as? any OptionalType.Type else { throw unreadable }
                    return optional.nilValue
                }
                return try construct(target, id: row.value)

            case .array(let elementType):
                let elements = try rows.sorted { ($0.order ?? 0) < ($1.order ?? 0) }.map { try element($0.value, as: elementType) }
                guard let array = field.type.rawType as? any ArrayType.Type, let value = array.make(from: elements) else { throw unreadable }
                return value

            case .set(let elementType):
                let elements = try rows.map { try element($0.value, as: elementType) }
                guard let set = field.type.rawType as? any SetType.Type, let value = set.make(from: elements) else { throw unreadable }
                return value

            case .dictionary(let keyType, let valueType):
                let pairs = try rows.map { row -> (Any, Any) in
                    guard let key = row.key?.decode(as: keyType.rawType) else { throw unreadable }
                    return (key, try element(row.value, as: valueType))
                }
                guard let dictionary = field.type.rawType as? any DictionaryType.Type, let value = dictionary.make(from: pairs) else { throw unreadable }
                return value

            case .singleValue, .unknown:
                throw unreadable
        }
    }
}
