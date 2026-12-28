import SwiftUI

@Observable @MainActor final class AppearanceManager {
    private(set) var option: AppearanceOption
    init(saved: AppearanceOption?) { option = saved ?? .dark }
    func select(_ new: AppearanceOption) { option = new }
    var colorScheme: ColorScheme? {
        switch option {
        case .dark: .dark
        case .light: .light
        case .system: nil
        }
    }
}
