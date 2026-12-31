import ChatCore
import ChatLooks
import DesignSystem
import SwiftUI

/// An emoji, some words and when they go away.
struct StatusEditor: View {
    let store: ChatStore
    @State private var words = ""
    @State private var emoji: EmojiChoice?
    @State private var clears = Clears.today
    @State private var isChoosing = false
    @FocusState private var isWriting: Bool
    @Environment(\.theme) private var theme

    private var isChanged: Bool { words != store.me.status?.text ?? "" || emoji?.name ?? "" != store.me.status?.emoji ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Button { isChoosing = true } label: {
                    Group {
                        if let emoji { StatusSign(row(emoji), pictures: store.pictures, size: 17) } else { Image(systemName: "face.smiling").font(.system(size: 15)).foregroundStyle(theme.color(.tertiary)) }
                    }
                    .frame(width: Size.signButton, height: Size.signButton)
                    .contentShape(.rect)
                    .hoverPlate(isOpen: isChoosing)
                }
                .buttonStyle(.bare)
                .accessibilityLabel("Emoji of your status")
                .popover(isPresented: $isChoosing, arrowEdge: .trailing) { EmojiPicker(store: store) { _, choice in emoji = choice; isChoosing = false }.environment(\.theme, theme) }
                TextField("", text: $words, prompt: Text("Set a status")).textFieldStyle(.plain).font(TypeScale.body).focused($isWriting).onSubmit(save).accessibilityLabel("Your status")
                if store.me.status != nil, !isChanged { SignButton("xmark.circle.fill", label: "Clear status", size: 24, action: clear) }
            }
            .padding(.horizontal, 5)
            .frame(height: 40)
            .background(theme.color(.raised), in: .rounded(12))
            .overlay {
                RoundedRectangle.rounded(12).strokeBorder(theme.color(isWriting ? .mark : .line), lineWidth: 1)
                    .moves(Movement.quick, value: isWriting)
                    .allowsHitTesting(false)
            }
            if isChanged {
                HStack {
                    Choice("Clear after", Self.times, selection: $clears)
                    Spacer()
                    Button("Save", action: save).buttonStyle(MainButtonStyle()).disabled(words.isEmpty && emoji == nil)
                }
                .transition(.offset(y: -6).combined(with: .opacity))
            }
        }
        .moves(Movement.morph, value: isChanged)
        .onAppear(perform: read)
    }

    private static let times: [(Clears, String)] = [
        (.halfHour, "Clear in 30 minutes"), (.hour, "Clear in 1 hour"), (.fourHours, "Clear in 4 hours"), (.today, "Clear tonight"), (.thisWeek, "Clear on Sunday"), (.never, "Don’t clear")
    ]

    private func read() {
        words = store.me.status?.text ?? ""
        emoji = store.me.status.map { EmojiChoice(name: $0.emoji, glyph: $0.glyph, id: $0.picture, words: "", tones: []) }
    }

    private func row(_ emoji: EmojiChoice) -> StatusRow { StatusRow(emoji: emoji.name, glyph: emoji.glyph, picture: emoji.id, text: words, until: nil) }

    private func save() {
        guard !words.isEmpty || emoji != nil else { return }
        // Mattermost wants an emoji with every status.
        let sign = emoji ?? EmojiChoice(name: "speech_balloon", glyph: "💬", id: nil, words: "", tones: [])
        store.setStatus(row(sign), clears: clears)
        (emoji, isWriting) = (sign, false)
    }

    private func clear() {
        store.setStatus(nil)
        read()
    }
}
