import SwiftUI

struct DictionaryEntry: Decodable {
    let word: String
    let phonetic: String?
    let phonetics: [Phonetic]?
    let meanings: [Meaning]

    struct Phonetic: Decodable {
        let text: String?
    }

    struct Meaning: Decodable {
        let partOfSpeech: String
        let definitions: [Definition]
    }

    struct Definition: Decodable {
        let definition: String
        let example: String?
    }

    var displayPhonetic: String? {
        if let phonetic = phonetic, !phonetic.isEmpty { return phonetic }
        return phonetics?.compactMap { $0.text }.first(where: { !$0.isEmpty })
    }
}

struct DictionaryView: View {
    /// 从「设置」页推入时为 true，不再套一层 NavigationStack。
    var embedded: Bool = false
    @State private var query = ""
    @State private var entry: DictionaryEntry? = nil
    @State private var message = "输入一个英文单词，联网查音标和释义。课程本身不用联网，离线也能练。"
    @State private var isLoading = false

    var body: some View {
        if embedded {
            content
        } else {
            NavigationStack { content }
        }
    }

    private var content: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 10) {
                        TextField("输入英文单词，如 hello", text: $query)
                            .font(.system(size: 20, weight: .semibold))
                            .textFieldStyle(.roundedBorder)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                            .submitLabel(.search)
                            .onSubmit { search() }
                        Button("查词") { search() }
                            .buttonStyle(.borderedProminent)
                            .disabled(isLoading || query.trimmingCharacters(in: .whitespaces).isEmpty)
                    }

                    if isLoading {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("正在联网查询…")
                                .foregroundColor(.secondary)
                        }
                    }

                    if let entry = entry {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(entry.word)
                                    .font(.largeTitle.bold())
                                if let phonetic = entry.displayPhonetic {
                                    Text(phonetic)
                                        .font(.title3)
                                        .foregroundColor(.secondary)
                                }
                                Button {
                                    Speech.shared.speak(entry.word)
                                } label: {
                                    Image(systemName: "speaker.wave.2.fill")
                                }
                            }
                            ForEach(Array(entry.meanings.enumerated()), id: \.offset) { _, meaning in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(meaning.partOfSpeech)
                                        .font(.headline)
                                        .foregroundColor(.accentColor)
                                    ForEach(Array(meaning.definitions.prefix(3).enumerated()), id: \.offset) { _, definition in
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("• \(definition.definition)")
                                            if let example = definition.example, !example.isEmpty {
                                                Text("例：\(example)")
                                                    .font(.subheadline)
                                                    .foregroundColor(.secondary)
                                            }
                                        }
                                    }
                                }
                            }
                            Text("释义来自免费在线词典 dictionaryapi.dev，为英文释义。")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    } else if !isLoading {
                        Text(message)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(20)
            }
            .navigationTitle("在线查词")
            .navigationBarTitleDisplayMode(.inline)
    }

    private func search() {
        let word = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !word.isEmpty else { return }
        guard let encoded = word.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://api.dictionaryapi.dev/api/v2/entries/en/\(encoded)") else {
            message = "这个单词格式不对，换一个试试。"
            entry = nil
            return
        }
        isLoading = true
        entry = nil
        Task {
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                await MainActor.run {
                    isLoading = false
                    if status == 404 {
                        message = "没查到「\(word)」，检查一下拼写，或者换一个单词试试。"
                    } else if status != 200 {
                        message = "查询失败（状态码 \(status)），稍后再试。"
                    } else if let entries = try? JSONDecoder().decode([DictionaryEntry].self, from: data),
                              let first = entries.first {
                        entry = first
                    } else {
                        message = "查到了但没读懂返回内容，换一个单词试试。"
                    }
                }
            } catch {
                await MainActor.run {
                    isLoading = false
                    message = "联网失败，请检查网络后再试。课程练习不受影响，离线也能用。"
                }
            }
        }
    }
}
