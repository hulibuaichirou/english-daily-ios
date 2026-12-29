import SwiftUI
import UIKit

enum WordState {
    case pending, correct, wrong
}

/// 自动换行的流式布局：一词一空，排不下就换行。
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 320
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

final class BackspaceTextField: UITextField {
    var onDeleteBackward: (() -> Void)?
    override func deleteBackward() {
        if text?.isEmpty ?? true {
            onDeleteBackward?()
        } else {
            super.deleteBackward()
        }
    }
}

/// 单个单词的输入框：整个单词的字母按对错变绿/变红。
struct WordField: UIViewRepresentable {
    @Binding var text: String
    var state: WordState
    var isFocused: Bool
    var onBegin: () -> Void
    var onCommit: () -> Void
    var onDeleteBackward: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> BackspaceTextField {
        let field = BackspaceTextField()
        field.delegate = context.coordinator
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.returnKeyType = .next
        field.keyboardType = .asciiCapable
        field.textAlignment = .center
        field.font = UIFont.systemFont(ofSize: 22, weight: .bold)
        field.addTarget(context.coordinator, action: #selector(Coordinator.editingChanged(_:)), for: .editingChanged)
        return field
    }

    func updateUIView(_ field: BackspaceTextField, context: Context) {
        context.coordinator.parent = self
        if field.text != text {
            field.text = text
        }
        switch state {
        case .pending:
            field.textColor = .label
        case .correct:
            field.textColor = UIColor(red: 0.08, green: 0.62, blue: 0.25, alpha: 1)
        case .wrong:
            field.textColor = UIColor(red: 0.85, green: 0.16, blue: 0.16, alpha: 1)
        }
        field.isUserInteractionEnabled = state != .correct
        field.onDeleteBackward = onDeleteBackward
        if isFocused && !field.isFirstResponder {
            DispatchQueue.main.async { field.becomeFirstResponder() }
        } else if !isFocused && state == .correct && field.isFirstResponder {
            field.resignFirstResponder()
        }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: WordField
        init(_ parent: WordField) { self.parent = parent }

        @objc func editingChanged(_ field: UITextField) {
            parent.text = field.text ?? ""
        }

        func textFieldDidBeginEditing(_ field: UITextField) {
            let wasWrong = parent.state == .wrong
            parent.onBegin()
            if wasWrong {
                DispatchQueue.main.async { field.selectAll(nil) }
            }
        }

        func textField(_ field: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
            if string.contains(" ") || string.contains("\n") {
                parent.text = field.text ?? ""
                parent.onCommit()
                return false
            }
            return true
        }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            parent.text = field.text ?? ""
            parent.onCommit()
            return false
        }
    }
}

struct PracticeView: View {
    @EnvironmentObject var store: Store
    let title: String
    let sentences: [SentenceItem]
    var lesson: Lesson? = nil
    var isWrongPractice: Bool = false

    @State private var sentenceIndex = 0
    @State private var inputs: [String] = []
    @State private var states: [WordState] = []
    @State private var focusedIndex: Int? = nil
    @State private var hintUsed = false
    @State private var hadWrong = false
    @State private var hintLevels: [Int: Int] = [:]
    @State private var hintMessage = ""
    @State private var showAnswer = false
    @State private var passedCurrent = false
    @State private var finished = false

