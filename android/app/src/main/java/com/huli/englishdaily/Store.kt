package com.huli.englishdaily

import android.content.Context
import android.content.SharedPreferences
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

/**
 * 全局状态 + 持久化 + 联网同步，逻辑对齐 iOS 版 Store / WordStore / SyncManager。
 * 持久化用 SharedPreferences（简单可靠），词库大文件存 filesDir/collins.json。
 */
class AppStore(private val context: Context) {
    private val prefs: SharedPreferences =
        context.getSharedPreferences("english_daily", Context.MODE_PRIVATE)

    // ---- 课程进度 ----
    var completedLessons by mutableStateOf<Set<Int>>(emptySet())
        private set
    var wrongIDs by mutableStateOf<List<String>>(emptyList())
        private set
    var checkinDays by mutableStateOf<List<String>>(emptyList())
        private set
    var mode by mutableStateOf(StudyMode.FULL)
        private set
    var onlineSentences by mutableStateOf<List<SentenceItem>>(emptyList())
        private set

    // ---- 背单词 ----
    var words by mutableStateOf<List<VocabWord>>(emptyList())
        private set
    var isDownloading by mutableStateOf(false)
        private set
    var isLoadingCache by mutableStateOf(false)
        private set
    var downloadFraction by mutableStateOf<Float?>(null)
        private set
    var vocabStatus by mutableStateOf("")
        private set
    var dailyNewCount by mutableStateOf(20)
        private set
    var wordFilter by mutableStateOf(WordFilter.COMMON)
        private set
    var wordProgress by mutableStateOf<Map<String, WordProgress>>(emptyMap())
        private set

    // ---- 同步 ----
    var isOnline by mutableStateOf(false)
        private set
    var isSyncing by mutableStateOf(false)
        private set
    var syncMessage by mutableStateOf("")
        private set
    var lastSyncAt by mutableStateOf(0L)
        private set

    private var lastAutoSyncAt = 0L
    private var networkCallback: ConnectivityManager.NetworkCallback? = null

    init {
        completedLessons = prefs.getStringSet("completedLessons", emptySet())
            ?.mapNotNull { it.toIntOrNull() }?.toSet() ?: emptySet()
        wrongIDs = prefs.getString("wrongIDs", "")?.split(",")?.filter { it.isNotEmpty() } ?: emptyList()
        checkinDays = prefs.getString("checkinDays", "")?.split(",")?.filter { it.isNotEmpty() } ?: emptyList()
        mode = StudyMode.entries.firstOrNull { it.name == prefs.getString("studyMode", "") } ?: StudyMode.FULL
        onlineSentences = decodeSentences(prefs.getString("onlineSentences", null))
        val savedDaily = prefs.getInt("dailyNewCount", 20)
        dailyNewCount = if (savedDaily in listOf(10, 20, 30)) savedDaily else 20
        wordFilter = WordFilter.entries.firstOrNull { it.name == prefs.getString("wordFilter", "") }
            ?: WordFilter.COMMON
        wordProgress = decodeProgress(prefs.getString("wordProgress", null))
        lastSyncAt = prefs.getLong("lastSyncAt", 0L)
    }

    // ---------- 课程 ----------
    val nextLesson: Lesson
        get() = CourseData.lessons.firstOrNull { it.id !in completedLessons } ?: CourseData.lessons[0]

    val wrongSentences: List<SentenceItem>
        get() = wrongIDs.mapNotNull { id ->
            CourseData.allSentences.firstOrNull { it.id == id }
                ?: onlineSentences.firstOrNull { it.id == id }
        }

    val streak: Int
        get() {
            val fmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
            val days = checkinDays.toSet()
            val cal = Calendar.getInstance()
            if (fmt.format(cal.time) !in days) cal.add(Calendar.DAY_OF_YEAR, -1)
            var count = 0
            while (fmt.format(cal.time) in days) {
                count++
                cal.add(Calendar.DAY_OF_YEAR, -1)
            }
            return count
        }

    fun updateMode(value: StudyMode) {
        mode = value
        prefs.edit().putString("studyMode", value.name).apply()
    }

