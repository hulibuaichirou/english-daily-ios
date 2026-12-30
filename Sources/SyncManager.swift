import Foundation
import Combine
import Network

/// 在线自动同步：app 自己联网把内容备好，不用用户手动点。
/// - 启动时（以及断网恢复联网时）自动检查：词库没下载就自动下载，
///   在线句子缓存少于 100 句就自动拉几批补上，并记录上次同步时间。
/// - 离线时安静跳过，不弹窗、不报错，界面只显示离线状态。
/// - 同步在后台异步进行，不阻塞首屏练习题。
/// - 首页「立即同步」按钮手动触发同一套同步。
@MainActor
final class SyncManager: ObservableObject {
    /// 当前是否联网（NWPathMonitor 实时监测）。
    @Published var isOnline = false
    /// 是否正在同步。
    @Published var isSyncing = false
    /// 同步状态说明（同步中/完成/失败原因），首页状态卡显示。
    @Published var syncMessage = ""
    /// 上次同步完成时间（持久化，重启后还在）。
    @Published var lastSyncDate: Date? {
        didSet {
            if let date = lastSyncDate {
                UserDefaults.standard.set(date.timeIntervalSince1970, forKey: "lastSyncDate")
            }
        }
    }

    private weak var store: Store?
    private weak var wordStore: WordStore?
    private let monitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "EnglishDaily.NetworkMonitor")
    private var started = false
    private var hasDeterminedPath = false
    private var lastAutoSyncAt: Date? = nil

    /// 在线句子缓存低于这个数就自动补拉。
    private let sentenceCacheTarget = 100
    /// 一次同步最多拉几批在线句子（每批接口返回 50 条，过滤后通常剩一二十句）。
    private let maxSentenceBatches = 4
    /// 自动同步最小间隔，避免网络抖动时反复触发。
    private let autoSyncMinInterval: TimeInterval = 60

    init() {
        let saved = UserDefaults.standard.double(forKey: "lastSyncDate")
        lastSyncDate = saved > 0 ? Date(timeIntervalSince1970: saved) : nil
    }

    func configure(store: Store, wordStore: WordStore) {
        self.store = store
        self.wordStore = wordStore
    }

    /// 启动网络监测。第一次拿到网络状态、以及之后每次从离线恢复联网，都会自动同步一次。
    func start() {
        guard !started else { return }
        started = true
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in
                self?.handlePathUpdate(online: online)
            }
        }
        monitor.start(queue: monitorQueue)
    }

    private func handlePathUpdate(online: Bool) {
        let wasOnline = isOnline
        let isFirstDetermination = !hasDeterminedPath
        hasDeterminedPath = true
        isOnline = online
        guard online else {
            if !isSyncing {
                syncMessage = "现在没网，离线也能练：课程、已下载词库和已缓存句子都可用。联网后会自动同步。"
            }
            return
        }
        // 启动时第一次确认有网，或从离线恢复联网 -> 自动同步（带防抖）
        if isFirstDetermination || !wasOnline {
            autoSync()
        }
    }

    private func autoSync() {
        guard !isSyncing else { return }
        if let last = lastAutoSyncAt, Date().timeIntervalSince(last) < autoSyncMinInterval {
            return
        }
        lastAutoSyncAt = Date()
        Task { await performSync() }
    }

    /// 首页「立即同步」按钮：手动触发同一套同步。
    func syncNow() {
        guard !isSyncing else { return }
        guard isOnline else {
            syncMessage = "现在没网，同步不了。离线也能练，联网后会自动同步。"
            return
        }
        lastAutoSyncAt = Date()
        Task { await performSync() }
    }

    private func performSync() async {
        guard let store = store, let wordStore = wordStore else { return }
        guard !isSyncing else { return }
        isSyncing = true
        syncMessage = "正在同步…"
        var problems: [String] = []
        var didSomething = false

        // 1. 等启动时本地词库缓存读完，避免误判「没下载」而重复下载（最多等约 10 秒）
        var waited = 0
        while wordStore.isLoadingCache && waited < 50 {
            try? await Task.sleep(nanoseconds: 200_000_000)
            waited += 1
        }

        // 2. 词库没下载就自动下载（复用背单词页的下载逻辑，主地址失败自动换备用地址）
        if !wordStore.isLibraryDownloaded {
            if wordStore.isDownloading {
                syncMessage = "词库正在下载中…"
                var downloadWaited = 0
                while wordStore.isDownloading && downloadWaited < 1000 {
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    downloadWaited += 1
                }
                if wordStore.isLibraryDownloaded {
                    didSomething = true
                } else {
                    problems.append("词库下载失败")
                }
            } else {
                syncMessage = "正在自动下载词库（约 13,633 个单词，下一次就存手机里）…"
                let success = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                    wordStore.downloadLibrary { ok in
                        continuation.resume(returning: ok)
                    }
                }
                if success {
                    didSomething = true
                } else {
                    problems.append("词库下载失败")
                }
            }
        }

        // 3. 在线句子缓存不足 100 句就自动拉几批补上
        if store.onlineSentences.count < sentenceCacheTarget {
            syncMessage = "正在自动拉在线句子…"
            var batches = 0
            var sentenceFailed = false
            while store.onlineSentences.count < sentenceCacheTarget && batches < maxSentenceBatches {
                batches += 1
                do {
                    let batch = try await OnlineSentenceService.shared.fetchBatch()
                    let added = store.mergeOnlineSentences(batch)
                    if added > 0 { didSomething = true }
                    if batch.isEmpty { break }
                } catch {
                    sentenceFailed = true
                    break
                }
            }
            if sentenceFailed {
                problems.append("在线句子拉取失败")
            }
        }

        isSyncing = false
        if problems.isEmpty {
            lastSyncDate = Date()
            syncMessage = didSomething
                ? "同步完成：词库 \(wordStore.words.count) 词，在线句缓存 \(store.onlineSentences.count) 句，离线也能学。"
                : "已是最新：词库和在线句子都备好了，离线也能学。"
        } else {
            if didSomething {
                lastSyncDate = Date()
            }
            syncMessage = "同步没完全成功（\(problems.joined(separator: "、"))），检查网络后点「立即同步」重试。已有的内容离线照常能学。"
        }
    }
}
