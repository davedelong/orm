//
//  ValueFetcher.swift
//  ORM
//
//  Created by Dave DeLong on 12/1/26.
//

import SQLiteSyntax

/// Reads rows back out of the database and constructs the values they were saved from.
internal struct ValueFetcher {

    let schema: Schema
    let executor: any SQLExecutor

    init(schema: Schema, executor: any SQLExecutor) {
        self.schema = schema
        self.executor = executor
    }

    /// Every stored value of `type`, in the order they were first saved.
    func fetchAll(_ type: TypeDescriptor) throws -> Array<Any> {
        guard let table = schema.directTable(for: type.id) else { throw StoreError.typeNotPartOfSchema(type.rawType) }

        let columns = table.columns.map(\.name)
        let rows = try executor.query(try select(columns, from: table, orderBy: ["rowid"]))

        return try rows.map { row in
            try construct(type, from: Dictionary(uniqueKeysWithValues: zip(columns.map(\.value), row)))
        }
    }

    private func construct(_ type: TypeDescriptor, from columns: Dictionary<String, SQLiteValue>) throws -> Any {
        guard let fields = type.fields else { throw StoreError.typeNotPartOfSchema(type.rawType) }

        var values = Dictionary<String, Any>()
        for field in fields {
            guard let stored = columns[field.name] else {
                throw StoreError.cannotConstruct(type.rawType, reason: "fetching relationships isn't supported yet (\(field.name))")
            }
            guard let value = stored.decode(as: field.type.rawType) else {
                throw StoreError.unreadableValue(type.rawType, field: field.name)
            }
            values[field.name] = value
        }

        do {
            return try SwiftStorage.construct(type.rawType, values: values)
        } catch {
            throw StoreError.cannotConstruct(type.rawType, reason: "\(error)")
        }
    }

    private func select(_ columns: Array<Name<Column>>, from table: StoredTable, where condition: Expression? = nil,
                        orderBy: Array<Name<Column>>) throws -> String {
        var select = Select.star(from: table.tableName)
        select.resultColumns = List(columns.map { ResultColumn.expression(expression: .columnName(nil, nil, $0)) })
        select.where = condition
        if orderBy.isEmpty == false {
            select.orderBy = OrderBy(terms: List(orderBy.map { OrderingTerm(expression: .columnName(nil, nil, $0)) }))
        }
        return try select.sql()
    }
}
