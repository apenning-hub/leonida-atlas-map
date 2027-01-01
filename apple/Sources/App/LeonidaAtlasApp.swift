import SwiftUI

@main
struct LeonidaAtlasApp: App {
    #if targetEnvironment(simulator)
    init() { LowMemory.keep() }
    #endif
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .commands { AtlasCommands() }
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1400, height: 900)
        #endif
    }
}
