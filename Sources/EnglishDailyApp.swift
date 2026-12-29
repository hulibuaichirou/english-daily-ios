import SwiftUI

@main
struct EnglishDailyApp: App {
    @StateObject private var store = Store()
    @StateObject private var wordStore = WordStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(wordStore)
        }
    }
}
