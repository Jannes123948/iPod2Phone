import UIKit

@UIApplicationMain
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        Settings.registerDefaults()
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = IPodViewController()
        window.makeKeyAndVisible()
        self.window = window
        return true
    }

    /// Beim Beenden (z. B. aus dem App-Umschalter gewischt) endet auch die Musik.
    func applicationWillTerminate(_ application: UIApplication) {
        Player.shared.stop()
        RadioPlayer.shared.stop()   // gibt auch den Stick am Pi zurück (wenn die Zeit reicht)
    }
}
