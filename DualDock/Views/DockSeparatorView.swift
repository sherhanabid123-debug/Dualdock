import SwiftUI

struct DockSeparatorView: View {
    let isHorizontalDock: Bool
    let length: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let color = colorScheme == .dark
            ? Color.white.opacity(0.24)
            : Color.black.opacity(0.20)

        RoundedRectangle(cornerRadius: 0.5, style: .continuous)
            .fill(color)
            .frame(
                width: isHorizontalDock ? 1.0 : length * 0.72,
                height: isHorizontalDock ? length * 0.72 : 1.0
            )
            .padding(isHorizontalDock ? .horizontal : .vertical, 4)
    }
}
