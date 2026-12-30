import SwiftUI

@main
struct EnglishDailyApp: App {
    @StateObject private var store: Store
    @StateObject private var wordStore: WordStore
    @StateObject private var syncManager: SyncManager

    init() {
        let store = Store()
        let wordStore = WordStore()
        let syncManager = SyncManager()
        syncManager.configure(store: store, wordStore: wordStore)
        _store = StateObject(wrappedValue: store)
        _wordStore = StateObject(wrappedValue: wordStore)
        _syncManager = StateObject(wrappedValue: syncManager)
        // 启动即监测网络：有网自动同步（下词库、补在线句子），离线安静跳过。
        // 后台异步进行，不阻塞首屏练习题。
        syncManager.start()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(wordStore)
                .environmentObject(syncManager)
        }
    }
}
