import Foundation
import Combine
import AVFoundation

struct SentenceItem: Identifiable, Hashable, Codable {
    let id: String
    let zh: String
    let en: String
    var sourceName: String? = nil
    var sourceAuthor: String? = nil

    var words: [String] {
        en.split(separator: " ").map { token in
            String(token).trimmingCharacters(in: CharacterSet(charactersIn: ".,?!"))
        }
    }

    var endPunctuation: String {
        guard let last = en.last, ".?!".contains(last) else { return "" }
        return String(last)
    }
}

struct Lesson: Identifiable, Hashable {
    let id: Int
    let title: String
    let scene: String
    let sentences: [SentenceItem]
}

enum StudyMode: String, CaseIterable, Identifiable {
    case light = "轻量"
    case full = "完整"
    var id: String { rawValue }
    var sentenceLimit: Int { self == .light ? 4 : Int.max }
}

final class Store: ObservableObject {
    @Published var completedLessons: Set<Int> {
        didSet { save(Array(completedLessons), key: "completedLessons") }
    }
    @Published var wrongIDs: [String] {
        didSet { save(wrongIDs, key: "wrongIDs") }
    }
    @Published var checkinDays: [String] {
        didSet { save(checkinDays, key: "checkinDays") }
    }
    @Published var mode: StudyMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "studyMode") }
    }
    /// 在线拉取后缓存的句子（Tatoeba），持久化后离线可练。
    @Published var onlineSentences: [SentenceItem] {
        didSet {
            if let data = try? JSONEncoder().encode(onlineSentences) {
                defaults.set(data, forKey: "onlineSentences")
            }
        }
    }

    private let defaults = UserDefaults.standard

    init() {
        completedLessons = Set(defaults.array(forKey: "completedLessons") as? [Int] ?? [])
        wrongIDs = defaults.stringArray(forKey: "wrongIDs") ?? []
        checkinDays = defaults.stringArray(forKey: "checkinDays") ?? []
        mode = StudyMode(rawValue: defaults.string(forKey: "studyMode") ?? "") ?? .full
        if let data = defaults.data(forKey: "onlineSentences"),
           let cached = try? JSONDecoder().decode([SentenceItem].self, from: data) {
            onlineSentences = cached
        } else {
            onlineSentences = []
        }
    }

    private func save<T>(_ value: T, key: String) {
        defaults.set(value, forKey: key)
    }

    var nextLesson: Lesson {
        CourseData.lessons.first(where: { !completedLessons.contains($0.id) }) ?? CourseData.lessons[0]
    }

    var wrongSentences: [SentenceItem] {
        wrongIDs.compactMap { id in
            CourseData.allSentences.first(where: { $0.id == id })
                ?? onlineSentences.first(where: { $0.id == id })
        }
    }

    /// 把在线拉到的新句子并入缓存池（按 id 去重，最多保留 500 句）。返回新增句数。
    @discardableResult
    func mergeOnlineSentences(_ newOnes: [SentenceItem]) -> Int {
        let existing = Set(onlineSentences.map { $0.id })
        let fresh = newOnes.filter { !existing.contains($0.id) }
        if !fresh.isEmpty {
            onlineSentences = Array((fresh + onlineSentences).prefix(500))
        }
        return fresh.count
    }

    /// 连续打卡天数：从今天（今天还没打卡则从昨天）往前数连续的天数。
    var streak: Int {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let days = Set(checkinDays)
        var cursor = Date()
        if !days.contains(formatter.string(from: cursor)) {
            guard let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: cursor) else { return 0 }
            cursor = yesterday
        }
        var count = 0
        while days.contains(formatter.string(from: cursor)) {
            count += 1
            guard let prev = Calendar.current.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }
        return count
    }

    func recordCheckin() {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let today = formatter.string(from: Date())
        if !checkinDays.contains(today) {
            checkinDays.append(today)
        }
    }

    func completeLesson(_ lesson: Lesson) {
        completedLessons.insert(lesson.id)
        recordCheckin()
    }

    func addWrong(_ sentence: SentenceItem) {
        if !wrongIDs.contains(sentence.id) {
            wrongIDs.append(sentence.id)
        }
    }

    func removeWrong(_ sentence: SentenceItem) {
        wrongIDs.removeAll { $0 == sentence.id }
    }
}

final class Speech {
    static let shared = Speech()
    private let synthesizer = AVSpeechSynthesizer()

    func speak(_ text: String, slow: Bool = false) {
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = slow ? 0.32 : 0.48
        synthesizer.speak(utterance)
    }
}