    fun recordCheckin() {
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        if (today !in checkinDays) {
            checkinDays = checkinDays + today
            prefs.edit().putString("checkinDays", checkinDays.joinToString(",")).apply()
        }
    }

    fun completeLesson(lesson: Lesson) {
        completedLessons = completedLessons + lesson.id
        prefs.edit()
            .putStringSet("completedLessons", completedLessons.map { it.toString() }.toSet())
            .apply()
        recordCheckin()
    }

    fun addWrong(sentence: SentenceItem) {
        if (sentence.id !in wrongIDs) {
            wrongIDs = wrongIDs + sentence.id
            prefs.edit().putString("wrongIDs", wrongIDs.joinToString(",")).apply()
        }
    }

    fun removeWrong(sentence: SentenceItem) {
        wrongIDs = wrongIDs - sentence.id
        prefs.edit().putString("wrongIDs", wrongIDs.joinToString(",")).apply()
    }

    /** 把在线拉到的新句子并入缓存池（按 id 去重，最多 500 句）。返回新增句数。 */
    fun mergeOnlineSentences(newOnes: List<SentenceItem>): Int {
        val existing = onlineSentences.map { it.id }.toSet()
        val fresh = newOnes.filter { it.id !in existing }
        if (fresh.isNotEmpty()) {
            onlineSentences = (fresh + onlineSentences).take(500)
            prefs.edit().putString("onlineSentences", encodeSentences(onlineSentences)).apply()
        }
        return fresh.size
    }

    // ---------- 背单词 ----------
    val isLibraryDownloaded: Boolean get() = words.isNotEmpty()
    val sourceWords: List<VocabWord> get() = if (words.isEmpty()) StarterWords.all else words
    val learnedCount: Int get() = wordProgress.size
    val masteredCount: Int get() = wordProgress.values.count { it.level >= 4 }
    val dueCount: Int get() = wordProgress.values.count { it.dueAt <= System.currentTimeMillis() }

    private val todayNewIntroduced: Int
        get() {
            val fmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
            val today = fmt.format(Date())
            return wordProgress.values.count {
                it.firstSeenAt > 0 && fmt.format(Date(it.firstSeenAt)) == today
            }
        }

    fun updateDailyNewCount(value: Int) {
        dailyNewCount = value
        prefs.edit().putInt("dailyNewCount", value).apply()
    }

    fun updateWordFilter(value: WordFilter) {
        wordFilter = value
        prefs.edit().putString("wordFilter", value.name).apply()
    }

    private val filteredPool: List<VocabWord>
        get() = sourceWords.filter { wordFilter.matches(it) }.sortedWith(
            compareByDescending<VocabWord> { it.stars }
                .thenBy { if (it.frq == 0) Int.MAX_VALUE else it.frq }
                .thenBy { it.word.lowercase() }
        )

    /** 今日学习队列：到期复习优先（最多 60），再加今日新词额度。 */
    fun buildQueue(): List<VocabWord> {
        val byKey = sourceWords.associateBy { it.id }
        val now = System.currentTimeMillis()
        val due = wordProgress.entries
            .filter { it.value.dueAt <= now }
            .sortedBy { it.value.dueAt }
            .mapNotNull { byKey[it.key] }
        val queue = due.take(60).toMutableList()
        val allowance = maxOf(0, dailyNewCount - todayNewIntroduced)
        if (allowance > 0) {
            val queuedIDs = queue.map { it.id }.toSet()
            val newWords = filteredPool.filter { it.id !in wordProgress && it.id !in queuedIDs }
            queue.addAll(newWords.take(allowance))
        }
        return queue
    }

    /** 认识→等级+1、间隔 1/3/7/15/30 天；不认识→降一级、明天再来。 */
    fun recordWord(word: VocabWord, known: Boolean) {
        val entry = wordProgress[word.id]?.copy() ?: WordProgress()
        if (entry.firstSeenAt == 0L) entry.firstSeenAt = System.currentTimeMillis()
        if (known) {
            entry.correctCount++
            entry.level = minOf(5, entry.level + 1)
            val days = listOf(1, 3, 7, 15, 30)[entry.level - 1]
            entry.dueAt = System.currentTimeMillis() + days * 86_400_000L
        } else {
            entry.wrongCount++
            entry.level = maxOf(0, entry.level - 1)
            entry.dueAt = System.currentTimeMillis() + 86_400_000L
        }
        wordProgress = wordProgress + (word.id to entry)
        prefs.edit().putString("wordProgress", encodeProgress(wordProgress)).apply()
    }

