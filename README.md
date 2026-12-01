# SwiftStorage

SwiftStorage is a package to vastly simplify persisting plain Swift structs in an automatically-created SQLite database.

This experimental package requires macOS 15 and Swift 6.3.

## Quick Start

```swift
import SwiftStorage

struct Person: Identifiable {
    let id: String
    var name: String
}

struct Book: Identifiable {
    let id: Int
    var title: String
    var author: Person
    var editor: Person?
    var tags: Set<String>
    var ratings: Dictionary<String, Int>
}

let store = try Store(storing: Book.self, location: .file(url))   // or .memory
try await store.save(book1, book2)
let books = try await store.fetchAll(Book.self)
let people = try await store.fetchAll(Person.self)
try await store.delete(book1)
```

Types referenced by a schema type (`Person` above) are part of the schema too.

## Usage

`SwiftStorage` uses the Swift runtime to analyze the types its given and automatically constructs tables in a SQLite database to store values.

By default, `SwiftStorage` can store any of the following values:

- **Structs** composed entirely of primitive values, arrays, sets, and dictionaries.
- **Primitives** of type `Bool`, integers, `Float`, `Double`, `Decimal`, `Date`, `String`, `Character`, `UUID`, `URL`, `Data`
- **RawRepresentable** types that are ultimately backed by a primitive value
- **Collections** of type `Array`, `Set` and `Dictionaries` (with primitive keys). Collections can't be optional, nested, or hold optionals.
- **Optionals** of primitive values or other structs

## Identity

A type that is `Identifiable` with a *stored* `id` property is uniquely referenced by that id in the database:

- Saving a value whose id is already stored updates and replaces the existing saved value
- Identified values are *uniqued*

## Behavior

- Each `save` and `delete` is one transaction; if any part fails, nothing changes.
- `fetchAll` returns every stored value of a type, including ones saved only as part of another value.
- Deleting a value another value requires (a non-optional reference) throws.
- Existing databases are migrated on open when the change is safe: new tables, new optional columns, dropped columns. Anything else throws `StoreError.incompatibleTable`.

## Caveats

- Simple migrations: optional fields can be added, and non-`id` fields may be removed. Just about everything else is an error
