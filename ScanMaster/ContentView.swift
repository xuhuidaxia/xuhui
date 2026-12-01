import SwiftUI

struct ContentView: View {
    var body: some View {
        DocumentListView()
    }
}

#Preview {
    ContentView()
        .environmentObject(DocumentStore.shared)
}
