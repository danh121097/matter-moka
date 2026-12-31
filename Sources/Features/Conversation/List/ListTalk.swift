import AppKit
import ChatCore
import DesignSystem
import Observation
import SwiftUI

/// What the list of messages and the pane around it tell each other.
@MainActor @Observable
final class ListTalk {
    let reactions = ReactionHover()
    var isAtEnd = true
    /// Messages have gone under the header.
    var isUnderHeader = false
    private(set) var hovered: MessageRow?
    /// How far down the bar over that message stands.
    private(set) var barTop: CGFloat = 0
    /// What it stands beside.
    private(set) var barBeside = CGRect.zero
    /// While its menu is open, the bar over a message stays although the pointer has left.
    var isHeld = false

    @ObservationIgnored weak var list: MessageListController?
    @ObservationIgnored var act: (RowLayout.Action, MessageRow) -> Void = { _, _ in }
    @ObservationIgnored var menu: (MessageRow) -> [[MenuEntry]] = { _ in [] }
    /// The message whose menu is open, and where it was asked for.
    var asked: (row: MessageRow, place: CGRect)?
    /// The message somebody chooses a reaction for.
    var reacting: (row: MessageRow, place: CGRect)?

    /// A bot's menu that is open.
    var choosing: (row: MessageRow, action: BotAction, place: CGRect)?

    /// The callbacks capture the pane which owns this object, including its whole conversation.
    func stopListening() {
        act = { _, _ in }
        menu = { _ in [] }
    }

    func hover(_ row: MessageRow?, at place: CGRect, pointer: CGFloat) {
        guard !isHeld, row != nil || hovered != nil else { return }
        let isSame = row?.key == hovered?.key
        let top = Self.barTop(from: isSame ? barTop : nil, over: place, pointer: pointer)
        if row != hovered { hovered = row }
        if row != nil, place.minX != barBeside.minX || place.maxX != barBeside.maxX { barBeside = place }
        guard row != nil, top != barTop else { return }
        if isSame, abs(top - barTop) > 60 { withAnimation(Movement.quick) { barTop = top } } else { barTop = top }
    }

    /// Close behind the words, not at the far side of a wide pane. One's own bubble is at that side, so
    /// there it stands before it. Without room beside the message it stands over its end.
    static func barLeft(beside place: CGRect, bar: CGFloat, pane: CGFloat) -> CGFloat {
        let last = pane - bar - 22
        if place.minX > pane / 4 { return place.minX - bar - 10 >= 8 ? place.minX - bar - 10 : last }
        // Short messages below each other keep it in one place.
        return min(max(place.maxX + 14, 300), last)
    }

    /// At the top of the message. Over a long one it comes along with the pointer, and stays where it
    /// is while the pointer is near, so that it can be reached.
    static func barTop(from old: CGFloat?, over place: CGRect, pointer: CGFloat) -> CGFloat {
        let first = max(4, place.minY - 14), last = max(first, place.maxY - 40), near: CGFloat = 120
        let now = min(max(old ?? first, first), last)
        return pointer - now <= near && now - pointer <= near / 3 ? now : min(max(pointer - 56, first), last)
    }

    /// Where the pointer is, for what a click opens.
    var pointer: CGRect? {
        list.flatMap { list in list.scroll.window.map { CGRect(origin: list.scroll.convert($0.mouseLocationOutsideOfEventStream, from: nil), size: CGSize(width: 1, height: 1)) } }
    }

    func jumpToEnd() { list?.scrollToEnd(isAnimated: true) }
}
