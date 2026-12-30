import ChatCore
import DesignSystem
import SwiftUI

/// What a message said before it was edited.
struct VersionsSheet: View {
    let store: ChatStore
    let row: MessageRow
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    private var versions: [Version]? { store.versions?.postID == row.id ? store.versions?.all : nil }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Edits").font(TypeScale.title).foregroundStyle(theme.color(.text)).accessibilityAddTraits(.isHeader)
                Spacer()
                SignButton("xmark", label: "Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(.leading, 20).padding(.trailing, 12)
            .frame(height: 52)
            .overlay(alignment: .bottom) { theme.color(.line).frame(height: 1) }
            if let versions {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(versions.enumerated()), id: \.offset) { index, version in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(index == 0 ? "Now" : Date(timeIntervalSince1970: Double(version.timeMs) / 1000).formatted(date: .abbreviated, time: .shortened))
                                    .font(TypeScale.label).foregroundStyle(theme.color(index == 0 ? .mark : .tertiary))
                                Text(version.text).font(.system(size: 13.5)).foregroundStyle(theme.color(index == 0 ? .text : .secondary)).textSelection(.enabled)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(theme.color(.raised), in: .rounded(14))
                        }
                    }
                    .padding(16)
                }
            } else if let reason = store.versionsFailed {
                VStack(spacing: 12) {
                    Text(reason).font(TypeScale.body).foregroundStyle(theme.color(.secondary)).multilineTextAlignment(.center)
                    Button("Try again") { store.loadVersions(of: row) }.buttonStyle(QuietButtonStyle())
                }
                .padding(30)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 460, height: 420)
        .background(theme.color(.solid))
        .onAppear { store.loadVersions(of: row) }
    }
}
