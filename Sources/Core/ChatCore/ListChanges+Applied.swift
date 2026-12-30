public extension ListChanges {
    /// `list` after these steps, for the rows or for anything kept beside them. `nil` when the steps
    /// belong to another list, such as one from an earlier visit.
    func applied<Element>(to list: [Element], make: (PlacedRow) -> Element) -> [Element]? {
        var list = startsOver ? [] : list
        guard list.count - removed.count + inserted.count == Int(count), removed.allSatisfy({ $0 < list.count }),
              inserted.allSatisfy({ $0.index < count }), updated.allSatisfy({ $0.index < count }) else { return nil }
        if removed.count + inserted.count > 32 {
            // Many steps in one pass, instead of moving the rest of the list for each.
            let gone = Set(removed)
            var stay = list.enumerated().lazy.filter { !gone.contains(UInt32($0.offset)) }.map(\.element).makeIterator()
            var new = inserted.makeIterator(), next = new.next()
            var result: [Element] = []
            result.reserveCapacity(Int(count))
            for index in 0..<count {
                if let placed = next, placed.index == index {
                    result.append(make(placed))
                    next = new.next()
                } else if let element = stay.next() {
                    result.append(element)
                }
            }
            list = result
        } else {
            for index in removed { list.remove(at: Int(index)) }
            for placed in inserted { list.insert(make(placed), at: Int(placed.index)) }
        }
        for placed in updated { list[Int(placed.index)] = make(placed) }
        return list
    }
}
