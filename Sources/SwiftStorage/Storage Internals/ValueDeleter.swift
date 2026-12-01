//
//  ValueDeleter.swift
//  ORM
//
//  Created by Dave DeLong on 12/1/26.
//

import SQLiteSyntax

/// Deletes stored values by id.
///
/// The schema does most of the work: deleting a row cascades to the join rows it owns, whose cleanup triggers
/// delete the non-Identifiable values they held, and join rows elsewhere that point at it are removed or nulled.
internal struct ValueDeleter {

    let schema: Schema

    /// Ids to delete, by table, in the order the tables were first reached.
    private var ids = Array<(table: StoredTable, ids: Array<SQLiteValue>)>()

    init(schema: Schema) {
        self.schema = schema
    }

    mutating func add(_ value: Any, as type: TypeDescriptor) throws {
        guard let table = schema.directTable(for: type.id) else { throw StoreError.typeNotPartOfSchema(type.rawType) }
        // an Identifiable whose `id` isn't a stored field is saved under a generated id, which its `id` can't find
        guard let idField = type.idField else {
            throw StoreError.cannotDelete(type.rawType, reason: "its id isn't stored, so its row can't be found")
        }
        guard let id = value[keyPath: idField.keyPath].flatMap({ SQLiteValue(primitive: $0) }) else {
            throw StoreError.typeNotPartOfSchema(type.rawType)
        }

        if let index = ids.firstIndex(where: { $0.table.kind == table.kind }) {
            ids[index].ids.append(id)
        } else {
            ids.append((table, [id]))
        }
    }

    func delete(using executor: any SQLExecutor) throws {
        let limit = max(1, executor.maximumParameterCount)
        for (table, ids) in ids {
            for start in stride(from: 0, to: ids.count, by: limit) {
                let batch = Array(ids[start ..< min(start + limit, ids.count)])
                let delete = DeleteStatement(qualifiedTableName: QualifiedTableName(tableName: table.tableName),
                                             where: .inExpression(.columnName(nil, nil, "id"), negated: false,
                                                                  batch.map { _ in .bindParameter(.next) }))
                try executor.query(try delete.sql(), batch)
            }
        }
        try checkRequiredRelationships(using: executor)
    }

    /// A required to-one relationship's join row cascades away with the value it points at, leaving its owner
    /// without a value it can't be constructed without. Checked after deleting, so deleting the owner in the same
    /// call is fine; throwing rolls the whole delete back.
    private func checkRequiredRelationships(using executor: any SQLExecutor) throws {
        let deletedTypes = Set(ids.compactMap { $0.table.directTypeDescriptor?.id })

        for table in schema.storedTables {
            guard case .multiValue(let ownerType, let fieldName) = table.kind,
                  let field = ownerType.fields?.first(where: { $0.name == fieldName }),
                  field.type.isComposite, field.type.isOptional == false,
                  deletedTypes.contains(field.type.resolvedTypeDescriptor.id),
                  let ownerTable = schema.directTable(for: ownerType.id) else { continue }

            let orphaned = try executor.query("""
                SELECT 1 FROM "\(ownerTable.tableName.value)"
                WHERE id NOT IN (SELECT owner FROM "\(table.tableName.value)")
                LIMIT 1
                """)
            if orphaned.isEmpty == false {
                throw StoreError.cannotDelete(field.type.resolvedTypeDescriptor.rawType,
                                              reason: "a stored \(ownerType.rawType) requires it as its \(fieldName)")
            }
        }
    }
}
