import SwiftUI

@main
struct CapitalTrackerApp: App {
  var body: some Scene {
    WindowGroup {
      ConnectView()
        .preferredColorScheme(.dark)
    }
  }
}
