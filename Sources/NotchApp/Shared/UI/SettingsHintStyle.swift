import SwiftUI

extension View {
    func settingsHintStyle() -> some View {
        font(.system(size: 11, weight: .regular, design: .default))
            .foregroundStyle(NotchPalette.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
