import UIKit
import AudioToolbox

enum CaseStyle: String {
    case silver, black
}

enum Settings {
    private static let defaults = UserDefaults.standard

    static func registerDefaults() {
        defaults.register(defaults: [
            "clickSound": true,
            "haptics": true,
            "caseStyle": CaseStyle.silver.rawValue
        ])
    }

    static var clickSound: Bool {
        get { return defaults.bool(forKey: "clickSound") }
        set { defaults.set(newValue, forKey: "clickSound") }
    }

    static var haptics: Bool {
        get { return defaults.bool(forKey: "haptics") }
        set { defaults.set(newValue, forKey: "haptics") }
    }

    static var caseStyle: CaseStyle {
        get { return CaseStyle(rawValue: defaults.string(forKey: "caseStyle") ?? "") ?? .silver }
        set { defaults.set(newValue.rawValue, forKey: "caseStyle") }
    }
}

/// Klick-Geräusch + Haptik für das Click Wheel.
enum Feedback {
    private static let selection = UISelectionFeedbackGenerator()
    private static let impact = UIImpactFeedbackGenerator(style: .light)

    static func tick() {
        if Settings.haptics {
            selection.selectionChanged()
            selection.prepare()
        }
        if Settings.clickSound { AudioServicesPlaySystemSound(1104) }
    }

    static func press() {
        if Settings.haptics {
            impact.impactOccurred()
            impact.prepare()
        }
        if Settings.clickSound { AudioServicesPlaySystemSound(1104) }
    }
}
