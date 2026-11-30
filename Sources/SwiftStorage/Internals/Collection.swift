//
//  Collection.swift
//  ORM
//
//  Created by Dave DeLong on 11/27/26.
//

extension Collection where Element: Collection, Element.SubSequence: Equatable {
    func longestCommonPrefix() -> Element.SubSequence? {
        guard let first else { return nil }
        if count == 1 { return first[...] }
        
        var longestPrefix = first[...]
        
        for other in self.dropFirst() where longestPrefix.count > 0 {
            let start = other.startIndex
            let end = other.index(start, offsetBy: longestPrefix.count, limitedBy: other.endIndex) ?? other.endIndex
            var otherSlice = other[start ..< end]
            
            if longestPrefix.count > otherSlice.count { longestPrefix = otherSlice }
            
            while longestPrefix != otherSlice, longestPrefix.count > 0, otherSlice.count > 0 {
                longestPrefix = longestPrefix.dropLast()
                otherSlice = otherSlice.dropLast()
            }
        }
        
        if longestPrefix.count == 0 { return nil }
        return longestPrefix
    }
}

extension Collection {
    
    func keyedBy<Key: Hashable>(_ keyer: (Element) -> Key?) -> Dictionary<Key, Element> {
        var d = Dictionary<Key, Element>(minimumCapacity: count)
        for item in self {
            guard let key = keyer(item) else { continue }
            d[key] = item
        }
        return d
    }
    
}
