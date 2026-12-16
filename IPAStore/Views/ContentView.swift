import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var appState: AppState
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            SearchView()
                .tabItem {
                    Label("Ara", systemImage: "magnifyingglass")
                }
                .tag(0)

            DownloadsView()
                .tabItem {
                    Label("İndirilenler", systemImage: "arrow.down.circle.fill")
                }
                .badge(appState.activeDownloads.count)
                .tag(1)

            AccountView()
                .tabItem {
                    Label("Hesap", systemImage: "person.crop.circle")
                }
                .tag(2)
        }
        .environment(\.dynamicTypeSize, .small)
        .alert(
            "Bilgi",
            isPresented: Binding(
                get: { appState.alertMessage != nil },
                set: { if !$0 { appState.alertMessage = nil } }
            )
        ) {
            Button("Tamam", role: .cancel) {
                appState.alertMessage = nil
            }
        } message: {
            Text(appState.alertMessage ?? "")
        }
    }
}
