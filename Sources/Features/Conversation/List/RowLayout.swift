import AppKit
import ChatCore
import DesignSystem

/// How messages stand: across the pane as in a channel, or in bubbles as in a chat of two.
public enum MessageStyle: Equatable, Sendable {
    case rows
    /// `showsFaces` in a chat of several, where one has to see who writes.
    case bubbles(showsFaces: Bool)
}

/// Where everything of a row is, for one width. Made off the main thread and never changed.
final class RowLayout: Sendable {
    enum Piece: Sendable {
        case text(TextBox, CGPoint)
        case box(CGRect, corner: CGFloat, Theme.Role, border: Theme.Role? = nil)
        /// The ground of a message. `tail` points at who wrote it, below the last one in a row.
        case bubble(CGRect, isMine: Bool, tail: Bool)
        case face(id: String, name: String, CGRect)
        case image(id: String, CGRect, Fit = .fill)
        /// How much of a message with files is on the server.
        case progress(CGRect)
        /// The same on the card of a file: a ring in the place of its sign, and the number after its size.
        case sending(CGRect, number: CGPoint)
        /// Something that is not there yet or cannot be: the ground it will stand on.
        case symbol(String, CGRect, Theme.Role)

        var bounds: CGRect {
            switch self {
            case .text(let text, let place): CGRect(origin: place, size: text.size)
            case .bubble(let box, _, _): box.insetBy(dx: -RowLayout.tail, dy: 0)
            case .box(let box, _, _, _), .face(_, _, let box), .image(_, let box, _), .progress(let box), .symbol(_, let box, _): box
            case .sending(let box, let number): box.union(CGRect(origin: number, size: CGSize(width: 40, height: 15)))
            }
        }
    }

    /// How far the tail of a bubble reaches out of it.
    static let tail: CGFloat = 7

    /// How a picture takes its place: cut where it is too long, whole, or from its top.
    enum Fit: Sendable { case fill, whole, top }

    /// What a click does.
    enum Action: Equatable, Sendable {
        case link(String), person(String), react(String), chooseReaction, thread, file(FileRow), play(FileRow), expand, retry, discard, press(BotAction), choose(BotAction)
    }

    struct Target: Sendable {
        let box: CGRect
        let action: Action
        var hint: String?
    }

    let width: CGFloat
    let height: CGFloat
    let pieces: [Piece]
    let targets: [Target]
    /// Whose arrival changes how the row looks.
    let pictures: Set<String>
    /// Around everything that is drawn. Often much less than the row.
    let drawnBounds: CGRect

    init(width: CGFloat, height: CGFloat, pieces: [Piece], targets: [Target]) {
        (self.width, self.height, self.pieces, self.targets) = (width, height, pieces, targets)
        // A ground behind words reaches a little further than they do.
        drawnBounds = pieces.reduce(CGRect.null) { $0.union($1.bounds) }.insetBy(dx: -4, dy: -4)
        var pictures = Set<String>()
        for piece in pieces {
            switch piece {
            case .face(let id, _, _), .image(let id, _, _): pictures.insert(id)
            case .text(let text, _): pictures.formUnion(text.emoji)
            default: break
            }
        }
        self.pictures = pictures
    }

    /// Where a film or a sound plays.
    func place(of file: FileRow) -> CGRect? { targets.first { $0.action == .play(file) }?.box }

    func target(at point: CGPoint) -> Target? { targets.last { $0.box.contains(point) } }
}
