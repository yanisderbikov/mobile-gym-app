import SwiftUI
import UIKit

/// UIKit-level styling that SwiftUI has no modifier for.
enum ThemeAppearance {
    /// Colours system navigation titles with the theme's text colour. Installed once at launch: the colour
    /// is dynamic and follows the interface style, and each theme forces its own style
    /// (male = dark, female = light), so it is always the right one.
    static func install() {
        let title = UIColor { traits in
            UIColor(traits.userInterfaceStyle == .dark ? Theme.male.textPrimary : Theme.female.textPrimary)
        }
        let navigationBar = UINavigationBar.appearance()
        navigationBar.largeTitleTextAttributes = [.foregroundColor: title]
        navigationBar.titleTextAttributes = [.foregroundColor: title]
    }
}
