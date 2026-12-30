import ChatCore
import ChatLooks
import DesignSystem
import SwiftUI

/// Where one writes: the marks above the text, what can be added below it.
struct Composer: View {
    @Bindable private var conversation: ConversationStore
    private let store: ChatStore
    private let placeholder: String
    @State private var desk: WritingDesk
    @State private var height: CGFloat = ComposerField.line + 14
    @State private var isFocused = false
    @State private var isChoosingEmoji = false
    @State private var priority = ""
    @AppStorage("showsMarks") private var showsMarks = true
    @Environment(\.theme) private var theme

    init(store: ChatStore, conversation: ConversationStore, placeholder: String) {
        (self.store, self.conversation, self.placeholder) = (store, conversation, placeholder)
        _desk = State(initialValue: WritingDesk(store: store, conversation: conversation))
    }

    private var canSend: Bool { !conversation.files.isEmpty || !conversation.draft.allSatisfy(\.isWhitespace) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if conversation.editing != nil { editingBar.transition(.offset(y: 8).combined(with: .opacity)) }
            if showsMarks { MarkBar(apply: desk.apply).padding(.horizontal, 7).padding(.top, 6) }
            ComposerField(text: $conversation.draft, height: $height, isFocused: $isFocused, label: placeholder, desk: desk, send: send)
                .frame(height: height)
                .overlay(alignment: .topLeading) {
                    if conversation.draft.isEmpty {
                        Text(placeholder).font(.system(size: 14)).foregroundStyle(theme.color(.tertiary)).lineLimit(1)
                            .padding(.leading, 5).padding(.top, 8).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, 11)
                .padding(.top, showsMarks ? 2 : 6)
            if !conversation.files.isEmpty { AttachedFiles(files: $conversation.files) }
            tools
        }
        .glassBar(corner: Corner.composer, line: .mark, lineShare: isFocused && !conversation.draft.isEmpty ? 0.5 : 0)
        .overlay(alignment: .topLeading) {
            ZStack {
                if !desk.suggestions.isEmpty {
                    SuggestionList(desk: desk, pictures: store.pictures).transition(.offset(y: 8).combined(with: .opacity))
                }
            }
            .alignmentGuide(.top) { $0[.bottom] + 8 }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
        .moves(Movement.morph, value: showsMarks)
        .moves(Movement.morph, value: conversation.editing?.id)
        .moves(Movement.morph, value: conversation.files)
        .moves(Movement.quick, value: desk.suggestions.isEmpty)
        .onChange(of: conversation.commands.rows) { desk.look() }
        .onChange(of: conversation.editing?.id) { if conversation.editing != nil { desk.focus() } }
        .task { await EmojiCatalog.shared.load() }
    }

    private var editingBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "pencil").font(.system(size: 12, weight: .semibold))
            Text("Editing your message").font(TypeScale.bodyStrong)
            Spacer()
            Button("Cancel", action: conversation.endEditing).buttonStyle(.bare).font(TypeScale.bodyStrong).help("Escape")
        }
        .foregroundStyle(theme.color(.mark))
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 2)
    }

    private var tools: some View {
        HStack(spacing: 2) {
            SignButton("plus", label: "Attach files", action: desk.chooseFiles).background(theme.color(.raised), in: Circle()).disabled(conversation.editing != nil)
            SignButton("textformat", label: showsMarks ? "Hide formatting" : "Show formatting") { showsMarks.toggle() }
            SignButton("face.smiling", label: "Emoji") { isChoosingEmoji = true }
                .popover(isPresented: $isChoosingEmoji, arrowEdge: .top) {
                    EmojiPicker(store: store) { tone, choice in
                        desk.insert(choice.id == nil ? tone.glyph : ":\(choice.name): ")
                        isChoosingEmoji = false
                    }
                }
            SignButton("at", label: "Mention someone") { desk.begin("@") }
            divider
            SignButton("chevron.right.square", label: "Commands") { desk.begin("/") }.disabled(!conversation.draft.isEmpty)
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                if !priority.isEmpty { priorityTag }
                sendButton
            }
            .slidesWithFarSide()
        }
        .padding(6)
    }

    private var sendButton: some View {
        HStack(spacing: 0) {
            Button(action: send) { Image(systemName: "paperplane.fill").font(.system(size: 14)).frame(width: 38, height: Size.signButton).contentShape(.rect) }
                .help("Send")
                .accessibilityLabel("Send")
                .disabled(!canSend)
            theme.color(canSend ? .onFill : .faint).opacity(0.35).frame(width: 1, height: 16)
            MenuButton(edge: .top) { [[("", "Standard", "text.bubble"), ("important", "Important", "exclamationmark.circle"), ("urgent", "Urgent", "bell.badge")].map { id, title, symbol in
                MenuEntry(title, symbol, isChosen: priority == id) { priority = id }
            }] } label: { Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).frame(width: 26, height: 32).contentShape(.rect) }
                .accessibilityLabel("Priority")
        }
        .buttonStyle(.bare)
        .foregroundStyle(theme.color(canSend ? .onFill : .tertiary))
        .background { if canSend { Capsule().fill(theme.fill) } else { Capsule().fill(theme.color(.raised)) } }
        .animation(Movement.quick, value: canSend)
    }

    private var priorityTag: some View {
        Button { priority = "" } label: {
            Label(priority.capitalized, systemImage: "xmark").font(TypeScale.label)
                .padding(.horizontal, 10).frame(height: 24)
                .foregroundStyle(theme.color(priority == "urgent" ? .red : .mark))
                .background(theme.color(priority == "urgent" ? .redGround : .wash), in: Capsule())
        }
        .buttonStyle(.bare)
        .help("Take the priority off")
        .padding(.trailing, 6)
    }

    private var divider: some View { theme.color(.line).frame(width: 1, height: 18).padding(.horizontal, 5) }

    private func send() {
        desk.finishWord()
        conversation.send(priority: priority)
        desk.clearView()
        priority = ""
    }
}

