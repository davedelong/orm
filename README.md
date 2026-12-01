# SwiftStorage

Persist plain Swift structs in SQLite. No protocols to adopt, no macros, no property wrappers: the schema is read from the types themselves.

Experimental. Requires macOS 15 and Swift 6.3.

## Usage

```swift
import SwiftStorage

struct Author: Identifiable, Hashable {
    let id: String
    var name: String
}

struct Book: Identifiable {
    let id: Int
    var title: String
    var author: Author
    var editor: Author?
    var tags: Set<String>
    var ratings: Dictionary<String, Int>
}

let store = try Store(schema: Schema(Book.self), location: .file(url))   // or .memory

try await store.save(book1, book2)
let books = try await store.fetchAll(Book.self)
try await store.delete(book1)
```

Types referenced by a schema type (`Author` above) are part of the schema too.

## What can be stored

- **Primitives:** `Bool`, integers, `Float`, `Double`, `Decimal`, `Date`, `String`, `Character`, `UUID`, `URL`, `Data`, and `RawRepresentable` types backed by one of them.
- **Structs** made of the above, other structs, and collections of them. Classes and actors aren't supported.
- **Collections:** `Array`, `Set` and `Dictionary` (primitive keys). Collections can't be optional, nested, or hold optionals.
- **Optionals** of anything but a collection, one level deep.

## Identity

A type that is `Identifiable` with a stored `id` property is stored under that id:

- Saving one whose id is already stored updates it, replacing its collections.
- A value that appears several times in one save is written once.
- Only `Identifiable` values can be deleted.

Everything else has value semantics: each occurrence gets its own row, owned by whatever holds it, and goes away when its owner stops referring to it.

## Behavior

- Each `save` and `delete` is one transaction; if any part fails, nothing changes.
- `fetchAll` returns every stored value of a type, including ones saved only as part of another value.
- Deleting a value another value requires (a non-optional reference) throws.
- Existing databases are migrated on open when the change is safe: new tables, new optional columns, dropped columns. Anything else throws `StoreError.incompatibleTable`.
