import ChatCore
import SwiftUI

/// The emoji of somebody's status. Its words come up under the pointer.
public struct StatusSign: View {
    private let status: StatusRow
    private let pictures: Pictures
    private let size: CGFloat

    public init(_ status: StatusRow, pictures: Pictures, size: CGFloat = 14) { (self.status, self.pictures, self.size) = (status, pictures, size) }

    public var body: some View {
        Group {
            if !status.glyph.isEmpty {
                Text(status.glyph).font(.system(size: size))
            } else if let id = status.picture, let picture = pictures.emoji(id) {
                Image(decorative: picture, scale: 1).resizable().scaledToFit().frame(width: size + 3, height: size + 3)
            }
        }
        .help(status.text)
        .accessibilityLabel("Status: \(status.text.isEmpty ? status.emoji : status.text)")
    }
}
