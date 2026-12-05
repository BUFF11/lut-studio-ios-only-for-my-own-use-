import SwiftUI

@main
struct LUTStudioApp: App {
    @State private var store = LUTStore()
    @State private var catalogService = OnlineCatalogService()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                .environment(catalogService)
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    do {
                        try store.importFile(at: url)
                        store.selectedTab = .local
                    } catch {
                        store.showToast("导入失败：\(error.localizedDescription)")
                    }
                }
        }
    }
}
