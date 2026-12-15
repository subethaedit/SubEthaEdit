//  UserAppearance.swift
//  SubEthaEdit-iOS

import SwiftUI
import UIKit

/// The hues SubEthaEdit picks from for new users (0...100), as computed in
/// AppController with integer division: {0, 3300/360, 6600/360, ...}.
let SEEUserHuePalette: [Double] = [0, 9, 18, 30, 50, 63, 73, 88]

extension UIColor {
    /// Same mapping as HueToColorValueTransformer on the Mac.
    static func see_userColor(hue: Double?) -> UIColor {
        guard let hue else { return .systemGray }
        let h = hue / 100
        let brightness: CGFloat = (h > 57.0 / 360.0 && h < 180.0 / 360.0) ? 0.95 : 1.0
        return UIColor(hue: h, saturation: 1, brightness: brightness, alpha: 1)
    }
}

extension TCMMMUser {
    var see_color: UIColor {
        UIColor.see_userColor(hue: userHue?.doubleValue)
    }

    var see_image: UIImage? {
        guard let data = properties()[TCMMMUserPropertyKeyImageAsPNGData] as? Data else { return nil }
        return UIImage(data: data)
    }

    var see_displayName: String {
        let name = self.name ?? ""
        return name.isEmpty ? String(localized: "Anonymous") : name
    }
}

/// A user's picture, or their initials on their color.
struct UserAvatar: View {
    let user: TCMMMUser
    var size: CGFloat = 28

    var body: some View {
        Group {
            if let image = user.see_image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(initials)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(user.see_color))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color(user.see_color), lineWidth: 2))
        .accessibilityLabel(user.see_displayName)
    }

    private var initials: String {
        user.see_displayName.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
    }
}