    fun loadCachedLibrary(scope: CoroutineScope) {
        val file = File(context.filesDir, "collins.json")
        if (!file.exists()) return
        isLoadingCache = true
        scope.launch(Dispatchers.IO) {
            val parsed = runCatching { parseLibrary(file.readText()) }.getOrNull()
            withContext(Dispatchers.Main) {
                isLoadingCache = false
                if (parsed != null) {
                    words = parsed
                    vocabStatus = "词库已缓存，共 ${parsed.size} 个单词，离线可用。"
                }
            }
        }
    }

    /** 下载词库：主地址失败自动换备用。返回是否成功。 */
    suspend fun downloadLibrary(): Boolean {
        if (isDownloading) return isLibraryDownloaded
        isDownloading = true
        downloadFraction = null
        vocabStatus = "正在下载词库（约 13,633 个单词）…"
        val urls = listOf(
            "https://cdn.jsdelivr.net/gh/cd155/collins-vocabulary@master/lists/collins.json",
            "https://raw.githubusercontent.com/cd155/collins-vocabulary/master/lists/collins.json",
        )
        var success = false
        for ((index, url) in urls.withIndex()) {
            if (index > 0) vocabStatus = "主地址下载失败，正在换备用地址重试…"
            val text = withContext(Dispatchers.IO) {
                runCatching { httpGet(url) { fraction -> downloadFraction = fraction } }.getOrNull()
            }
            val parsed = text?.let { parseLibrary(it) }
            if (text != null && parsed != null) {
                withContext(Dispatchers.IO) {
                    runCatching { File(context.filesDir, "collins.json").writeText(text) }
                }
                words = parsed
                vocabStatus = "词库下载完成，共 ${parsed.size} 个单词，已缓存，离线也能背。"
                success = true
                break
            }
        }
        if (!success) {
            vocabStatus = "词库下载失败，请检查网络后点「重新下载」。没下载也能先背内置起步词表。"
        }
        isDownloading = false
        downloadFraction = null
        return success
    }

    // ---------- 在线句子（Tatoeba） ----------
    suspend fun fetchOnlineBatch(): List<SentenceItem> = withContext(Dispatchers.IO) {
        val topics = listOf(
            "home", "food", "work", "weather", "family", "time", "money",
            "travel", "health", "school", "friend", "day", "morning",
            "water", "car", "phone", "happy", "love", "help", "eat",
        )
        val topicIndex = prefs.getInt("tatoebaTopicIndex", 0)
        prefs.edit().putInt("tatoebaTopicIndex", topicIndex + 1).apply()
        val cursor = prefs.getString("tatoebaNextCursor", null)
        val url = if (cursor != null && cursor.startsWith("http")) {
            cursor
        } else {
            val topic = topics[topicIndex % topics.size]
            "https://api.tatoeba.org/v1/sentences?lang=eng&q=${URLEncoder.encode(topic, "UTF-8")}" +
                "&sort=relevance&limit=50&showtrans=matching&trans:lang=cmn"
        }
        val text = httpGet(url) ?: throw IllegalStateException("bad response")
        val root = JSONObject(text)
        val next = root.optJSONObject("paging")?.optString("next")?.takeIf { it.isNotEmpty() }
        prefs.edit().putString("tatoebaNextCursor", next).apply()
        filterTatoeba(root.optJSONArray("data") ?: JSONArray())
    }

