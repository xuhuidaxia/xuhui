import SwiftUI

@main
struct ScanMasterApp: App {
    @StateObject private var store = DocumentStore.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
        }
    }
}