    private var sentence: SentenceItem? {
        sentences.indices.contains(sentenceIndex) ? sentences[sentenceIndex] : nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if finished {
                    finishedView
                } else if let sentence = sentence {
                    practiceBody(sentence)
                } else {
                    Text("这里还没有句子。")
                        .foregroundColor(.secondary)
                }
            }
            .padding(20)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { resetSentence() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.title3.bold())
                Spacer()
                if !sentences.isEmpty && !finished {
                    Text("第 \(sentenceIndex + 1) / \(sentences.count) 句")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }
            HStack(spacing: 16) {
                Label("连续打卡 \(store.streak) 天", systemImage: "flame.fill")
                Label("错句 \(store.wrongIDs.count) 句", systemImage: "book.closed.fill")
            }
            .font(.footnote)
            .foregroundColor(.secondary)
        }
    }

    @ViewBuilder
    private func practiceBody(_ sentence: SentenceItem) -> some View {
        // 上方：中文
        Text(sentence.zh)
            .font(.system(size: 34, weight: .bold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)

        if let source = sentence.sourceName {
            Text(sentence.sourceAuthor.map { "来源：\(source) · 作者 \($0) · CC BY 2.0 FR" } ?? "来源：\(source) · CC BY 2.0 FR")
                .font(.caption)
                .foregroundColor(.secondary)
        }

        // 下方：一词一空
        if inputs.count == sentence.words.count {
            FlowLayout(spacing: 8) {
                ForEach(Array(sentence.words.enumerated()), id: \.offset) { index, word in
                    wordBox(index: index, word: word)
                }
                if !sentence.endPunctuation.isEmpty {
                    Text(sentence.endPunctuation)
                        .font(.system(size: 24, weight: .bold))
                        .frame(height: 50)
                }
            }
        }

        if passedCurrent {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.green)
                Text("全对了，这句过关！")
                    .font(.headline)
                    .foregroundColor(.green)
            }
        } else if states.contains(.wrong) {
            Text("红色的词填错了，点进去重新打。")
                .font(.subheadline)
                .foregroundColor(.red)
        } else {
            Text("一个单词一个空，填完按空格跳到下一个。")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }

        if !hintMessage.isEmpty {
            Text(hintMessage)
                .font(.subheadline)
                .foregroundColor(.orange)
        }

        if showAnswer {
            VStack(alignment: .leading, spacing: 4) {
                Text("答案对照")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text(sentence.en)
                    .font(.title3.bold())
                Text(sentence.zh)
                    .foregroundColor(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(12)
        }

        // 操作按钮
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    Speech.shared.speak(sentence.en)
                } label: {
                    Label("听发音", systemImage: "speaker.wave.2.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    Speech.shared.speak(sentence.en, slow: true)
                } label: {
                    Label("慢速听", systemImage: "tortoise.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }

            HStack(spacing: 12) {
                Button {
                    giveHint(sentence)
                } label: {
                    Label("提示", systemImage: "lightbulb.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(passedCurrent)

                Button {
                    if !showAnswer { hintUsed = true }
                    showAnswer.toggle()
                } label: {
                    Label(showAnswer ? "收起答案" : "先看一遍", systemImage: "eye.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }

            if passedCurrent {
                Button {
                    nextSentence()
                } label: {
                    Text(sentenceIndex + 1 >= sentences.count ? "完成" : "下一句")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button {
                    judgeAll(sentence)
                } label: {
                    Text("检查这一句")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private func wordBox(index: Int, word: String) -> some View {
        let width = max(58, CGFloat(word.count) * 15 + 26)
        return VStack(spacing: 2) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(.secondarySystemBackground))
                RoundedRectangle(cornerRadius: 10)
                    .stroke(focusedIndex == index ? Color.accentColor : Color(.separator), lineWidth: focusedIndex == index ? 2 : 1)
                WordField(
                    text: Binding(
                        get: { inputs.indices.contains(index) ? inputs[index] : "" },
                        set: { if inputs.indices.contains(index) { inputs[index] = $0 } }
                    ),
                    state: states.indices.contains(index) ? states[index] : .pending,
                    isFocused: focusedIndex == index,
                    onBegin: {
                        focusedIndex = index
                        if states.indices.contains(index) && states[index] == .wrong {
                            states[index] = .pending
                        }
                    },
                    onCommit: { judge(index: index) },
                    onDeleteBackward: { focusPrevious(before: index) }
                )
                .padding(.horizontal, 4)
            }
            .frame(width: width, height: 50)

            Group {
                if states.indices.contains(index) && states[index] == .correct {
                    Image(systemName: "checkmark")
                        .foregroundColor(.green)
                } else if states.indices.contains(index) && states[index] == .wrong {
                    Image(systemName: "xmark")
                        .foregroundColor(.red)
                } else {
                    Image(systemName: "checkmark")
                        .foregroundColor(.clear)
                }
            }
            .font(.caption.bold())
            .frame(height: 14)
        }
    }

    private var finishedView: some View {
        VStack(spacing: 16) {
            Image(systemName: "party.popper.fill")
                .font(.system(size: 44))
                .foregroundColor(.orange)
            Text(isWrongPractice ? "错句重练完成！" : "这一课学完了！")
                .font(.title2.bold())
            Text("连续打卡 \(store.streak) 天，已完成 \(store.completedLessons.count) / \(CourseData.lessons.count) 课，错句本里还有 \(store.wrongIDs.count) 句。")
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
            Button("再练一遍") {
                sentenceIndex = 0
                finished = false
                resetSentence()
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }

    // MARK: - 判分逻辑

    private func normalize(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".,?!"))
            .lowercased()
    }

    private func judge(index: Int) {
        guard let sentence = sentence,
              inputs.indices.contains(index),
              states.indices.contains(index),
              states[index] != .correct else { return }
        let answer = normalize(inputs[index])
        if answer.isEmpty {
            focusNext(after: index)
            return
        }
        if answer == normalize(sentence.words[index]) {
            states[index] = .correct
            if states.allSatisfy({ $0 == .correct }) {
                passCurrent(sentence)
            } else {
                focusNext(after: index)
            }
        } else {
            states[index] = .wrong
            hadWrong = true
            focusNext(after: index)
        }
    }

    private func judgeAll(_ sentence: SentenceItem) {
        for index in sentence.words.indices where states.indices.contains(index) && states[index] != .correct {
            if normalize(inputs[index]).isEmpty {
                states[index] = .wrong
                hadWrong = true
            } else if normalize(inputs[index]) == normalize(sentence.words[index]) {
                states[index] = .correct
            } else {
                states[index] = .wrong
                hadWrong = true
            }
        }
        if states.allSatisfy({ $0 == .correct }) {
            passCurrent(sentence)
        } else if let firstWrong = states.firstIndex(of: .wrong) {
            focusedIndex = firstWrong
        }
    }

    private func passCurrent(_ sentence: SentenceItem) {
        passedCurrent = true
        focusedIndex = nil
        let clean = !hadWrong && !hintUsed
        if clean {
            if isWrongPractice {
                store.removeWrong(sentence)
            }
        } else if !isWrongPractice {
            store.addWrong(sentence)
        }
        Speech.shared.speak(sentence.en)
    }

    private func giveHint(_ sentence: SentenceItem) {
        guard let index = states.firstIndex(where: { $0 != .correct }) else { return }
        hintUsed = true
        let level = (hintLevels[index] ?? 0) + 1
        hintLevels[index] = level
        let word = sentence.words[index]
        if level == 1 {
            hintMessage = "提示：第 \(index + 1) 个词的首字母是 \(word.prefix(1))，一共 \(word.count) 个字母。"
        } else {
            hintMessage = "提示：第 \(index + 1) 个词是 \(word)。"
        }
        focusedIndex = index
    }

    private func focusNext(after index: Int) {
        guard let sentence = sentence else { return }
        for next in (index + 1)..<sentence.words.count where states[next] != .correct {
            focusedIndex = next
            return
        }
        for next in 0..<index where states[next] != .correct {
            focusedIndex = next
            return
        }
    }

    private func focusPrevious(before index: Int) {
        var prev = index - 1
        while prev >= 0 {
            if states.indices.contains(prev) && states[prev] != .correct {
                focusedIndex = prev
                return
            }
            prev -= 1
        }
    }

    private func nextSentence() {
        if sentenceIndex + 1 >= sentences.count {
            finished = true
            focusedIndex = nil
            if let lesson = lesson {
                store.completeLesson(lesson)
            } else {
                store.recordCheckin()
            }
        } else {
            sentenceIndex += 1
            resetSentence()
        }
    }

    private func resetSentence() {
        guard let sentence = sentence else { return }
        if inputs.count == sentence.words.count && !passedCurrent && states.contains(.correct) {
            return
        }
        inputs = Array(repeating: "", count: sentence.words.count)
        states = Array(repeating: .pending, count: sentence.words.count)
        hintUsed = false
        hadWrong = false
        hintLevels = [:]
        hintMessage = ""
        showAnswer = false
        passedCurrent = false
        focusedIndex = 0
    }
}