    private fun filterTatoeba(data: JSONArray): List<SentenceItem> {
        val seen = mutableSetOf<String>()
        val result = mutableListOf<SentenceItem>()
        for (i in 0 until data.length()) {
            val item = data.optJSONObject(i) ?: continue
            val english = item.optString("text").trim()
            val wordCount = english.split(" ").size
            if (wordCount !in 3..9) continue
            val lowered = english.lowercase()
            if ("http" in lowered || "www." in lowered) continue
            if (!english.all { it.isLetter() || it == ' ' || it == '\'' || it == '-' || it in ".,?!" }) continue
            val translations = item.optJSONArray("translations") ?: continue
            var chinese = ""
            for (j in 0 until translations.length()) {
                val tr = translations.optJSONObject(j) ?: continue
                val lang = tr.optString("lang", "cmn")
                val trText = tr.optString("text").trim()
                if (lang == "cmn" && trText.isNotEmpty()) {
                    chinese = trText
                    break
                }
            }
            if (chinese.isEmpty() || !seen.add(lowered)) continue
            result.add(
                SentenceItem(
                    id = "T-${item.optInt("id")}",
                    zh = chinese,
                    en = english,
                    sourceName = "Tatoeba",
                    sourceAuthor = item.optString("owner").takeIf { it.isNotEmpty() },
                )
            )
        }
        return result
    }

    // ---------- 在线查词 ----------
    suspend fun lookupDictionary(word: String): DictResult = withContext(Dispatchers.IO) {
        val encoded = URLEncoder.encode(word, "UTF-8").replace("+", "%20")
        val conn = (URL("https://api.dictionaryapi.dev/api/v2/entries/en/$encoded")
            .openConnection() as HttpURLConnection).apply {
            connectTimeout = 15_000
            readTimeout = 20_000
            setRequestProperty("User-Agent", "EnglishDaily/2.1.2 (personal learning app)")
        }
        try {
            when (conn.responseCode) {
                200 -> {
                    val text = conn.inputStream.bufferedReader().readText()
                    val first = JSONArray(text).optJSONObject(0)
                        ?: return@withContext DictResult.Failed("查到了但没读懂返回内容，换一个单词试试。")
                    var phonetic = first.optString("phonetic")
                    if (phonetic.isEmpty()) {
                        val phonetics = first.optJSONArray("phonetics")
                        if (phonetics != null) {
                            for (i in 0 until phonetics.length()) {
                                val t = phonetics.optJSONObject(i)?.optString("text").orEmpty()
                                if (t.isNotEmpty()) {
                                    phonetic = t
                                    break
                                }
                            }
                        }
                    }
                    val meanings = mutableListOf<Pair<String, List<Pair<String, String>>>>()
                    val meaningsArr = first.optJSONArray("meanings") ?: JSONArray()
                    for (i in 0 until meaningsArr.length()) {
                        val m = meaningsArr.optJSONObject(i) ?: continue
                        val defs = mutableListOf<Pair<String, String>>()
                        val defsArr = m.optJSONArray("definitions") ?: JSONArray()
                        for (j in 0 until minOf(3, defsArr.length())) {
                            val d = defsArr.optJSONObject(j) ?: continue
                            defs.add(d.optString("definition") to d.optString("example"))
                        }
                        meanings.add(m.optString("partOfSpeech") to defs)
                    }
                    DictResult.Found(first.optString("word", word), phonetic, meanings)
                }
                404 -> DictResult.Failed("没查到「$word」，检查一下拼写，或者换一个单词试试。")
                else -> DictResult.Failed("查询失败（状态码 ${conn.responseCode}），稍后再试。")
            }
        } finally {
            conn.disconnect()
        }
    }

    // ---------- 自动同步 ----------
    fun startNetworkMonitor(scope: CoroutineScope) {
        if (networkCallback != null) return
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        fun currentlyOnline(): Boolean {
            val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return false
            return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
        }
        isOnline = currentlyOnline()
        if (isOnline) autoSync(scope)
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                val wasOnline = isOnline
                isOnline = true
                if (!wasOnline) autoSync(scope)
            }

