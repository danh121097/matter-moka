import ChatCore
import ChatLooks
import DesignSystem
import SwiftUI

/// The files, the pins or the found messages of a channel, in the place of its conversation.
struct ShelfPage: View {
    let store: ChatStore
    let shelf: ChannelShelf
    let opener: FileOpener
    let style: MessageStyle
    let marks: [String]
    let act: (RowLayout.Action, MessageRow) -> Void
    let menu: (MessageRow) -> [[MenuEntry]]
    @State private var talk = ListTalk()
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            if shelf.tab == .found, shelf.hits?.isEmpty == false { counted }
            ZStack {
                if let problem = shelf.problem {
                    empty("wifi.exclamationmark", "That did not work", problem)
                } else if shelf.tab == .files {
                    files
                } else if let list = shelf.list {
                    if list.isEmpty, shelf.tab == .found, !shelf.foundFiles.isEmpty {
                        Color.clear
                    } else if list.isEmpty {
                        if shelf.tab == .pins { empty("pin", "Nothing is pinned", "Pin a message from its menu, and it stays here for everybody.") } else { empty("magnifyingglass", "Nothing found", "No message and no file here has “\(shelf.words)” in it.") }
                    } else {
                        messages(list)
                    }
                } else {
                    WaitingMessages()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var counted: some View {
        let messages = shelf.list?.rows.count ?? 0, files = shelf.foundFiles
        let parts = [(messages, "message"), (files.count, "file")].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)\($0.0 == 1 ? "" : "s")" }
        return VStack(alignment: .leading, spacing: 8) {
            Text("\(parts.joined(separator: " and ")) with “\(shelf.words)”").font(TypeScale.label).foregroundStyle(theme.color(.secondary)).lineLimit(1).padding(.horizontal, 20)
            if !files.isEmpty {
                FileGrid(store: store, files: files, isList: true, open: open)
                    // Messages keep most of the page.
                    .frame(height: messages == 0 ? nil : min(CGFloat(files.count), 3.5) * 62)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12).padding(.bottom, 2)
    }

    private func messages(_ list: ConversationStore) -> some View {
        MessageList(conversation: list, style: style, pictures: store.pictures, talk: talk, cover: ListCover(), marks: marks)
            .overlay { ReactionPreview(talk: talk, pictures: store.pictures) }
            .id(ObjectIdentifier(list))
            .onAppear {
                talk.act = act
                talk.menu = menu
            }
            .popover(isPresented: .init { talk.asked != nil } set: { if !$0 { talk.asked = nil } }, attachmentAnchor: .rect(.rect(talk.asked?.place ?? .zero)), arrowEdge: .trailing) {
                if let row = talk.asked?.row { ActionMenu(menu(row)) { talk.asked = nil }.environment(\.theme, theme) }
            }
    }

    @ViewBuilder private var files: some View {
        if let files = shelf.files {
            if files.isEmpty {
                empty("doc", "No files yet", "What is attached here shows up in this list.")
            } else {
                FilesPage(store: store, files: files, open: open)
            }
        } else {
            WaitingMessages()
        }
    }

    private func open(_ shared: SharedFile) { opener.open(shared.file, in: store) }

    private func empty(_ symbol: String, _ title: String, _ about: String) -> some View { EmptyNote(symbol, title, about) }
}

/// Which files are shown.
enum FileFilter: String, CaseIterable {
    case all, pictures, media, documents, code

    var title: String { self == .media ? "Video & audio" : rawValue.capitalized }

    func takes(_ file: FileRow) -> Bool {
        switch self {
        case .all: true
        case .pictures: file.kind == .image
        case .media: file.kind == .film || file.kind == .sound
        case .documents: file.kind == .pages || file.kind == .other
        case .code: file.kind == .words
        }
    }
}

/// The files of a channel as tiles or as a list, all or one kind.
private struct FilesPage: View {
    let store: ChatStore
    let files: [SharedFile]
    let open: (SharedFile) -> Void
    @AppStorage("filesAsList") private var isList = false
    @State private var filter = FileFilter.all
    @Environment(\.theme) private var theme

    /// A kind that nobody ever sent is no choice.
    private var filters: [FileFilter] { FileFilter.allCases.filter { filter in filter == .all || files.contains { filter.takes($0.file) } } }

    var body: some View {
        let shown = files.filter { filter.takes($0.file) }
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if filters.count > 2 { Segments(filters.map { .init($0, $0.title) }, selection: $filter, height: 25) }
                Text(shown.count == 1 ? "1 file" : "\(shown.count) files").font(TypeScale.label).foregroundStyle(theme.color(.secondary))
                Spacer(minLength: 0)
                Segments([.init(false, "Tiles", symbol: "square.grid.2x2"), .init(true, "List", symbol: "list.bullet")], selection: $isList, height: 25)
            }
            .lineLimit(1)
            .padding(.horizontal, 16).padding(.vertical, 10)
            FileGrid(store: store, files: shown, isList: isList, open: open)
        }
        .onDisappear(perform: store.pictures.leaveFiles)
    }
}

extension SharedFile {
    /// Who sent it, when, and how large it is.
    var about: String { [author, date.formatted(date: .abbreviated, time: .omitted), size].filter { !$0.isEmpty }.joined(separator: " · ") }

    var symbol: String {
        switch file.kind {
        case .image: "photo"
        case .film: "film"
        case .sound: "waveform"
        case .pages: "doc.richtext"
        case .words: "chevron.left.forwardslash.chevron.right"
        case .other: "doc"
        }
    }

    var size: String { ByteCountFormatter.string(fromByteCount: file.size, countStyle: .file) }
    var date: Date { Date(timeIntervalSince1970: Double(timeMs) / 1000) }
}
