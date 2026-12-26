import SwiftUI

@main
struct SummerApp: App {
    @StateObject private var app = AppState()
    @StateObject private var footprints = FootprintStore()
    @StateObject private var cloud = CloudChatStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(app)
                .environmentObject(footprints)
                .environmentObject(cloud)
        }
    }
}