            override fun onLost(network: Network) {
                if (!currentlyOnline()) {
                    isOnline = false
                    if (!isSyncing) {
                        syncMessage = "现在没网，离线也能练：课程、已下载词库和已缓存句子都可用。联网后会自动同步。"
                    }
                }
            }
        }
        networkCallback = callback
        val request = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .build()
        runCatching { cm.registerNetworkCallback(request, callback) }
    }

    private fun autoSync(scope: CoroutineScope) {
        if (isSyncing) return
        val now = System.currentTimeMillis()
        if (now - lastAutoSyncAt < 60_000) return
        lastAutoSyncAt = now
        scope.launch { performSync() }
    }

    fun syncNow(scope: CoroutineScope) {
        if (isSyncing) return
        if (!isOnline) {
            syncMessage = "现在没网，同步不了。离线也能练，联网后会自动同步。"
            return
        }
        lastAutoSyncAt = System.currentTimeMillis()
        scope.launch { performSync() }
    }

    private suspend fun performSync() {
        if (isSyncing) return
        isSyncing = true
        syncMessage = "正在同步…"
        val problems = mutableListOf<String>()
        var didSomething = false

        var waited = 0
        while (isLoadingCache && waited < 50) {
            delay(200)
            waited++
        }

        if (!isLibraryDownloaded) {
            if (isDownloading) {
                syncMessage = "词库正在下载中…"
                var downloadWaited = 0
                while (isDownloading && downloadWaited < 1000) {
                    delay(300)
                    downloadWaited++
                }
                if (isLibraryDownloaded) didSomething = true else problems.add("词库下载失败")
            } else {
                syncMessage = "正在自动下载词库（约 13,633 个单词，下一次就存手机里）…"
                if (downloadLibrary()) didSomething = true else problems.add("词库下载失败")
            }
        }

        if (onlineSentences.size < 100) {
            syncMessage = "正在自动拉在线句子…"
            var batches = 0
            var sentenceFailed = false
            while (onlineSentences.size < 100 && batches < 4) {
                batches++
                try {
                    val batch = fetchOnlineBatch()
                    if (mergeOnlineSentences(batch) > 0) didSomething = true
                    if (batch.isEmpty()) break
                } catch (e: Exception) {
                    sentenceFailed = true
                    break
                }
            }
            if (sentenceFailed) problems.add("在线句子拉取失败")
        }

        isSyncing = false
        if (problems.isEmpty() || didSomething) {
            lastSyncAt = System.currentTimeMillis()
            prefs.edit().putLong("lastSyncAt", lastSyncAt).apply()
        }
        syncMessage = if (problems.isEmpty()) {
            if (didSomething) {
                "同步完成：词库 ${words.size} 词，在线句缓存 ${onlineSentences.size} 句，离线也能学。"
            } else {
                "已是最新：词库和在线句子都备好了，离线也能学。"
            }
        } else {
            "同步没完全成功（${problems.joinToString("、")}），检查网络后点「立即同步」重试。已有的内容离线照常能学。"
        }
    }

    // ---------- 工具 ----------
    private fun httpGet(url: String, onProgress: ((Float) -> Unit)? = null): String? {
        val conn = (URL(url).openConnection() as HttpURLConnection).apply {
            connectTimeout = 15_000
            readTimeout = 30_000
            instanceFollowRedirects = true
            setRequestProperty("User-Agent", "EnglishDaily/2.1.2 (personal learning app)")
        }
        try {
            if (conn.responseCode != 200) return null
            val total = conn.contentLengthLong
            val buffer = StringBuilder()
            conn.inputStream.bufferedReader().use { reader ->
                val chunk = CharArray(8192)
                var readTotal = 0L
                while (true) {
                    val n = reader.read(chunk)
                    if (n <= 0) break
                    buffer.append(chunk, 0, n)
                    readTotal += n
                    if (total > 0 && onProgress != null) {
                        onProgress((readTotal.toFloat() / total).coerceIn(0f, 1f))
                    }
                }
            }
            return buffer.toString()
        } finally {
            conn.disconnect()
        }
    }

    /** 解析词库 JSON，兼容顶层数组 / {"words":[...]} / 以单词为键的对象。 */
    private fun parseLibrary(text: String): List<VocabWord>? {
        val array: JSONArray = runCatching { JSONArray(text) }.getOrNull()
            ?: runCatching {
                val obj = JSONObject(text)
                obj.optJSONArray("words") ?: run {
                    val merged = JSONArray()
                    val keys = obj.keys()
                    while (keys.hasNext()) {
                        val key = keys.next()
                        val value = obj.optJSONObject(key)
                        if (value != null) {
                            if (value.optString("word").isEmpty()) value.put("word", key)
                            merged.put(value)
                        }
                    }
                    merged
                }
            }.getOrNull() ?: return null

        val best = mutableMapOf<String, VocabWord>()
        for (i in 0 until array.length()) {
            val obj = array.optJSONObject(i) ?: continue
            val word = obj.optString("word").trim()
            val translation = obj.optString("translation").trim()
            if (word.isEmpty() || translation.isEmpty()) continue
            if (!word.all { it.isLetter() || it == '-' || it == '\'' || it == ' ' }) continue
            val tags = mutableListOf<String>()
            val tagsArr = obj.optJSONArray("tags")
            if (tagsArr != null) {
                for (j in 0 until tagsArr.length()) tags.add(tagsArr.optString(j))
            } else {
                tags.addAll(obj.optString("tags").split(' ', ',').filter { it.isNotEmpty() })
            }
            val parsed = VocabWord(
                word = word,
                stars = flexibleInt(obj, "stars"),
                phonetic = obj.optString("phonetic"),
                translation = translation,
                tags = tags,
                bnc = flexibleInt(obj, "bnc"),
                frq = flexibleInt(obj, "frq"),
            )
            val key = word.lowercase()
            val existing = best[key]
            if (existing == null || existing.stars < parsed.stars) best[key] = parsed
        }
        return best.values.toList().takeIf { it.isNotEmpty() }
    }

    private fun flexibleInt(obj: JSONObject, key: String): Int {
        val value = obj.opt(key) ?: return 0
        return when (value) {
            is Number -> value.toInt()
            is String -> value.trim().toIntOrNull() ?: 0
            else -> 0
        }
    }

    private fun encodeSentences(list: List<SentenceItem>): String {
        val arr = JSONArray()
        for (s in list) {
            arr.put(
                JSONObject()
                    .put("id", s.id)
                    .put("zh", s.zh)
                    .put("en", s.en)
                    .put("sourceName", s.sourceName ?: JSONObject.NULL)
                    .put("sourceAuthor", s.sourceAuthor ?: JSONObject.NULL)
            )
        }
        return arr.toString()
    }

    private fun decodeSentences(text: String?): List<SentenceItem> {
        if (text.isNullOrEmpty()) return emptyList()
        return runCatching {
            val arr = JSONArray(text)
            (0 until arr.length()).mapNotNull { i ->
                val obj = arr.optJSONObject(i) ?: return@mapNotNull null
                SentenceItem(
                    id = obj.optString("id"),
                    zh = obj.optString("zh"),
                    en = obj.optString("en"),
                    sourceName = obj.optString("sourceName").takeIf { it.isNotEmpty() && it != "null" },
                    sourceAuthor = obj.optString("sourceAuthor").takeIf { it.isNotEmpty() && it != "null" },
                )
            }
        }.getOrDefault(emptyList())
    }

    private fun encodeProgress(map: Map<String, WordProgress>): String {
        val obj = JSONObject()
        for ((key, value) in map) {
            obj.put(
                key,
                JSONObject()
                    .put("level", value.level)
                    .put("dueAt", value.dueAt)
                    .put("firstSeenAt", value.firstSeenAt)
                    .put("correctCount", value.correctCount)
                    .put("wrongCount", value.wrongCount)
            )
        }
        return obj.toString()
    }

    private fun decodeProgress(text: String?): Map<String, WordProgress> {
        if (text.isNullOrEmpty()) return emptyMap()
        return runCatching {
            val obj = JSONObject(text)
            val result = mutableMapOf<String, WordProgress>()
            val keys = obj.keys()
            while (keys.hasNext()) {
                val key = keys.next()
                val value = obj.optJSONObject(key) ?: continue
                result[key] = WordProgress(
                    level = value.optInt("level"),
                    dueAt = value.optLong("dueAt", System.currentTimeMillis()),
                    firstSeenAt = value.optLong("firstSeenAt"),
                    correctCount = value.optInt("correctCount"),
                    wrongCount = value.optInt("wrongCount"),
                )
            }
            result
        }.getOrDefault(emptyMap())
    }
}

sealed class DictResult {
    data class Found(
        val word: String,
        val phonetic: String,
        val meanings: List<Pair<String, List<Pair<String, String>>>>,
    ) : DictResult()

    data class Failed(val message: String) : DictResult()
}
