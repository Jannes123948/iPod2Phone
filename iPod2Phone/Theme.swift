import UIKit

struct Theme {
    let bodyColors: [UIColor]
    let bodyLocations: [NSNumber]
    let bezel: UIColor
    let wheel: UIColor
    let wheelLabel: UIColor
    let centerTop: UIColor
    let centerBottom: UIColor
    let centerRim: UIColor
    let wheelShadowOpacity: Float

    static let silver = Theme(
        bodyColors: [UIColor(white: 0.74, alpha: 1), UIColor(white: 0.93, alpha: 1),
                     UIColor(white: 0.86, alpha: 1), UIColor(white: 0.42, alpha: 1)],
        bodyLocations: [0, 0.1, 0.55, 1],
        bezel: UIColor(white: 0.17, alpha: 1),
        wheel: .white,
        wheelLabel: UIColor(white: 0.40, alpha: 1),
        centerTop: UIColor(white: 0.70, alpha: 1),
        centerBottom: UIColor(white: 0.90, alpha: 1),
        centerRim: UIColor(white: 0.80, alpha: 1),
        wheelShadowOpacity: 0.25)

    static let black = Theme(
        bodyColors: [UIColor(white: 0.30, alpha: 1), UIColor(white: 0.20, alpha: 1),
                     UIColor(white: 0.12, alpha: 1), UIColor(white: 0.03, alpha: 1)],
        bodyLocations: [0, 0.1, 0.55, 1],
        bezel: UIColor(white: 0.02, alpha: 1),
        wheel: UIColor(white: 0.12, alpha: 1),
        wheelLabel: UIColor(white: 0.78, alpha: 1),
        centerTop: UIColor(white: 0.05, alpha: 1),
        centerBottom: UIColor(white: 0.20, alpha: 1),
        centerRim: UIColor(white: 0.25, alpha: 1),
        wheelShadowOpacity: 0.6)

    static var current: Theme {
        return Settings.caseStyle == .black ? .black : .silver
    }
}

enum Palette {
    static let selectionTop = UIColor(red: 0.44, green: 0.64, blue: 0.90, alpha: 1)
    static let selectionBottom = UIColor(red: 0.21, green: 0.41, blue: 0.69, alpha: 1)
    static let rowEven = UIColor.white
    static let rowOdd = UIColor(white: 0.925, alpha: 1)
    static let text = UIColor(white: 0.05, alpha: 1)
    static let secondaryText = UIColor(white: 0.40, alpha: 1)
    static let chevron = UIColor(white: 0.74, alpha: 1)
    static let statusTop = UIColor(white: 0.97, alpha: 1)
    static let statusBottom = UIColor(white: 0.84, alpha: 1)
}
