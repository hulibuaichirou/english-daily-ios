import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("练习", systemImage: "pencil.circle.fill") }
            VocabView()
                .tabItem { Label("背单词", systemImage: "text.book.closed.fill") }
            CourseListView()
                .tabItem { Label("课程", systemImage: "list.bullet.rectangle") }
            WrongBookView()
                .tabItem { Label("错句本", systemImage: "book.closed") }
                .badge(store.wrongIDs.count)
            DictionaryView()
                .tabItem { Label("查词", systemImage: "magnifyingglass") }
        }
    }
}

struct HomeView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var wordStore: WordStore
    @EnvironmentObject var syncManager: SyncManager
    @State private var lessonID: Int? = nil

    private var lesson: Lesson {
        if let lessonID = lessonID,
           let found = CourseData.lessons.first(where: { $0.id == lessonID }) {
            return found
        }
        return store.nextLesson
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("今日练习")
                                .font(.headline)
                            Text("第 \(lesson.id) 课 · \(lesson.title)（\(lesson.scene)）")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Text("已完成 \(store.completedLessons.count)/\(CourseData.lessons.count) 课")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                    Picker("练习量", selection: $store.mode) {
                        ForEach(StudyMode.allCases) { mode in
                            Text(mode == .light ? "轻量（上班日）" : "完整（休息日）").tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text(store.mode == .light ? "轻量版每课只练前 4 句，上班日也不断线。" : "完整版每课练全部 8 句，休息日多学一点。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    // 内容量统计：一眼看到有多少可学
                    HStack(spacing: 8) {
                        homeStat(title: "词库", value: "\(wordStore.sourceWords.count)词")
                        homeStat(title: "已学单词", value: "\(wordStore.learnedCount)")
                        homeStat(title: "待复习", value: "\(wordStore.dueCount)")
                        homeStat(title: "在线句缓存", value: "\(store.onlineSentences.count)句")
                        homeStat(title: "连续打卡", value: "\(store.streak)天")
                    }
                    syncCard
                    NavigationLink {
                        OnlineSentencesView()
                    } label: {
                        Label("在线句子：联网拉新句练习（已缓存 \(store.onlineSentences.count) 句）", systemImage: "globe")
                            .font(.subheadline.bold())
                    }
                    if store.completedLessons.contains(lesson.id) && store.completedLessons.count < CourseData.lessons.count {
                        Button("这一课完成了，去下一课：\(store.nextLesson.title)") {
                            lessonID = store.nextLesson.id
                        }
                        .font(.subheadline.bold())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)

                PracticeView(
                    title: "第 \(lesson.id) 课 · \(lesson.title)",
                    sentences: Array(lesson.sentences.prefix(store.mode.sentenceLimit)),
                    lesson: lesson
                )
                .id("home-\(lesson.id)-\(store.mode.rawValue)")
            }
            .navigationTitle("日常口语")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if lessonID == nil { lessonID = store.nextLesson.id }
            }
        }
    }

    /// 在线同步状态卡：app 自动联网同步，这里一眼看到状态，也可手动立即同步。
    private var syncCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: syncManager.isOnline ? "wifi" : "wifi.slash")
                    .foregroundColor(syncManager.isOnline ? .green : .orange)
                Text(syncManager.isOnline ? "在线同步：已联网，自动同步" : "在线同步：当前离线")
                    .font(.subheadline.bold())
                Spacer()
                if syncManager.isSyncing {
                    ProgressView()
                }
                Button("立即同步") {
                    syncManager.syncNow()
                }
                .font(.subheadline.bold())
                .buttonStyle(.bordered)
                .disabled(syncManager.isSyncing)
            }
            Text(wordStore.isLibraryDownloaded
                 ? "词库：已下载 \(wordStore.words.count) 词，离线可背"
                 : "词库：还没下载，联网后会自动下载")
                .font(.caption)
                .foregroundColor(.secondary)
            Text("在线句缓存：\(store.onlineSentences.count) 句（少于 100 句会自动补拉）· 上次同步：\(lastSyncText)")
                .font(.caption)
                .foregroundColor(.secondary)
            if syncManager.isSyncing, wordStore.isDownloading, let fraction = wordStore.downloadFraction {
                ProgressView(value: fraction)
            }
            if !syncManager.syncMessage.isEmpty {
                Text(syncManager.syncMessage)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    private var lastSyncText: String {
        guard let date = syncManager.lastSyncDate else { return "还没同步过" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: date)
    }

    private func homeStat(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.subheadline.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(10)
    }
}

struct CourseListView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        OnlineSentencesView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "globe")
                                .foregroundColor(.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("在线句子（联网拉新句）")
                                    .font(.body)
                                Text("Tatoeba 日常中英句 · 已缓存 \(store.onlineSentences.count) 句 · 离线可练")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                Section("内置课程（30课 · 240句）") {
                ForEach(CourseData.lessons) { lesson in
                NavigationLink {
                    PracticeView(
                        title: "第 \(lesson.id) 课 · \(lesson.title)",
                        sentences: Array(lesson.sentences.prefix(store.mode.sentenceLimit)),
                        lesson: lesson
                    )
                    .id("course-\(lesson.id)-\(store.mode.rawValue)")
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: store.completedLessons.contains(lesson.id) ? "checkmark.circle.fill" : "circle")
                            .foregroundColor(store.completedLessons.contains(lesson.id) ? .green : .secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("第 \(lesson.id) 课 · \(lesson.title)")
                                .font(.body)
                            Text("\(lesson.scene) · \(lesson.sentences.count) 句")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
                }
                }
            }
            .navigationTitle("全部课程")
        }
    }
}

struct WrongBookView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        NavigationStack {
            Group {
                if store.wrongSentences.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 40))
                            .foregroundColor(.green)
                        Text("错句本是空的")
                            .font(.headline)
                        Text("填错或用过提示的句子会出现在这里，\n重练全对就会移出去。")
                            .multilineTextAlignment(.center)
                            .foregroundColor(.secondary)
                    }
                    .padding()
                } else {
                    List {
                        Section {
                            NavigationLink {
                                PracticeView(
                                    title: "错句重练",
                                    sentences: store.wrongSentences,
                                    isWrongPractice: true
                                )
                                .id("wrong-practice")
                            } label: {
                                Label("开始重练这 \(store.wrongSentences.count) 句", systemImage: "arrow.counterclockwise")
                                    .font(.headline)
                            }
                        }
                        Section("错句列表") {
                            ForEach(store.wrongSentences) { sentence in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(sentence.zh)
                                    Text(sentence.en)
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                }
            }
            .navigationTitle("错句本")
        }
    }
}
