import Foundation
import Combine

/// 词库中的一个单词。字段来自 cd155/collins-vocabulary（数据来自 ECDICT，MIT 许可）。
struct VocabWord: Identifiable, Hashable, Codable {
    var word: String
    var stars: Int          // 1-5，5 最常用
    var phonetic: String
    var translation: String
    var tags: [String]      // zk 中考 / gk 高考 / cet4 / cet6 / ky 考研 / toefl / ielts / gre
    var bnc: Int
    var frq: Int

    var id: String { word.lowercased() }

    enum CodingKeys: String, CodingKey {
        case word, stars, phonetic, translation, tags, bnc, frq
    }

    init(word: String, stars: Int, phonetic: String, translation: String,
         tags: [String] = [], bnc: Int = 0, frq: Int = 0) {
        self.word = word
        self.stars = stars
        self.phonetic = phonetic
        self.translation = translation
        self.tags = tags
        self.bnc = bnc
        self.frq = frq
    }

    /// 容错解析：字段可能缺失，数字可能是字符串或空，tags 可能是数组或空格分隔字符串。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        word = (try? c.decode(String.self, forKey: .word)) ?? ""
        stars = Self.flexibleInt(c, .stars)
        phonetic = (try? c.decode(String.self, forKey: .phonetic)) ?? ""
        translation = (try? c.decode(String.self, forKey: .translation)) ?? ""
        if let list = try? c.decode([String].self, forKey: .tags) {
            tags = list
        } else if let text = try? c.decode(String.self, forKey: .tags) {
            tags = text.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
        } else {
            tags = []
        }
        bnc = Self.flexibleInt(c, .bnc)
        frq = Self.flexibleInt(c, .frq)
    }

    private static func flexibleInt(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int {
        if let value = try? c.decode(Int.self, forKey: key) { return value }
        if let value = try? c.decode(Double.self, forKey: key) { return Int(value) }
        if let text = try? c.decode(String.self, forKey: key) {
            return Int(text.trimmingCharacters(in: .whitespaces)) ?? 0
        }
        return 0
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(word, forKey: .word)
        try c.encode(stars, forKey: .stars)
        try c.encode(phonetic, forKey: .phonetic)
        try c.encode(translation, forKey: .translation)
        try c.encode(tags, forKey: .tags)
        try c.encode(bnc, forKey: .bnc)
        try c.encode(frq, forKey: .frq)
    }
}

struct WordProgress: Codable {
    var level: Int = 0              // 0 新词，1-5 复习等级，>=4 视为已掌握
    var dueDate: Date = Date()
    var firstSeen: Date? = nil
    var correctCount: Int = 0
    var wrongCount: Int = 0
}

enum WordFilter: String, CaseIterable, Identifiable {
    case common = "常用词（5星+4星）"
    case star5 = "5星最常用"
    case star4 = "4星"
    case star3 = "3星"
    case star2 = "2星"
    case star1 = "1星"
    case zk = "中考"
    case gk = "高考"
    case cet4 = "大学四级"
    case cet6 = "大学六级"
    case ky = "考研"
    case toefl = "托福"
    case ielts = "雅思"

    var id: String { rawValue }

    func matches(_ word: VocabWord) -> Bool {
        switch self {
        case .common: return word.stars >= 4
        case .star5: return word.stars == 5
        case .star4: return word.stars == 4
        case .star3: return word.stars == 3
        case .star2: return word.stars == 2
        case .star1: return word.stars == 1
        case .zk: return word.tags.contains("zk")
        case .gk: return word.tags.contains("gk")
        case .cet4: return word.tags.contains("cet4")
        case .cet6: return word.tags.contains("cet6")
        case .ky: return word.tags.contains("ky")
        case .toefl: return word.tags.contains("toefl")
        case .ielts: return word.tags.contains("ielts")
        }
    }
}

final class WordStore: NSObject, ObservableObject {
    @Published var words: [VocabWord] = []          // 已下载的完整词库（空 = 还没下载）
    @Published var isDownloading = false
    @Published var isLoadingCache = false           // 启动时正在读本地缓存词库（自动同步要等它读完再判断）
    @Published var downloadFraction: Double? = nil  // 0-1，未知总量时为 nil
    @Published var statusMessage = ""
    @Published var dailyNewCount: Int {
        didSet { UserDefaults.standard.set(dailyNewCount, forKey: "dailyNewCount") }
    }
    @Published var filter: WordFilter {
        didSet { UserDefaults.standard.set(filter.rawValue, forKey: "wordFilter") }
    }
    @Published var progress: [String: WordProgress] {
        didSet {
            if let data = try? JSONEncoder().encode(progress) {
                UserDefaults.standard.set(data, forKey: "wordProgress")
            }
        }
    }

