//! What changed between two lists of rows, so that a new message draws one row and not all.

use std::collections::HashMap;

use crate::rows::MessageRow;

/// A row and where it stands in the new list.
#[derive(Clone, Debug, PartialEq, uniffi::Record)]
pub struct PlacedRow {
    pub index: u32,
    pub row: MessageRow,
}

/// The steps from one list to the next, in this order: remove, insert, update.
#[derive(Clone, Debug, Default, PartialEq, uniffi::Record)]
pub struct ListChanges {
    /// Places in the old list, highest first.
    pub removed: Vec<u32>,
    /// Places in the new list, lowest first.
    pub inserted: Vec<PlacedRow>,
    /// Places in the new list of rows that were there and look different now.
    pub updated: Vec<PlacedRow>,
    /// How many rows there are afterwards.
    pub count: u32,
    /// The old list was empty: whatever the receiver still has belongs to an earlier visit.
    pub starts_over: bool,
}

impl ListChanges {
    pub fn is_empty(&self) -> bool {
        self.removed.is_empty() && self.inserted.is_empty() && self.updated.is_empty()
    }
}

/// Rows are the same one by their `key`. One that changed places counts as removed and inserted,
/// which hardly ever happens: messages stand in the order they were written.
pub fn diff(old: &[MessageRow], new: &[MessageRow]) -> ListChanges {
    let places: HashMap<&str, usize> = old
        .iter()
        .enumerate()
        .map(|(at, row)| (row.key.as_str(), at))
        .collect();
    // The rows that stay are the longest run in both lists that keeps its order.
    let mut met: Vec<(usize, usize)> = Vec::new(); // place in new, place in old
    for (at, row) in new.iter().enumerate() {
        if let Some(&was) = places.get(row.key.as_str()) {
            met.push((at, was));
        }
    }
    let stay = rising(met);
    let mut changes = ListChanges {
        count: new.len() as u32,
        starts_over: old.is_empty(),
        ..Default::default()
    };
    // Both positions rise. Walk the pairs backwards for removals and forwards for edits.
    let mut kept_old = stay.iter().rev().map(|&(_, was)| was).peekable();
    changes.removed = (0..old.len())
        .rev()
        .filter(|at| kept_old.next_if_eq(at).is_none())
        .map(|at| at as u32)
        .collect();
    let mut kept_new = stay.into_iter().peekable();
    for (at, row) in new.iter().enumerate() {
        let placed = || PlacedRow {
            index: at as u32,
            row: row.clone(),
        };
        match kept_new.next_if(|&(now, _)| now == at) {
            None => changes.inserted.push(placed()),
            Some((_, was)) if old[was] != *row => changes.updated.push(placed()),
            Some(_) => {}
        }
    }
    changes
}

/// The longest part of `pairs` whose second numbers rise.
fn rising(pairs: Vec<(usize, usize)>) -> Vec<(usize, usize)> {
    if pairs.is_sorted_by(|a, b| a.1 < b.1) {
        return pairs;
    }
    let mut ends: Vec<usize> = Vec::new();
    let mut before = vec![None; pairs.len()];
    for (at, pair) in pairs.iter().enumerate() {
        let place = ends.partition_point(|&end| pairs[end].1 < pair.1);
        before[at] = place.checked_sub(1).map(|p| ends[p]);
        if place == ends.len() {
            ends.push(at);
        } else {
            ends[place] = at;
        }
    }
    let mut run = Vec::new();
    let mut next = ends.last().copied();
    while let Some(at) = next {
        run.push(pairs[at]);
        next = before[at];
    }
    run.reverse();
    run
}

#[cfg(test)]
mod tests {
    use proptest::prelude::*;

    use super::*;

    fn row(key: u8, look: u8) -> MessageRow {
        MessageRow {
            key: key.to_string(),
            author: look.to_string(),
            ..Default::default()
        }
    }

    fn rows(keys: &[u8]) -> Vec<MessageRow> {
        keys.iter().map(|&key| row(key, 0)).collect()
    }

    fn apply(mut list: Vec<MessageRow>, changes: &ListChanges) -> Vec<MessageRow> {
        for &at in &changes.removed {
            list.remove(at as usize);
        }
        for placed in &changes.inserted {
            list.insert(placed.index as usize, placed.row.clone());
        }
        for placed in &changes.updated {
            list[placed.index as usize] = placed.row.clone();
        }
        list
    }

    #[test]
    fn a_new_message_is_one_insert() {
        let changes = diff(&rows(&[1, 2]), &rows(&[1, 2, 3]));
        assert_eq!(
            (
                changes.removed.len(),
                changes.inserted.len(),
                changes.updated.len()
            ),
            (0, 1, 0)
        );
        assert_eq!(changes.inserted[0].index, 2);
    }

    #[test]
    fn an_edit_is_one_update() {
        let changes = diff(&rows(&[1, 2, 3]), &[row(1, 0), row(2, 9), row(3, 0)]);
        assert_eq!(
            (
                changes.removed.len(),
                changes.inserted.len(),
                changes.updated.len()
            ),
            (0, 0, 1)
        );
        assert_eq!(changes.updated[0].index, 1);
    }

    #[test]
    fn older_messages_leave_the_others_alone() {
        let old: Vec<u8> = (50..100).collect();
        let new: Vec<u8> = (0..100).collect();
        let changes = diff(&rows(&old), &rows(&new));
        assert_eq!(
            (
                changes.removed.len(),
                changes.inserted.len(),
                changes.updated.len()
            ),
            (0, 50, 0)
        );
    }

    proptest! {
        #![proptest_config(ProptestConfig::with_cases(500))]
        #[test]
        fn the_steps_lead_to_the_new_list(
            old in proptest::collection::btree_map(0u8..40, 0u8..3, 0..30),
            new in proptest::collection::hash_map(0u8..40, 0u8..3, 0..30),
        ) {
            let old: Vec<_> = old.into_iter().map(|(key, look)| row(key, look)).collect();
            let new: Vec<_> = new.into_iter().map(|(key, look)| row(key, look)).collect();
            let changes = diff(&old, &new);
            prop_assert_eq!(changes.count as usize, new.len());
            prop_assert_eq!(apply(old, &changes), new);
        }
    }
}
