import SwiftUI

@main
struct HIRFAApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.layoutDirection, .rightToLeft)
                .tint(Color(red: 0.25, green: 0.43, blue: 0.31))
        }
    }
}
