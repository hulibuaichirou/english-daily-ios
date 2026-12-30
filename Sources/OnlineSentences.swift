import Foundation
import SwiftUI

/// Tatoeba API v1 响应（已实测形状）。
struct TatoebaResponse: Decodable {
    let data: [Item]
    let paging: Paging?

    struct Item: Decodable {
        let id: Int
        let text: String
        let lang: String?
        let license: String?
        let owner: String?
        let translations: [Translation]?
    }

    struct Translation: Decodable {
        let id: Int?
        let text: String
        let lang: String?
        let license: String?
        let owner: String?
        let isDirect: Bool?

        enum CodingKeys: String, CodingKey {
            case id, text, lang, license, owner
            case isDirect = "is_direct"
        }
    }

    struct Paging: Decodable {
        let next: String?

        enum CodingKeys: String, CodingKey { case next }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            if let text = try? c.decode(String.self, forKey: .next) {
                next = text
            } else if let number = try? c.decode(Int.self, forKey: .next) {
                next = String(number)
            } else {
                next = nil
            }
        }
    }
}

/// 在线句子：联网从 Tatoeba 拉中英对照句，过滤后进本地缓存池，离线可练。
/// 句子为 CC BY 2.0 FR 许可，练习时标注来源与作者。
final class OnlineSentenceService {
    static let shared = OnlineSentenceService()

    /// 日常主题关键词，轮换查询保证句子贴近生活。
    private let topics = [
        "home", "food", "work", "weather", "family", "time", "money",
        "travel", "health", "school", "friend", "day", "morning",
        "water", "car", "phone", "happy", "love", "help", "eat",
    ]
    private var topicIndex: Int {
        get { UserDefaults.standard.integer(forKey: "tatoebaTopicIndex") }
        set { UserDefaults.standard.set(newValue, forKey: "tatoebaTopicIndex") }
    }
    private var nextCursor: String? {
        get { UserDefaults.standard.string(forKey: "tatoebaNextCursor") }
        set { UserDefaults.standard.set(newValue, forKey: "tatoebaNextCursor") }
    }

    /// 拉一批新句子。成功返回过滤后的句子（可能为空），失败抛出错误。
    func fetchBatch() async throws -> [SentenceItem] {
        let topic = topics[topicIndex % topics.count]
        topicIndex += 1

        var urlString: String
        if let cursor = nextCursor, cursor.hasPrefix("http") {
            urlString = cursor
        } else {
            let query = topic.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? topic
            urlString = "https://api.tatoeba.org/v1/sentences?lang=eng&q=\(query)&sort=relevance&limit=50&showtrans=matching&trans:lang=cmn"
        }
        guard let url = URL(string: urlString) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.setValue("EnglishDaily/2.1.2 (personal learning app)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw URLError(.badServerResponse)
        }
        let decoded = try JSONDecoder().decode(TatoebaResponse.self, from: data)
        nextCursor = decoded.paging?.next
        return Self.filter(decoded.data)
    }

    /// 客户端过滤：英文3-9个词、有中文翻译、排除链接与奇怪符号。
    static func filter(_ items: [TatoebaResponse.Item]) -> [SentenceItem] {
        var seen = Set<String>()
        var result: [SentenceItem] = []
        for item in items {
            let english = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let words = english.split(separator: " ")
            guard words.count >= 3, words.count <= 9 else { continue }
            let lowered = english.lowercased()
            guard !lowered.contains("http"), !lowered.contains("www.") else { continue }
            guard english.allSatisfy({ $0.isLetter || $0 == " " || $0 == "'" || $0 == "-" || ".,?!".contains($0) }) else { continue }
            guard let chinese = item.translations?
                .first(where: { ($0.lang ?? "cmn") == "cmn" && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty })?
                .text.trimmingCharacters(in: .whitespacesAndNewlines),
                  !chinese.isEmpty else { continue }
            guard !seen.contains(lowered) else { continue }
            seen.insert(lowered)
            result.append(SentenceItem(
                id: "T-\(item.id)",
                zh: chinese,
                en: english,
                sourceName: "Tatoeba",
                sourceAuthor: item.owner
            ))
        }
        return result
    }
}

struct OnlineSentencesView: View {
    @EnvironmentObject var store: Store
    @State private var isLoading = false
    @State private var message = ""
    @State private var practiceSet: [SentenceItem] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("在线句子")
                    .font(.title3.bold())
                Text("联网从 Tatoeba 句子库拉日常中英对照句（CC BY 2.0 FR，标注作者），拉到的句子缓存在手机里，之后离线也能练。点「换一批」继续拉新主题的句子，不断补充新句。")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    VStack(spacing: 2) {
                        Text("\(store.onlineSentences.count)")
                            .font(.title3.bold())
                        Text("缓存池句子")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(12)

                    VStack(spacing: 2) {
                        Text("\(CourseData.allSentences.count)")
                            .font(.title3.bold())
                        Text("内置课程句")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(12)
                }

                Button {
                    fetchMore()
                } label: {
                    if isLoading {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("正在联网拉取…")
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    } else {
                        Label(store.onlineSentences.isEmpty ? "联网拉取在线句子" : "换一批，拉新句子",
                              systemImage: "arrow.triangle.2.circlepath")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isLoading)

                if !message.isEmpty {
                    Text(message)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !store.onlineSentences.isEmpty {
                    NavigationLink {
                        PracticeView(
                            title: "在线句子练习",
                            sentences: practiceSet.isEmpty ? Array(store.onlineSentences.shuffled().prefix(10)) : practiceSet
                        )
                        .id("online-practice-\(store.onlineSentences.count)")
                    } label: {
                        Label("开始练缓存池里的句子（随机10句）", systemImage: "pencil.circle.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.bordered)
                    .simultaneousGesture(TapGesture().onEnded {
                        practiceSet = Array(store.onlineSentences.shuffled().prefix(10))
                    })

                    Text("缓存池预览")
                        .font(.headline)
                    ForEach(Array(store.onlineSentences.prefix(10))) { sentence in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(sentence.zh)
                            Text(sentence.en)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                            Text(sourceLine(sentence))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 4)
                        Divider()
                    }
                }

                AboutDataSources()
            }
            .padding(20)
        }
        .navigationTitle("在线句子")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func sourceLine(_ sentence: SentenceItem) -> String {
        if let author = sentence.sourceAuthor, !author.isEmpty {
            return "来源：Tatoeba · 作者 \(author) · CC BY 2.0 FR"
        }
        return "来源：Tatoeba · CC BY 2.0 FR"
    }

    private func fetchMore() {
        guard !isLoading else { return }
        isLoading = true
        message = ""
        Task {
            do {
                let batch = try await OnlineSentenceService.shared.fetchBatch()
                await MainActor.run {
                    isLoading = false
                    if batch.isEmpty {
                        message = "这一批没有合适的句子，再点一次换个主题拉。"
                    } else {
                        let added = store.mergeOnlineSentences(batch)
                        store.recordCheckin()
                        message = added > 0
                            ? "拉到 \(batch.count) 句，其中 \(added) 句是新的，已加入缓存池。缓存池共 \(store.onlineSentences.count) 句。"
                            : "拉到的 \(batch.count) 句都已经在缓存池里了，再点一次换一批。"
                    }
                }
            } catch {
                await MainActor.run {
                    isLoading = false
                    message = "联网拉取失败，请检查网络后再试。缓存池里已有的 \(store.onlineSentences.count) 句离线也能练。"
                }
            }
        }
    }
}