    private var usingPrimaryURL = true
    /// 下载结束回调（自动同步用）：true=下载成功，false=两个地址都失败。只调用一次。
    private var downloadCompletion: ((Bool) -> Void)?
    private lazy var session: URLSession = URLSession(configuration: .default, delegate: self, delegateQueue: nil)

    private static let primaryURL = "https://cdn.jsdelivr.net/gh/cd155/collins-vocabulary@master/lists/collins.json"
    private static let fallbackURL = "https://raw.githubusercontent.com/cd155/collins-vocabulary/master/lists/collins.json"

    override init() {
        let defaults = UserDefaults.standard
        let savedDaily = defaults.integer(forKey: "dailyNewCount")
        dailyNewCount = [10, 20, 30].contains(savedDaily) ? savedDaily : 20
        filter = WordFilter(rawValue: defaults.string(forKey: "wordFilter") ?? "") ?? .common
        if let data = defaults.data(forKey: "wordProgress"),
           let saved = try? JSONDecoder().decode([String: WordProgress].self, from: data) {
            progress = saved
        } else {
            progress = [:]
        }
        super.init()
        loadCachedLibrary()
    }

    // MARK: - 词库下载与缓存

    private var cacheFileURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("collins.json")
    }

    var isLibraryDownloaded: Bool { !words.isEmpty }

    /// 当前可用词表：下载了完整词库就用完整的，没下载先用内置起步词表。
    var sourceWords: [VocabWord] {
        words.isEmpty ? StarterWords.all : words
    }

    func downloadLibrary(completion: ((Bool) -> Void)? = nil) {
        guard !isDownloading else {
            completion?(isLibraryDownloaded)
            return
        }
        downloadCompletion = completion
        usingPrimaryURL = true
        startDownload(urlString: Self.primaryURL)
    }

    private func finishDownload(success: Bool) {
        let completion = downloadCompletion
        downloadCompletion = nil
        completion?(success)
    }

    private func startDownload(urlString: String) {
        guard let url = URL(string: urlString) else { return }
        DispatchQueue.main.async {
            self.isDownloading = true
            self.downloadFraction = nil
            self.statusMessage = "正在下载词库（约 13,633 个单词）…"
        }
        session.downloadTask(with: url).resume()
    }

    private func loadCachedLibrary() {
        let url = cacheFileURL
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        isLoadingCache = true
        DispatchQueue.global(qos: .userInitiated).async {
            let parsed = (try? Data(contentsOf: url)).flatMap { Self.parseLibrary($0) }
            DispatchQueue.main.async {
                self.isLoadingCache = false
                guard let parsed = parsed else { return }
                self.words = parsed
                self.statusMessage = "词库已缓存，共 \(parsed.count) 个单词，离线可用。"
            }
        }
    }

    /// 解析词库 JSON，兼容三种形状：顶层数组、{"words":[...]}、以单词为键的对象。
    static func parseLibrary(_ data: Data) -> [VocabWord]? {
        let decoder = JSONDecoder()
        var list: [VocabWord]? = nil
        if let array = try? decoder.decode([VocabWord].self, from: data) {
            list = array
        } else if let wrapper = try? decoder.decode([String: [VocabWord]].self, from: data),
                  let inner = wrapper["words"] ?? wrapper.values.first {
            list = inner
        } else if let dict = try? decoder.decode([String: VocabWord].self, from: data) {
            list = dict.map { key, value in
                var word = value
                if word.word.isEmpty { word.word = key }
                return word
            }
        }
        guard let raw = list else { return nil }
        // 清洗 + 按小写单词去重（保留星级高的）
        var best: [String: VocabWord] = [:]
        for word in raw {
            let trimmed = word.word.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !word.translation.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            guard trimmed.allSatisfy({ $0.isLetter || $0 == "-" || $0 == "'" || $0 == " " }) else { continue }
            var cleaned = word
            cleaned.word = trimmed
            let key = trimmed.lowercased()
            if let existing = best[key], existing.stars >= cleaned.stars { continue }
            best[key] = cleaned
        }
        let result = Array(best.values)
        return result.isEmpty ? nil : result
    }

    // MARK: - 学习队列与统计

    var learnedCount: Int { progress.count }
    var masteredCount: Int { progress.values.filter { $0.level >= 4 }.count }
    var dueCount: Int { progress.values.filter { $0.dueDate <= Date() }.count }

    private var todayNewIntroduced: Int {
        progress.values.filter { entry in
            guard let first = entry.firstSeen else { return false }
            return Calendar.current.isDateInToday(first)
        }.count
    }

    /// 按当前筛选排好序的词池：星级高优先，其次词频排名靠前（frq 越小越常用，0 排最后）。
    var filteredPool: [VocabWord] {
        sourceWords
            .filter { filter.matches($0) }
            .sorted { a, b in
                if a.stars != b.stars { return a.stars > b.stars }
                let fa = a.frq == 0 ? Int.max : a.frq
                let fb = b.frq == 0 ? Int.max : b.frq
                if fa != fb { return fa < fb }
                return a.word.lowercased() < b.word.lowercased()
            }
    }

    /// 今日学习队列：到期复习优先（最多60个），再加今日新词额度。
    func buildQueue() -> [VocabWord] {
        let byKey = Dictionary(sourceWords.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let due = progress
            .filter { $0.value.dueDate <= Date() }
            .sorted { $0.value.dueDate < $1.value.dueDate }
            .compactMap { byKey[$0.key] }
        var queue = Array(due.prefix(60))
        let allowance = max(0, dailyNewCount - todayNewIntroduced)
        if allowance > 0 {
            let queuedIDs = Set(queue.map { $0.id })
            let newWords = filteredPool.filter { progress[$0.id] == nil && !queuedIDs.contains($0.id) }
            queue.append(contentsOf: newWords.prefix(allowance))
        }
        return queue
    }

    /// 记录一次作答。认识→等级+1、间隔拉长（1/3/7/15/30天）；不认识→降一级、明天再来。
    func record(_ word: VocabWord, known: Bool) {
        var entry = progress[word.id] ?? WordProgress()
        if entry.firstSeen == nil { entry.firstSeen = Date() }
        if known {
            entry.correctCount += 1
            entry.level = min(5, entry.level + 1)
            let intervals = [1, 3, 7, 15, 30]
            let days = intervals[entry.level - 1]
            entry.dueDate = Date().addingTimeInterval(Double(days) * 86400)
        } else {
            entry.wrongCount += 1
            entry.level = max(0, entry.level - 1)
            entry.dueDate = Date().addingTimeInterval(86400)
        }
        progress[word.id] = entry
    }
}

