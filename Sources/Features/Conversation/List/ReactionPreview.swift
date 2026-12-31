import ChatCore
import DesignSystem
import SwiftUI

/// One target for the whole list. No view or tracking area is added to a row.
@MainActor @Observable
final class ReactionHover {
    struct Hit: Equatable {
        let key: String
        let reaction: EmojiReaction
        let box: CGRect
    }

    private(set) var hit: Hit?
    private(set) var isVisible = false
    @ObservationIgnored private var reveal: Task<Void, Never>?
    @ObservationIgnored private var lastExit: (key: String, time: ContinuousClock.Instant)?

    func point(at pointer: CGPoint, in place: CGRect, layout: RowLayout, row: MessageRow, refreshing: Bool = false) {
        let point = CGPoint(x: pointer.x - place.minX, y: pointer.y - place.minY)
        guard let target = layout.target(at: point), case .react(let name) = target.action,
              let reaction = row.reactions.first(where: { $0.name == name }) else {
            // A narrow gap separates neighbouring reactions. Re-entering during
            // the fade should not start another dwell, even on a slow move.
            if isVisible, let hit, hit.key == row.key, pointer.y >= hit.box.minY, pointer.y <= hit.box.maxY {
                clear()
                lastExit = (row.key, .now)
            } else if hit != nil { clear() }
            return
        }
        let box = target.box.offsetBy(dx: place.minX, dy: place.minY)
        if refreshing, hit?.key != row.key || hit?.box != box || hit?.reaction.name != name { return clear() }
        let next = Hit(key: row.key, reaction: reaction, box: box)
        guard hit != next else { return }
        // Moving between chips in one message keeps the card up.
        let crossedGap = lastExit.map { $0.key == row.key && $0.time.duration(to: .now) < .seconds(Movement.quickDuration) } ?? false
        let keep = crossedGap || (isVisible && hit?.key == row.key)
        clear()
        hit = next
        if keep { return isVisible = true }
        reveal = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, let self, hit == next else { return }
            reveal = nil
            isVisible = true
        }
    }

    func clear() {
        if lastExit != nil { lastExit = nil }
        guard hit != nil else { return }
        reveal?.cancel()
        reveal = nil
        hit = nil
        isVisible = false
    }
}

/// The ring answers immediately. Pause before showing names so passing over
/// several reactions on the way to a message never flashes a card.
struct ReactionPreview: View {
    let talk: ListTalk
    let pictures: Pictures
    @Environment(\.theme) private var theme

    var body: some View {
        let hit = talk.isHeld || talk.asked != nil || talk.reacting != nil || talk.choosing != nil ? nil : talk.reactions.hit
        let shown = talk.reactions.isVisible ? hit : nil
        ZStack(alignment: .topLeading) {
            if let hit {
                Capsule().fill(theme.color(.wash))
                    .overlay { Capsule().strokeBorder(theme.color(.mark), lineWidth: 1) }
                    .frame(width: hit.box.width, height: hit.box.height)
                    .offset(x: hit.box.minX, y: hit.box.minY)
                    .transition(.opacity)
            }
            if let shown {
                BesideReaction(box: shown.box) {
                    ReactionCard(reaction: shown.reaction, pictures: pictures)
                }
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .moves(Movement.quick, value: hit?.box)
        .moves(Movement.quick, value: shown)
    }
}

private struct ReactionCard: View {
    let reaction: EmojiReaction
    let pictures: Pictures
    @Environment(\.theme) private var theme

    var body: some View {
        ViewThatFits(in: .vertical) {
            fullCard(reaction.participants)
            if reaction.people.count > 3 { fullCard(reaction.participants(upTo: 3)) }
            HStack(spacing: 6) {
                artwork(size: 22)
                if let first = reaction.people.first(where: { !$0.isEmpty }) {
                    Text(verbatim: first).lineLimit(1).truncationMode(.middle)
                    if reaction.count > 1 { Text("+\(reaction.count - 1)").monospacedDigit().fixedSize() }
                } else {
                    Text(verbatim: reaction.total).lineLimit(1)
                }
                name
            }
            .font(TypeScale.bodyStrong).foregroundStyle(theme.color(.text))
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(theme.color(.solid).opacity(0.7), in: .rounded(Corner.popover))
        .floats(corner: Corner.popover)
        .contentTransition(.opacity)
        .moves(Movement.quick, value: reaction)
    }

    private func fullCard(_ people: String) -> some View {
        VStack(spacing: 6) {
            artwork(size: Size.largeButton)
            caption(people)
            name
        }
    }

    private func artwork(size: CGFloat) -> some View {
        Group {
            if let id = reaction.emoji, let image = pictures.emoji(id) {
                Image(decorative: image, scale: 2).resizable().scaledToFit()
            } else if !reaction.glyph.isEmpty {
                Text(reaction.glyph).font(.system(size: size * 0.86))
            } else {
                Image(systemName: "face.smiling").font(.system(size: size * 0.66)).foregroundStyle(theme.color(.secondary))
            }
        }
        .frame(width: size, height: size)
    }

    private func caption(_ people: String) -> some View {
        Text("\(Text(verbatim: people).font(TypeScale.bodyStrong).foregroundStyle(theme.color(.text))) reacted with")
            .font(TypeScale.body).foregroundStyle(theme.color(.secondary))
            .fixedSize(horizontal: false, vertical: true)
    }

    private var name: some View {
        Text(verbatim: ":\(reaction.name):")
            .font(TypeScale.bodyStrong).foregroundStyle(theme.color(.mark))
            .lineLimit(1).truncationMode(.middle)
    }
}

extension EmojiReaction {
    var total: String { count == 1 ? "1 person" : "\(count) people" }
    var participants: String { participants(upTo: people.count) }

    func participants(upTo limit: Int) -> String {
        var names = Array(people.lazy.filter { !$0.isEmpty }.prefix(limit))
        guard !names.isEmpty else { return total }
        let remaining = Int(count) - names.count
        if remaining > 0 { names.append("\(remaining) more") }
        return names.formatted(.list(type: .and))
    }
}

/// Measure the card and place it in one pass, even as names wrap in a narrow thread.
private struct BesideReaction: Layout {
    let box: CGRect

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let gap = Size.paneGap * 0.6
        let room = bounds.insetBy(dx: Size.paneGap, dy: Size.paneGap)
        let above = box.minY - 2 * gap, below = bounds.height - box.maxY - 2 * gap
        let limit = ProposedViewSize(width: max(0, min(room.width, 340)), height: max(0, min(180, max(above, below))))
        for card in subviews {
            let size = card.sizeThatFits(limit)
            let x = min(max(room.minX, bounds.minX + box.midX - size.width / 2), room.maxX - size.width)
            let y = above >= size.height || above > below ? box.minY - gap - size.height : box.maxY + gap
            card.place(at: CGPoint(x: x, y: bounds.minY + y), proposal: ProposedViewSize(size))
        }
    }
}
