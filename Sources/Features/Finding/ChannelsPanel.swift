import ChatCore
import ChatLooks
import DesignSystem
import SwiftUI

/// The channels of the team that anybody may join.
public struct ChannelsPanel: View {
    private let store: ChatStore
    private let create: () -> Void
    private let close: () -> Void
    @State private var words = ""
    @State private var marked = 0
    @FocusState private var isTyping: Bool
    @Environment(\.theme) private var theme

    public init(store: ChatStore, create: @escaping () -> Void, close: @escaping () -> Void) { (self.store, self.create, self.close) = (store, create, close) }

    private var found: [OpenChannel] { NameSearch.find(words, in: store.openChannels ?? [], name: { "\($0.name) \($0.purpose)" }) }

    public var body: some View {
        let found = found
        FloatingBox(close: close) {
            PanelSearch(symbol: "number", prompt: "Find a channel to join", words: $words, isWaiting: store.openChannels == nil && store.openChannelsFailed == nil, isTyping: $isTyping, submit: { if found.indices.contains(marked) { join(found[marked]) } }) {
                if !found.isEmpty { marked = (marked + $0 + found.count) % found.count }
            }
            theme.color(.line).frame(height: 1)
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(Array(found.enumerated()), id: \.element.id) { index, channel in
                            Button { join(channel) } label: { line(channel, isMarked: index == marked) }.buttonStyle(.bare).onHover { if $0 { marked = index } }
                        }
                        if let reason = store.openChannelsFailed {
                            PanelNote(reason)
                        } else if store.openChannels != nil, found.isEmpty {
                            PanelNote("No channel by that name")
                        }
                    }
                    .padding(8)
                }
                .frame(height: 360)
                .scrollIndicators(.never)
                .onChange(of: marked) { if found.indices.contains(marked) { scroll.scrollTo(found[marked].id) } }
            }
            HStack {
                Text(store.openChannels.map { $0.count == 1 ? "1 channel" : "\($0.count) channels" } ?? " ").font(TypeScale.body).foregroundStyle(theme.color(.secondary))
                Spacer()
                Button("New channel", action: create).buttonStyle(QuietButtonStyle())
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .overlay(alignment: .top) { theme.color(.line).frame(height: 1) }
        }
        .takesCursor($isTyping)
        .onAppear(perform: store.loadOpenChannels)
        .onDisappear(perform: store.forgetOpenChannels)
        .onChange(of: words) { marked = 0 }
    }

    private func join(_ channel: OpenChannel) {
        close()
        store.join(channel)
    }

    private func line(_ channel: OpenChannel, isMarked: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "number").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.color(.secondary)).frame(width: 28, height: 28).background(theme.color(.raised), in: .rounded(9))
            VStack(alignment: .leading, spacing: 1) {
                Text(channel.name).font(.system(size: 14, weight: .medium)).foregroundStyle(theme.color(.text))
                if !channel.purpose.isEmpty { Text(channel.purpose).font(TypeScale.detail).foregroundStyle(theme.color(.tertiary)) }
            }
            Spacer(minLength: 8)
            if channel.people > 0 { Label("\(channel.people)", systemImage: "person.2").font(TypeScale.detail).foregroundStyle(theme.color(.tertiary)) }
            Text(channel.isJoined ? "Open" : "Join").font(TypeScale.bodyStrong).foregroundStyle(theme.color(channel.isJoined ? .secondary : .mark)).frame(width: 44, alignment: .trailing)
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .frame(height: 50)
        .background(theme.color(.selected).opacity(isMarked ? 1 : 0), in: .rounded(12))
        .contentShape(.rect)
    }
}

/// The name, the purpose and who may see a channel that is to be made.
public struct NewChannelPanel: View {
    private let store: ChatStore
    private let close: () -> Void
    @State private var name = ""
    @State private var purpose = ""
    @State private var isPrivate = false
    @FocusState private var isNaming: Bool
    @FocusState private var isTelling: Bool
    @Environment(\.theme) private var theme

    public init(store: ChatStore, close: @escaping () -> Void) { (self.store, self.close) = (store, close) }

    private var isNamed: Bool { !name.allSatisfy(\.isWhitespace) }

    public var body: some View {
        FloatingBox(close: close) {
            VStack(alignment: .leading, spacing: 16) {
                Text("New channel").font(.system(size: 20, weight: .bold)).foregroundStyle(theme.color(.text)).accessibilityAddTraits(.isHeader)
                LabelledField("Name", symbol: isPrivate ? "lock" : "number", isFocused: isNaming) { TextField("", text: $name, prompt: Text("Design review")).focused($isNaming).onSubmit(make) }
                LabelledField("What it is for (optional)", symbol: "text.alignleft", isFocused: isTelling) { TextField("", text: $purpose, prompt: Text("Screens to look at together")).focused($isTelling).onSubmit(make) }
                HStack(spacing: 14) {
                    Segments([.init(false, "Public", symbol: "number"), .init(true, "Private", symbol: "lock")], selection: $isPrivate)
                    Text(isPrivate ? "Only people who are invited see it." : "Everybody in the team can find and join it.").font(TypeScale.body).foregroundStyle(theme.color(.secondary))
                }
                HStack(spacing: 10) {
                    Spacer()
                    Button("Cancel", action: close).buttonStyle(QuietButtonStyle())
                    Button("Create channel", action: make).buttonStyle(MainButtonStyle()).disabled(!isNamed)
                }
            }
            .padding(22)
        }
        .takesCursor($isNaming)
    }

    private func make() {
        guard isNamed else { return }
        close()
        store.createChannel(name: name, purpose: purpose, isPrivate: isPrivate)
    }
}
