import LoopCore
import SwiftUI
import UIKit

/// The colour of each family of sound, the same wherever a layer is drawn: its chip, its dots
/// on the ring, its pads. The accent colour is not among them: it is kept for the transport,
/// Record and Erase.
extension SoundFamily {
    var color: Color {
        switch self {
        case .drums: Self.adaptive(dark: (1.00, 0.72, 0.20), light: (0.80, 0.50, 0.00))
        case .bass: Self.adaptive(dark: (0.35, 0.62, 1.00), light: (0.00, 0.42, 0.90))
        case .keys: Self.adaptive(dark: (0.70, 0.52, 1.00), light: (0.48, 0.27, 0.88))
        case .lead: Self.adaptive(dark: (1.00, 0.45, 0.85), light: (0.80, 0.15, 0.62))
        case .pad: Self.adaptive(dark: (0.35, 0.85, 0.50), light: (0.10, 0.60, 0.28))
        case .texture: Self.adaptive(dark: (0.30, 0.82, 0.90), light: (0.00, 0.55, 0.65))
        }
    }

    private static func adaptive(dark: (Double, Double, Double), light: (Double, Double, Double)) -> Color {
        Color(
            uiColor: UIColor { traits in
                let (red, green, blue) = traits.userInterfaceStyle == .dark ? dark : light
                return UIColor(red: red, green: green, blue: blue, alpha: 1)
            })
    }
}

extension LayerTint {
    /// The family's colour; a second layer of the family is a step nearer the text colour
    /// (lighter in the dark, darker in the light), a third another step.
    var color: Color {
        shade == 0 ? family.color : family.color.mix(with: .primary, by: min(Double(shade) * 0.3, 0.75))
    }
}
