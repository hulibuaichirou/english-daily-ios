import SwiftUI

/// 品牌色：沿用图标的深青，橙色只作少量点缀。
extension Color {
    static let brandTeal = Color(red: 0.0, green: 0.42, blue: 0.45)
    static let brandOrange = Color(red: 0.95, green: 0.5, blue: 0.15)
}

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
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape.fill") }
        }
        .tint(.brandTeal)
    }
}

/// 首页就是练习：打开第一眼是题目，顶部只有一行小标题，
/// 统计和联网同步都在「设置」里，不挤占练习区。
struct HomeView: View {
    @EnvironmentObject var store: Store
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
                HStack {
                    Text("第 \(lesson.id) 课 · \(lesson.title)")
                        .font(.subheadline.bold())
                        .foregroundColor(.brandTeal)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.brandTeal.opacity(0.12))
                        .clipShape(Capsule())
                    Spacer()
                    Label("连续 \(store.streak) 天", systemImage: "flame.fill")
                        .font(.footnote.bold())
                        .foregroundColor(.brandOrange)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.brandOrange.opacity(0.12))
                        .clipShape(Capsule())
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 2)

                PracticeView(
                    title: "第 \(lesson.id) 课 · \(lesson.title)",
                    sentences: Array(lesson.sentences.prefix(store.mode.sentenceLimit)),
                    lesson: lesson,
                    compactHeader: true
                )
                .id("home-\(lesson.id)-\(store.mode.rawValue)")

                Divider()
                HStack(spacing: 20) {
                    NavigationLink {
                        OnlineSentencesView()
                    } label: {
                        Label("在线句子", systemImage: "globe")
                            .font(.subheadline.bold())
                    }
                    Spacer()
                    if store.completedLessons.contains(lesson.id)
                        && store.completedLessons.count < CourseData.lessons.count {
                        Button("去下一课") {
                            lessonID = store.nextLesson.id
                        }
                        .font(.subheadline.bold())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
            }
            .navigationTitle("HI说英语")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if lessonID == nil { lessonID = store.nextLesson.id }
            }
        }
    }
}

/// 设置：联网同步、内容统计、练习量、查词入口都在这里，
/// 不打扰首页练习。自动同步逻辑不变，只是界面搬到这里。
struct SettingsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var wordStore: WordStore
    @EnvironmentObject var syncManager: SyncManager

    var body: some View {
        NavigationStack {
            List {
                Section("联网同步") {
                    LabeledContent("在线状态") {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(syncManager.isOnline ? Color.green : Color.orange)
                                .frame(width: 9, height: 9)
                            Text(syncManager.isOnline ? "已联网" : "离线")
                            if syncManager.isSyncing {
                                ProgressView()
                            }
                        }
                    }
                    LabeledContent("词库", value: wordStore.isLibraryDownloaded
                                   ? "\(wordStore.words.count.formatted()) 词"
                                   : "还没下载")
                    LabeledContent("在线句子", value: "已缓存 \(store.onlineSentences.count) 句")
                    LabeledContent("上次同步", value: lastSyncText)
                    if syncManager.isSyncing, wordStore.isDownloading,
                       let fraction = wordStore.downloadFraction {
                        ProgressView(value: fraction) {
                            Text("正在下载词库… \(Int(fraction * 100))%")
                                .font(.subheadline)
                        }
                    }
                    if !syncManager.syncMessage.isEmpty {
                        Text(syncManager.syncMessage)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    Button {
                        syncManager.syncNow()
                    } label: {
                        Text("立即同步")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(syncManager.isSyncing)
                }

                Section("学习") {
                    Picker("每日新词", selection: $wordStore.dailyNewCount) {
                        Text("10 个").tag(10)
                        Text("20 个").tag(20)
                        Text("30 个").tag(30)
                    }
                    Picker("练习量", selection: $store.mode) {
                        ForEach(StudyMode.allCases) { mode in
                            Text(mode == .light ? "轻量（上班日）" : "完整（休息日）").tag(mode)
                        }
                    }
                    Text(store.mode == .light
                         ? "轻量版每课只练前 4 句，上班日也不断线。"
                         : "完整版每课练全部 8 句，休息日多学一点。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Section("内容与进度") {
                    LabeledContent("词库总数", value: "\(wordStore.sourceWords.count) 词")
                    LabeledContent("已学单词", value: "\(wordStore.learnedCount)")
                    LabeledContent("今日待复习", value: "\(wordStore.dueCount)")
                    LabeledContent("已掌握", value: "\(wordStore.masteredCount)")
                    LabeledContent("已完成课程", value: "\(store.completedLessons.count) / \(CourseData.lessons.count) 课")
                    LabeledContent("连续打卡", value: "\(store.streak) 天")
                }

                Section("其他") {
                    NavigationLink {
                        DictionaryView(embedded: true)
                    } label: {
                        Label("在线查词", systemImage: "magnifyingglass")
                    }
                    AboutDataSources()
                    LabeledContent("版本", value: "2.1.2")
                }
            }
            .navigationTitle("设置")
        }
    }

    private var lastSyncText: String {
        guard let date = syncManager.lastSyncDate else { return "还没同步过" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: date)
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
                                .foregroundColor(.brandTeal)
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
                Section("共 30 课 · 每课 8 句") {
                    ForEach(CourseData.lessons) { lesson in
                        NavigationLink {
                            PracticeView(
                                title: "第 \(lesson.id) 课 · \(lesson.title)",
                                sentences: Array(lesson.sentences.prefix(store.mode.sentenceLimit)),
                                lesson: lesson
                            )
                            .id("course-\(lesson.id)-\(store.mode.rawValue)")
                        } label: {
                            HStack(spacing: 14) {
                                Text("\(lesson.id)")
                                    .font(.headline.bold())
                                    .foregroundColor(.white)
                                    .frame(width: 38, height: 38)
                                    .background(Color.brandTeal)
                                    .clipShape(Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("第 \(lesson.id) 课  \(lesson.title)")
                                        .font(.title3.bold())
                                    Text(lesson.scene)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                if store.completedLessons.contains(lesson.id) {
                                    Label("已完成", systemImage: "checkmark.circle.fill")
                                        .font(.subheadline.bold())
                                        .foregroundColor(.green)
                                } else {
                                    Text("\(lesson.sentences.count) 句")
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                }
                            }
                            .padding(.vertical, 6)
                        }
                    }
                }
            }
            .navigationTitle("课程")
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
                        Section("写错的句子，过几天再练") {
                            ForEach(store.wrongSentences) { sentence in
                                HStack(alignment: .top, spacing: 12) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(sentence.zh)
                                            .font(.title3.bold())
                                        Text(sentence.en)
                                            .font(.subheadline)
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    Text("待复习")
                                        .font(.caption.bold())
                                        .foregroundColor(.brandOrange)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(Color.brandOrange.opacity(0.12))
                                        .clipShape(Capsule())
                                }
                                .padding(.vertical, 6)
                            }
                        }
                        Section {
                            NavigationLink {
                                PracticeView(
                                    title: "错句重练",
                                    sentences: store.wrongSentences,
                                    isWrongPractice: true
                                )
                                .id("wrong-practice")
                            } label: {
                                Text("开始复习（\(store.wrongSentences.count) 句）")
                                    .font(.headline)
                                    .foregroundColor(.brandTeal)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                            }
                        }
                    }
                }
            }
            .navigationTitle("错句本")
        }
    }
}