extension WordStore: URLSessionDownloadDelegate {
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let fraction = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        DispatchQueue.main.async { self.downloadFraction = fraction }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200, let data = try? Data(contentsOf: location),
              let parsed = Self.parseLibrary(data) else {
            handleDownloadFailure()
            return
        }
        // 缓存到 Documents，下次打开离线可用
        try? data.write(to: cacheFileURL, options: .atomic)
        DispatchQueue.main.async {
            self.words = parsed
            self.isDownloading = false
            self.downloadFraction = nil
            self.statusMessage = "词库下载完成，共 \(parsed.count) 个单词，已缓存，离线也能背。"
            self.finishDownload(success: true)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard error != nil else { return }
        handleDownloadFailure()
    }

    private func handleDownloadFailure() {
        if usingPrimaryURL {
            usingPrimaryURL = false
            DispatchQueue.main.async {
                self.statusMessage = "主地址下载失败，正在换备用地址重试…"
            }
            startDownload(urlString: Self.fallbackURL)
        } else {
            DispatchQueue.main.async {
                self.isDownloading = false
                self.downloadFraction = nil
                self.statusMessage = "词库下载失败，请检查网络后点「重新下载」。没下载也能先背内置起步词表。"
                self.finishDownload(success: false)
            }
        }
    }
}

