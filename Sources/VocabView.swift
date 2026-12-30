import SwiftUI

enum VocabMode: String, CaseIterable, Identifiable {
    case card = "卡片"
    case quiz = "四选一"
    case spelling = "拼写"
    var id: String { rawValue }
}

struct VocabView: View {
    @EnvironmentObject var wordStore: WordStore
    @EnvironmentObject var store: Store

    @State private var mode: VocabMode = .card
    @State private var queue: [VocabWord] = []
    @State private var index = 0
    @State private var started = false
    @State private var finished = false
    @State private var requeueCounts: [String: Int] = [:]

    // 当前词的作答状态
    @State private var selectedOption: String? = nil
    @State private var quizOptions: [String] = []
    @State private var spellingText = ""
    @State private var spellingState: WordState = .pending
    @State private var spellingHintShown = false
    @State private var recordedCurrent = false
    @State private var spellingFocused = false

    private var current: VocabWord? {
        queue.indices.contains(index) ? queue[index] : nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // 先背词：方式选择 + 学习区在最上面，
                    // 统计、词库和设置收在下面，不挡第一眼。
                    Picker("背词方式", selection: $mode) {
                        ForEach(VocabMode.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: mode) { _ in resetCurrentState() }

                    sessionSection

                    Divider()
                    statsSection
                    librarySection
                    settingsSection
                }
                .padding(20)
            }
            .navigationTitle("背单词")
        }
    }

    // MARK: - 顶部统计与词库

    private var statsSection: some View {
        HStack(spacing: 10) {
            statBox(title: "词库总数", value: "\(wordStore.sourceWords.count)")
            statBox(title: "已学单词", value: "\(wordStore.learnedCount)")
            statBox(title: "今日待复习", value: "\(wordStore.dueCount)")
            statBox(title: "已掌握", value: "\(wordStore.masteredCount)")
        }
    }

    private func statBox(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title3.bold())
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    private var librarySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if wordStore.isLibraryDownloaded {
                Label("完整词库已下载：共 \(wordStore.words.count) 个单词，已缓存到手机，离线也能背。", systemImage: "checkmark.circle.fill")
                    .foregroundColor(.green)
                    .font(.subheadline)
            } else {
                Label("还没下载完整词库。现在可以先背内置的 \(StarterWords.all.count) 个起步词；联网下载后有约 13,633 个单词可背。", systemImage: "arrow.down.circle")
                    .font(.subheadline)
            }
            if wordStore.isDownloading {
                if let fraction = wordStore.downloadFraction {
                    ProgressView(value: fraction) {
                        Text("正在下载词库… \(Int(fraction * 100))%")
                            .font(.subheadline)
                    }
                } else {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在下载词库…")
                            .font(.subheadline)
                    }
                }
            }
            if !wordStore.statusMessage.isEmpty {
                Text(wordStore.statusMessage)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Button {
                wordStore.downloadLibrary()
            } label: {
                Label(wordStore.isLibraryDownloaded ? "更新词库" : "一键下载完整词库（约13,633词）",
                      systemImage: "arrow.down.to.line")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(wordStore.isDownloading)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(14)
    }

    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("每日新词")
                    .font(.subheadline.bold())
                Spacer()
                Picker("每日新词", selection: $wordStore.dailyNewCount) {
                    Text("10个").tag(10)
                    Text("20个").tag(20)
                    Text("30个").tag(30)
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
            }
            HStack {
                Text("学习范围")
                    .font(.subheadline.bold())
                Spacer()
                Picker("学习范围", selection: $wordStore.filter) {
                    ForEach(WordFilter.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.menu)
            }
            Text("默认从最常用的5星、4星词开始背；也可以按中考、高考、四级等范围筛选。复习到期的词会优先出现，认识的词间隔拉长（1/3/7/15/30天），不认识的明天再来。")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    // MARK: - 学习会话

    @ViewBuilder
    private var sessionSection: some View {
        if finished {
            VStack(spacing: 14) {
                Image(systemName: "party.popper.fill")
                    .font(.system(size: 40))
                    .foregroundColor(.orange)
                Text("今天的单词学完了！")
                    .font(.title3.bold())
                Text("已学 \(wordStore.learnedCount) 个单词，已掌握 \(wordStore.masteredCount) 个，连续打卡 \(store.streak) 天。")
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
                Button("再来一轮") { startSession() }
                    .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        } else if !started {
            VStack(spacing: 12) {
                Text("今日待复习 \(wordStore.dueCount) 个，新词最多 \(wordStore.dailyNewCount) 个。")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                Button {
                    startSession()
                } label: {
                    Text("开始背单词")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
            }
        } else if let word = current {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("今日已背 \(index) / \(queue.count) 个")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    ProgressView(value: Double(index), total: Double(max(queue.count, 1)))
                        .tint(.brandTeal)
                }
                switch mode {
                case .card: cardBody(word)
                case .quiz: quizBody(word)
                case .spelling: spellingBody(word)
                }
            }
        } else {
            Text("这个范围里暂时没有可学的词，换个学习范围试试。")
                .foregroundColor(.secondary)
        }
    }

    private func starText(_ stars: Int) -> String {
        String(repeating: "★", count: max(0, min(5, stars)))
            + String(repeating: "☆", count: max(0, 5 - min(5, stars)))
    }

    private func wordHeader(_ word: VocabWord, showTranslation: Bool) -> some View {
        VStack(spacing: 10) {
            Text(word.word)
                .font(.system(size: 46, weight: .bold))
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                if !word.phonetic.isEmpty {
                    Text("/\(word.phonetic)/")
                        .foregroundColor(.secondary)
                }
                Text(starText(word.stars))
                    .foregroundColor(.orange)
                    .font(.subheadline)
            }
            if showTranslation {
                Text(word.translation)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                Speech.shared.speak(word.word)
            } label: {
                Label("听发音", systemImage: "speaker.wave.2.fill")
                    .font(.headline)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }

    private func cardBody(_ word: VocabWord) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            wordHeader(word, showTranslation: true)
            HStack(spacing: 12) {
                Button {
                    answer(word, known: false)
                } label: {
                    Text("记不住")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.bordered)

                Button {
                    answer(word, known: true)
                } label: {
                    Text("认识")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private func quizBody(_ word: VocabWord) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            wordHeader(word, showTranslation: false)
            Text("这个单词是什么意思？")
                .font(.subheadline)
                .foregroundColor(.secondary)
            ForEach(quizOptions, id: \.self) { option in
                Button {
                    selectOption(option, for: word)
                } label: {
                    HStack {
                        Text(option)
                            .font(.system(size: 18))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        if selectedOption != nil && option == word.translation {
                            Image(systemName: "checkmark.circle.fill")
                        } else if selectedOption == option && option != word.translation {
                            Image(systemName: "xmark.circle.fill")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(quizBackground(option: option, word: word))
                    .cornerRadius(12)
                }
                .foregroundColor(quizForeground(option: option, word: word))
                .disabled(selectedOption != nil)
            }
            if selectedOption != nil {
                if selectedOption == word.translation {
                    Text("答对了！")
                        .font(.headline)
                        .foregroundColor(.green)
                } else {
                    Text("答错了，正确答案是绿色那个：\(word.translation)")
                        .font(.subheadline)
                        .foregroundColor(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button {
                    advance()
                } label: {
                    Text(index + 1 >= queue.count ? "完成" : "下一个")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .onAppear { prepareQuizOptions(for: word) }
    }

    private func quizBackground(option: String, word: VocabWord) -> Color {
        guard selectedOption != nil else { return Color(.secondarySystemBackground) }
        if option == word.translation { return Color.green.opacity(0.18) }
        if option == selectedOption { return Color.red.opacity(0.18) }
        return Color(.secondarySystemBackground)
    }

    private func quizForeground(option: String, word: VocabWord) -> Color {
        guard selectedOption != nil else { return .primary }
        if option == word.translation { return .green }
        if option == selectedOption { return .red }
        return .secondary
    }

    private func spellingBody(_ word: VocabWord) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(word.translation)
                .font(.system(size: 29, weight: .bold))
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            Text("把这个意思的英文单词填出来：")
                .font(.subheadline)
                .foregroundColor(.secondary)

            // 无背景色：单词直接写在页面底色上，只保留底部横线。
            VStack(spacing: 0) {
                    WordField(
                        text: $spellingText,
                        state: spellingState,
                        isFocused: spellingFocused,
                        onBegin: {
                            spellingFocused = true
                            if spellingState == .wrong { spellingState = .pending }
                        },
                        onCommit: { judgeSpelling(word) },
                        onDeleteBackward: {}
                    )
                    .padding(.horizontal, 8)
                RoundedRectangle(cornerRadius: 2)
                        .fill(spellingState == .correct ? Color.green
                              : spellingState == .wrong ? Color.red
                              : spellingFocused ? Color.brandTeal : Color(.separator))
                    .frame(height: 3)
                    .padding(.horizontal, 4)
                    .padding(.bottom, 8)
            }
            .frame(height: 64)

            if spellingState == .correct {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text("拼对了，整个单词都变绿了！")
                        .font(.headline)
                        .foregroundColor(.green)
                }
            } else if spellingState == .wrong {
                Text("拼错了，整个单词变红了，点进去重新打。")
                    .font(.subheadline)
                    .foregroundColor(.red)
            }
            if spellingHintShown {
                Text("提示：首字母是 \(word.word.prefix(1))，一共 \(word.word.count) 个字母。")
                    .font(.subheadline)
                    .foregroundColor(.orange)
            }

            HStack(spacing: 12) {
                Button {
                    Speech.shared.speak(word.word)
                } label: {
                    Label("听发音", systemImage: "speaker.wave.2.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    spellingHintShown = true
                } label: {
                    Label("提示首字母", systemImage: "lightbulb.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(spellingState == .correct)
            }

            if spellingState == .correct {
                Button {
                    advance()
                } label: {
                    Text(index + 1 >= queue.count ? "完成" : "下一个")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button {
                    judgeSpelling(word)
                } label: {
                    Text("检查")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    // MARK: - 会话逻辑

    private func startSession() {
        queue = wordStore.buildQueue()
        index = 0
        requeueCounts = [:]
        finished = queue.isEmpty
        started = true
        resetCurrentState()
        if let word = current, mode == .quiz {
            prepareQuizOptions(for: word)
        }
    }

    private func resetCurrentState() {
        selectedOption = nil
        quizOptions = []
        spellingText = ""
        spellingState = .pending
        spellingHintShown = false
        recordedCurrent = false
        spellingFocused = mode == .spelling && started && !finished
        if let word = current, mode == .quiz {
            prepareQuizOptions(for: word)
        }
    }

    private func answer(_ word: VocabWord, known: Bool) {
        if !recordedCurrent {
            recordedCurrent = true
            wordStore.record(word, known: known)
            store.recordCheckin()
            if !known { requeue(word) }
        }
        advance()
    }

    private func selectOption(_ option: String, for word: VocabWord) {
        guard selectedOption == nil else { return }
        selectedOption = option
        if !recordedCurrent {
            recordedCurrent = true
            let known = option == word.translation
            wordStore.record(word, known: known)
            store.recordCheckin()
            if !known { requeue(word) }
        }
    }

    private func judgeSpelling(_ word: VocabWord) {
        let answer = spellingText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !answer.isEmpty else { return }
        if answer == word.word.lowercased() {
            spellingState = .correct
            spellingFocused = false
            if !recordedCurrent {
                recordedCurrent = true
                let known = !spellingHintShown
                wordStore.record(word, known: known)
                store.recordCheckin()
                if !known { requeue(word) }
            }
            Speech.shared.speak(word.word)
        } else {
            spellingState = .wrong
            if !recordedCurrent {
                recordedCurrent = true
                wordStore.record(word, known: false)
                store.recordCheckin()
                requeue(word)
            }
        }
    }

    /// 不认识的词在本轮稍后再出现一次（最多重排2次），加深印象。
    private func requeue(_ word: VocabWord) {
        let count = requeueCounts[word.id] ?? 0
        guard count < 2 else { return }
        requeueCounts[word.id] = count + 1
        queue.append(word)
    }

    private func advance() {
        if index + 1 >= queue.count {
            finished = true
            spellingFocused = false
        } else {
            index += 1
            resetCurrentState()
        }
    }

    private func prepareQuizOptions(for word: VocabWord) {
        guard quizOptions.isEmpty || !quizOptions.contains(word.translation) else { return }
        var pool = wordStore.filteredPool.map { $0.translation }
        if pool.count < 8 {
            pool += wordStore.sourceWords.map { $0.translation }
        }
        var distractors: [String] = []
        for candidate in pool.shuffled() where candidate != word.translation && !distractors.contains(candidate) {
            distractors.append(candidate)
            if distractors.count == 3 { break }
        }
        quizOptions = (distractors + [word.translation]).shuffled()
    }
}

/// 数据来源与许可说明（关于）。
struct AboutDataSources: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("关于与数据来源")
                .font(.headline)
            Text("• 单词库：cd155/collins-vocabulary（数据来自 ECDICT），MIT 许可。首次使用联网下载到手机，之后离线可用。")
            Text("• 在线句子：Tatoeba 社区句子，CC BY 2.0 FR 许可，练习时会标注来源与作者；拉取后缓存在手机，离线可练。")
            Text("• 在线查词：dictionaryapi.dev 免费在线词典。")
            Text("• 内置课程与起步词表随 app 提供，完全离线可用。学习进度只保存在你手机上，没有账号和云同步。")
        }
        .font(.caption)
        .foregroundColor(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
