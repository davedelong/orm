//
//  File.swift
//  
//
//  Created by Dave DeLong on 1/7/25.
//

import Foundation
//import ORM
import SwiftStorage

struct T1: Identifiable {
    var id: UUID
    var name: String
    var t2: T2?
}

struct T2 {
    var age: Int
}

struct Meetup: Identifiable {
    var id: UUID
    var name: String
    
    var startDate: Date
    var attendees: Array<Person>
}

struct Person: Identifiable {
    var id: UUID
    var species: Species
    var firstName: String
    var lastName: String
    var emails: Array<String>
    
    var settings: Dictionary<String, String>
}

enum Species: String {
    case human
    case other
}

let schema = try Schema(Meetup.self)
//print(schema)

//let url = URL(filePath: "/Users/dave/Desktop/schema.sql")
//let engine = try await CoreDataEngine(schema: schema, at: url)