/// 内置离线起步词表：没下载完整词库、没网时也能先背。
enum StarterWords {
    static let all: [VocabWord] = [
        ("hello", "həˈləʊ", "你好", 5), ("good", "ɡʊd", "好的", 5), ("morning", "ˈmɔːnɪŋ", "早上", 5),
        ("thank", "θæŋk", "感谢", 5), ("please", "pliːz", "请", 5), ("sorry", "ˈsɒri", "对不起", 5),
        ("yes", "jes", "是的", 5), ("no", "nəʊ", "不；没有", 5), ("name", "neɪm", "名字", 5),
        ("friend", "frend", "朋友", 5), ("family", "ˈfæməli", "家人；家庭", 5), ("home", "həʊm", "家", 5),
        ("water", "ˈwɔːtə", "水", 5), ("food", "fuːd", "食物", 5), ("eat", "iːt", "吃", 5),
        ("drink", "drɪŋk", "喝", 5), ("day", "deɪ", "天；日子", 5), ("time", "taɪm", "时间", 5),
        ("today", "təˈdeɪ", "今天", 5), ("tomorrow", "təˈmɒrəʊ", "明天", 5), ("work", "wɜːk", "工作", 5),
        ("school", "skuːl", "学校", 5), ("money", "ˈmʌni", "钱", 5), ("buy", "baɪ", "买", 5),
        ("go", "ɡəʊ", "去；走", 5), ("come", "kʌm", "来", 5), ("see", "siː", "看见", 5),
        ("like", "laɪk", "喜欢", 5), ("love", "lʌv", "爱", 5), ("want", "wɒnt", "想要", 5),
        ("need", "niːd", "需要", 5), ("help", "help", "帮助", 5), ("big", "bɪɡ", "大的", 5),
        ("small", "smɔːl", "小的", 5), ("hot", "hɒt", "热的", 5), ("cold", "kəʊld", "冷的", 5),
        ("happy", "ˈhæpi", "开心的", 5), ("busy", "ˈbɪzi", "忙的", 4), ("tired", "ˈtaɪəd", "累的", 4),
        ("hungry", "ˈhʌŋɡri", "饿的", 4), ("thirsty", "ˈθɜːsti", "渴的", 4), ("weather", "ˈweðə", "天气", 4),
        ("rain", "reɪn", "雨；下雨", 4), ("sunny", "ˈsʌni", "晴朗的", 4), ("phone", "fəʊn", "手机；电话", 5),
        ("car", "kɑː", "汽车", 5), ("bus", "bʌs", "公交车", 4), ("road", "rəʊd", "路", 4),
        ("left", "left", "左边", 4), ("right", "raɪt", "右边；对的", 5), ("where", "weə", "哪里", 5),
        ("what", "wɒt", "什么", 5), ("when", "wen", "什么时候", 5), ("how", "haʊ", "怎样；多少", 5),
        ("much", "mʌtʃ", "许多；多少钱", 5), ("many", "ˈmeni", "许多", 5), ("people", "ˈpiːpl", "人们", 5),
        ("man", "mæn", "男人", 5), ("woman", "ˈwʊmən", "女人", 5), ("child", "tʃaɪld", "孩子", 5),
        ("mother", "ˈmʌðə", "妈妈", 5), ("father", "ˈfɑːðə", "爸爸", 5), ("wife", "waɪf", "妻子", 4),
        ("daughter", "ˈdɔːtə", "女儿", 4), ("rice", "raɪs", "米饭", 4), ("tea", "tiː", "茶", 4),
        ("milk", "mɪlk", "牛奶", 4), ("apple", "ˈæpl", "苹果", 4), ("bread", "bred", "面包", 4),
        ("shop", "ʃɒp", "商店", 4), ("price", "praɪs", "价格", 4), ("cheap", "tʃiːp", "便宜的", 4),
        ("expensive", "ɪkˈspensɪv", "贵的", 4), ("doctor", "ˈdɒktə", "医生", 4), ("hospital", "ˈhɒspɪtl", "医院", 4),
        ("sick", "sɪk", "生病的", 4), ("sleep", "sliːp", "睡觉", 5), ("wake", "weɪk", "醒来", 4),
        ("early", "ˈɜːli", "早的", 4), ("late", "leɪt", "迟到的；晚的", 4), ("week", "wiːk", "星期", 5),
        ("year", "jɪə", "年", 5), ("learn", "lɜːn", "学习", 4), ("speak", "spiːk", "说（语言）", 4),
        ("listen", "ˈlɪsn", "听", 4), ("read", "riːd", "读", 5), ("write", "raɪt", "写", 5),
        ("word", "wɜːd", "单词", 4), ("question", "ˈkwestʃən", "问题", 4), ("answer", "ˈɑːnsə", "回答", 4),
        ("beautiful", "ˈbjuːtɪfl", "漂亮的", 4), ("delicious", "dɪˈlɪʃəs", "好吃的", 3),
        ("careful", "ˈkeəfl", "小心的", 4), ("welcome", "ˈwelkəm", "欢迎", 4),
    ].map { VocabWord(word: $0.0, stars: $0.3, phonetic: $0.1, translation: $0.2) }
}