/// The marks of Markdown. Their keys belong to the box that has the focus: see `WritingView`.
/// Mattermost has none for underlined words, so there is no button for it.
private struct MarkBar: View {
    let apply: (Markup.Mark) -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        // A narrow pane, such as a thread, keeps the marks people use most.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 1) { common; more }
            HStack(spacing: 1) { common }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var common: some View {
        sign("bold", "Bold", .bold)
        sign("italic", "Italic", .italic)
        sign("strikethrough", "Strikethrough", .strike)
        sign("link", "Link", .link)
        sign("list.number", "Numbered list", .numbers)
        sign("list.bullet", "List", .bullets)
        divider
        sign("text.quote", "Quote", .quote)
        sign("chevron.left.forwardslash.chevron.right", "Code", .code)
    }

    @ViewBuilder private var more: some View {
        sign("curlybraces.square", "Block of code", .codeBlock)
        sign("minus", "Line", .rule)
        divider
        MenuButton(edge: .top) { [[MenuEntry("Text", "textformat") { apply(.plain) }] + (1...3).map { level in MenuEntry("Heading \(level)", "\(level).square") { apply(.heading(level)) } }] } label: {
            HStack(spacing: 3) {
                Image(systemName: "paragraphsign").font(.system(size: 13, weight: .medium))
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(theme.color(.secondary))
            .frame(width: 40, height: 28)
            .contentShape(.rect)
        }
        .accessibilityLabel("Heading")
    }

    private func sign(_ symbol: String, _ label: String, _ mark: Markup.Mark) -> some View { SignButton(symbol, label: label, size: 28) { apply(mark) } }
    private var divider: some View { theme.color(.line).frame(width: 1, height: 16).padding(.horizontal, 4) }
}

private struct AttachedFiles: View {
    @Binding var files: [URL]
    @Environment(\.theme) private var theme

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(files, id: \.self) { file in
                    HStack(spacing: 7) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: file.path)).resizable().frame(width: 20, height: 20).accessibilityHidden(true)
                        Text(file.lastPathComponent).font(TypeScale.body).foregroundStyle(theme.color(.text)).lineLimit(1).truncationMode(.middle).frame(maxWidth: 180)
                        SignButton("xmark", label: "Remove \(file.lastPathComponent)", size: 22) { files.removeAll { $0 == file } }
                    }
                    .padding(.leading, 9)
                    .padding(.trailing, 4)
                    .frame(height: 34)
                    .background(theme.color(.raised), in: .rounded(11))
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        }
        .scrollIndicators(.never)
    }
}

private struct SuggestionList: View {
    let desk: WritingDesk
    let pictures: Pictures
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(desk.suggestions.enumerated()), id: \.element.id) { index, suggestion in
                Button { _ = desk.take(suggestion) } label: {
                    HStack(spacing: 9) {
                        sign(suggestion).frame(width: 24, height: 24)
                        Text(suggestion.title).font(TypeScale.bodyStrong).foregroundStyle(theme.color(.text))
                        Text(suggestion.detail).font(TypeScale.detail).foregroundStyle(theme.color(.secondary))
                        Spacer(minLength: 0)
                    }
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .frame(height: 34)
                    .background(theme.color(.selected).opacity(index == desk.chosen ? 1 : 0), in: .rounded(9))
                    .contentShape(.rect)
                }
                .buttonStyle(.bare)
                .onHover { if $0 { desk.chosen = index } }
                .accessibilityAddTraits(index == desk.chosen ? .isSelected : [])
            }
        }
        .padding(6)
        .frame(width: 380)
        .floats(corner: Corner.popover)
    }

    @ViewBuilder private func sign(_ suggestion: Suggestion) -> some View {
        if let person = suggestion.person {
            Face(id: person.id, name: person.name, picture: pictures.face(person.id), size: 24)
        } else if let id = suggestion.emoji?.id {
            if let picture = pictures.emoji(id) { Image(decorative: picture, scale: 1).resizable().scaledToFit() }
        } else if let emoji = suggestion.emoji {
            Text(EmojiCatalog.shared.toned(emoji).glyph).font(.system(size: 18))
        } else {
            Image(systemName: suggestion.symbol ?? "circle").font(.system(size: 13, weight: .medium)).foregroundStyle(theme.color(.secondary))
        }
    }
}
