import SwiftUI

extension View {
    /// The app's shared card: raised surface, hairline border, 12-point corners.
    func cardStyle(cornerRadius: CGFloat = 12) -> some View {
        self
            .background(TOTLColor.card)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius).stroke(TOTLColor.hairline, lineWidth: 1))
    }
}
