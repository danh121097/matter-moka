import ChatCore
import DesignSystem
import SwiftUI

struct Card<Content: View>: View {
    let title: String
    var about = ""
    @ViewBuilder let content: Content
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(TypeScale.title).foregroundStyle(theme.color(.text)).accessibilityAddTraits(.isHeader)
                if !about.isEmpty { Text(about).font(TypeScale.body).foregroundStyle(theme.color(.secondary)) }
            }
            content
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.color(.raised), in: .rounded(20))
    }
}

/// A choice in words with its control at the end.
struct Line<Control: View>: View {
    let title: String
    var about = ""
    @ViewBuilder let control: Control
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(TypeScale.bodyStrong).foregroundStyle(theme.color(.text))
                if !about.isEmpty { Text(about).font(TypeScale.detail).foregroundStyle(theme.color(.secondary)) }
            }
            Spacer(minLength: 0)
            control.clickable()
        }
        .frame(minHeight: 34)
    }
}

/// Something that did not come, and another try.
struct FailedNote: View {
    let reason: String
    let retry: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 14) {
            Label(reason, systemImage: "exclamationmark.circle.fill").font(TypeScale.body).foregroundStyle(theme.color(.red)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Try again", action: retry).buttonStyle(QuietButtonStyle())
        }
    }
}

/// What the server said to a form, beside its button.
struct OutcomeNote: View {
    let outcome: AccountStore.Outcome
    let done: String
    @Environment(\.theme) private var theme

    var body: some View {
        Group {
            switch outcome {
            case .idle: EmptyView()
            case .waiting: ProgressView().controlSize(.small)
            case .done: Label(done, systemImage: "checkmark.circle.fill").foregroundStyle(theme.color(.green))
            case .refused(let reason): Label(reason, systemImage: "exclamationmark.circle.fill").foregroundStyle(theme.color(.red)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(TypeScale.body)
        .transition(.opacity)
        .onChange(of: outcome) {
            switch outcome {
            case .done: AccessibilityNotification.Announcement(done).post()
            case .refused(let reason): AccessibilityNotification.Announcement(reason).post()
            default: break
            }
        }
    }
}
