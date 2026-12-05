import SwiftUI

struct ContentView: View {
    @Environment(LUTStore.self) private var store

    var body: some View {
        @Bindable var bindableStore = store

        ZStack(alignment: .top) {
            TabView(selection: $bindableStore.selectedTab) {
                DiscoverView()
                    .tabItem {
                        Label(AppTab.discover.rawValue, systemImage: AppTab.discover.systemImage)
                    }
                    .tag(AppTab.discover)

                LocalLibraryView()
                    .tabItem {
                        Label(AppTab.local.rawValue, systemImage: AppTab.local.systemImage)
                    }
                    .tag(AppTab.local)

                StudioView()
                    .tabItem {
                        Label(AppTab.studio.rawValue, systemImage: AppTab.studio.systemImage)
                    }
                    .tag(AppTab.studio)

                WatermarkBatchView()
                    .tabItem {
                        Label(AppTab.watermark.rawValue, systemImage: AppTab.watermark.systemImage)
                    }
                    .tag(AppTab.watermark)
            }
            .tint(Color.accentColor)

            if let toast = store.toastMessage {
                Text(toast)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(
                        Capsule()
                            .stroke(Color.white.opacity(0.18), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(100)
            }
        }
        .animation(.spring(duration: 0.3), value: store.toastMessage)
    }
}
