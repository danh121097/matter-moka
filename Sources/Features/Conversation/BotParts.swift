import ChatCore
import DesignSystem
import SwiftUI

extension View {
    /// The menu of a bot's message, beside the click that opened it.
    func choosesForBots(_ talk: ListTalk, store: ChatStore, conversation: ConversationStore) -> some View { modifier(BotChoice(talk: talk, store: store, conversation: conversation)) }
}

private struct BotChoice: ViewModifier {
    let talk: ListTalk
    let store: ChatStore
    let conversation: ConversationStore
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content.popover(isPresented: .init { talk.choosing != nil } set: { if !$0 { talk.choosing = nil } }, attachmentAnchor: .rect(.rect(talk.choosing?.place ?? .zero)), arrowEdge: .bottom) {
            if let (row, action, _) = talk.choosing {
                ActionMenu([store.options(action.source, action.options).map { option in
                    MenuEntry(option.title, isChosen: option.title == action.chosen) { conversation.press(row, action, option: option) }
                }]) { talk.choosing = nil }.environment(\.theme, theme)
            }
        }
    }
}

extension ChatStore {
    /// What a menu of a bot offers: its own list, or the people or channels of the server.
    func options(_ source: String, _ own: [BotOption]) -> [BotOption] {
        switch source {
        case "users": everybodyKnown.map { BotOption(title: $0.name, value: $0.id) }
        case "channels": sections.flatMap(\.channels).filter { $0.kind == .public || $0.kind == .private }.map { BotOption(title: $0.name, value: $0.id) }
        default: own
        }
    }
}

/// What a bot asks the person to fill in.
public struct BotFormSheet: View {
    private let store: ChatStore
    private let form: BotForm
    @State private var values: [String: String]
    @FocusState private var focused: String?
    @Environment(\.theme) private var theme

    public init(store: ChatStore, form: BotForm) {
        (self.store, self.form) = (store, form)
        _values = State(initialValue: Dictionary(form.fields.map { ($0.name, $0.value) }) { first, _ in first })
    }

    private var isComplete: Bool { form.fields.allSatisfy { $0.isOptional || $0.kind == .switch || values[$0.name]?.isEmpty == false } }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(form.title).font(TypeScale.title).foregroundStyle(theme.color(.text)).lineLimit(1).accessibilityAddTraits(.isHeader)
                Spacer()
                SignButton("xmark", label: "Close", action: store.closeForm).keyboardShortcut(.cancelAction)
            }
            .padding(.leading, 20).padding(.trailing, 12).frame(height: 52)
            .overlay(alignment: .bottom) { theme.color(.line).frame(height: 1) }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !form.about.isEmpty { Text(form.about).font(TypeScale.body).foregroundStyle(theme.color(.secondary)) }
                    ForEach(form.fields, id: \.name, content: line)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 420).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Text(store.formProblem?.whole ?? "").font(TypeScale.body).foregroundStyle(theme.color(.red)).lineLimit(2)
                Spacer(minLength: 0)
                if store.isSendingForm { ProgressView().controlSize(.small) }
                Button("Cancel", action: store.closeForm).buttonStyle(QuietButtonStyle())
                Button(form.action) { store.send(form, values) }.buttonStyle(MainButtonStyle()).keyboardShortcut(.defaultAction).disabled(!isComplete || store.isSendingForm)
            }
            .padding(16)
            .overlay(alignment: .top) { theme.color(.line).frame(height: 1) }
        }
        .frame(width: 440)
        .background(theme.color(.solid))
    }

    private func value(_ field: FormField) -> Binding<String> { .init { values[field.name] ?? "" } set: { values[field.name] = $0 } }

    @ViewBuilder private func line(_ field: FormField) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            switch field.kind {
            case .line: LabelledField(title(field), symbol: field.isNumber ? "number" : "pencil", isFocused: focused == field.name) { TextField("", text: value(field), prompt: Text(field.hint)).focused($focused, equals: field.name) }
            case .password: LabelledField(title(field), symbol: "lock", isFocused: focused == field.name) { SecureField("", text: value(field), prompt: Text(field.hint)).focused($focused, equals: field.name) }
            case .lines:
                name(field)
                TextField("", text: value(field), prompt: Text(field.hint), axis: .vertical).textFieldStyle(.plain).font(.system(size: 14)).lineLimit(3...8).focused($focused, equals: field.name).accessibilityLabel(field.title)
                    .padding(12).background(theme.color(.raised), in: .rounded(14)).overlay { RoundedRectangle.rounded(14).strokeBorder(theme.color(focused == field.name ? .mark : .line), lineWidth: 1) }
            case .menu, .choices:
                name(field)
                let options = store.options(field.source, field.options)
                Choice(field.title, (values[field.name]?.isEmpty == false ? [] : [("", field.hint.isEmpty ? "Choose…" : field.hint)]) + options.map { ($0.value, $0.title) }, selection: value(field))
            case .switch:
                Toggle(isOn: .init { values[field.name] == "true" } set: { values[field.name] = $0 ? "true" : "false" }) { Text(field.hint.isEmpty ? field.title : field.hint).font(TypeScale.body).foregroundStyle(theme.color(.text)) }.toggleStyle(.switch)
            }
            if let problem = store.formProblem?.fields[field.name] {
                Text(problem).font(TypeScale.detail).foregroundStyle(theme.color(.red))
            } else if !field.help.isEmpty {
                Text(field.help).font(TypeScale.detail).foregroundStyle(theme.color(.tertiary))
            }
        }
    }

    private func title(_ field: FormField) -> String { field.isOptional ? "\(field.title) (optional)" : field.title }
    private func name(_ field: FormField) -> some View { Text(title(field)).font(TypeScale.label).foregroundStyle(theme.color(.secondary)) }
}
