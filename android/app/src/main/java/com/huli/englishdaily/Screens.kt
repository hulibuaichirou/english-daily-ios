package com.huli.englishdaily

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** 首页：练习置顶，打开第一眼就是题目。 */
@Composable
fun HomeScreen(
    store: AppStore,
    speak: (String, Boolean) -> Unit,
    openOnline: () -> Unit,
) {
    val lesson = store.nextLesson
    val sentences = remember(lesson.id, store.mode) {
        lesson.sentences.take(store.mode.sentenceLimit)
    }
    Column(modifier = Modifier.fillMaxSize()) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 20.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text("HI说英语", fontSize = 24.sp, fontWeight = FontWeight.Bold, color = InkDark)
            Spacer(Modifier.weight(1f))
            Pill("🔥 连续 ${store.streak} 天", AccentOrangeLight, InkDark)
        }
        Row(modifier = Modifier.padding(horizontal = 20.dp)) {
            Pill("第 ${lesson.id} 课 · ${lesson.title}", BrandTealLight, BrandTeal)
        }
        androidx.compose.runtime.key(lesson.id, store.mode) {
            PracticeScreen(
                store = store,
                title = "第 ${lesson.id} 课 · ${lesson.title}",
                sentences = sentences,
                lesson = lesson,
                compactHeader = true,
                speak = speak,
                footer = {
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        ThinDivider()
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable { openOnline() }
                                .padding(vertical = 8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text("🌐 在线句子", fontSize = 17.sp, color = InkDark, fontWeight = FontWeight.SemiBold)
                            Spacer(Modifier.weight(1f))
                            Text(
                                "已缓存 ${store.onlineSentences.size} 句  ›",
                                fontSize = 15.sp,
                                color = InkGray,
                            )
                        }
                    }
                },
            )
        }
    }
}

@Composable
fun CourseScreen(store: AppStore, openLesson: (Lesson) -> Unit) {
    LazyColumn(
        modifier = Modifier
            .fillMaxSize()
            .padding(horizontal = 20.dp),
        verticalArrangement = Arrangement.spacedBy(0.dp),
    ) {
        item {
            Column(
                modifier = Modifier.padding(vertical = 12.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Text("课程", fontSize = 30.sp, fontWeight = FontWeight.Bold, color = InkDark)
                Text("共 30 课 · 每课 8 句", fontSize = 15.sp, color = InkGray)
            }
        }
        items(CourseData.lessons) { lesson ->
            val done = lesson.id in store.completedLessons
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable { openLesson(lesson) }
                    .padding(vertical = 14.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                Box(
                    modifier = Modifier
                        .size(42.dp)
                        .background(BrandTeal, CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        "${lesson.id}",
                        color = Color.White,
                        fontSize = 18.sp,
                        fontWeight = FontWeight.Bold,
                    )
                }
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        "第${lesson.id}课  ${lesson.title}",
                        fontSize = 19.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = InkDark,
                    )
                    Text(lesson.scene, fontSize = 14.sp, color = InkGray)
                }
                if (done) {
                    Text("✓ 已完成", fontSize = 15.sp, color = CorrectGreen, fontWeight = FontWeight.SemiBold)
                } else {
                    Text("${lesson.sentences.size} 句", fontSize = 15.sp, color = InkGray)
                }
                Text("›", fontSize = 20.sp, color = InkGray)
            }
            ThinDivider()
        }
        item { Spacer(Modifier.height(20.dp)) }
    }
}

@Composable
fun WrongBookScreen(store: AppStore, startReview: (List<SentenceItem>) -> Unit) {
    val wrong = store.wrongSentences
    Column(modifier = Modifier.fillMaxSize()) {
        Column(
            modifier = Modifier.padding(horizontal = 20.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Text("错句本", fontSize = 30.sp, fontWeight = FontWeight.Bold, color = InkDark)
            Text("写错的句子，过几天再练", fontSize = 15.sp, color = InkGray)
        }
        if (wrong.isEmpty()) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(vertical = 40.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Text("🎉", fontSize = 40.sp)
                Text("错句本是空的", fontSize = 19.sp, fontWeight = FontWeight.Bold, color = InkDark)
                Text("练习时写错的句子会自动收进来。", fontSize = 15.sp, color = InkGray)
            }
        } else {
            LazyColumn(
                modifier = Modifier
                    .weight(1f)
                    .padding(horizontal = 20.dp),
            ) {
                items(wrong) { sentence ->
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 14.dp),
                        verticalAlignment = Alignment.Top,
                    ) {
                        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Text(sentence.zh, fontSize = 21.sp, fontWeight = FontWeight.SemiBold, color = InkDark)
                            Text(sentence.en, fontSize = 15.sp, color = InkGray)
                        }
                        Pill("待复习", AccentOrangeLight, AccentOrange)
                    }
                    ThinDivider()
                }
            }
            PrimaryButton(
                "开始复习（${wrong.size} 句）",
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(20.dp),
            ) { startReview(wrong) }
        }
    }
}

@Composable
fun OnlineSentencesScreen(
    store: AppStore,
    openPractice: (List<SentenceItem>) -> Unit,
) {
    val scope = rememberCoroutineScope()
    var isLoading by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf("") }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 20.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Text("在线句子", fontSize = 26.sp, fontWeight = FontWeight.Bold, color = InkDark)
        Text(
            "联网从 Tatoeba 句子库拉日常中英对照句（CC BY 2.0 FR，标注作者），拉到的句子缓存在手机里，之后离线也能练。点「换一批」继续拉新主题的句子，不断补充新句。",
            fontSize = 15.sp,
            color = InkGray,
            lineHeight = 22.sp,
        )
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            StatBox("${store.onlineSentences.size}", "缓存池句子", Modifier.weight(1f))
            StatBox("${CourseData.allSentences.size}", "内置课程句", Modifier.weight(1f))
        }
        PrimaryButton(
            when {
                isLoading -> "正在联网拉取…"
                store.onlineSentences.isEmpty() -> "联网拉取在线句子"
                else -> "换一批，拉新句子"
            },
            modifier = Modifier.fillMaxWidth(),
            enabled = !isLoading,
        ) {
            isLoading = true
            message = ""
            scope.launch {
                try {
                    val batch = store.fetchOnlineBatch()
                    message = if (batch.isEmpty()) {
                        "这一批没有合适的句子，再点一次换个主题拉。"
                    } else {
                        val added = store.mergeOnlineSentences(batch)
                        store.recordCheckin()
                        if (added > 0) {
                            "拉到 ${batch.size} 句，其中 $added 句是新的，已加入缓存池。缓存池共 ${store.onlineSentences.size} 句。"
                        } else {
                            "拉到的 ${batch.size} 句都已经在缓存池里了，再点一次换一批。"
                        }
                    }
                } catch (e: Exception) {
                    message = "联网拉取失败，请检查网络后再试。缓存池里已有的 ${store.onlineSentences.size} 句离线也能练。"
                }
                isLoading = false
            }
        }
        if (message.isNotEmpty()) {
            Text(message, fontSize = 15.sp, color = InkGray, lineHeight = 22.sp)
        }
        if (store.onlineSentences.isNotEmpty()) {
            SecondaryButton("开始练缓存池里的句子（随机10句）", modifier = Modifier.fillMaxWidth()) {
                openPractice(store.onlineSentences.shuffled().take(10))
            }
            Text("缓存池预览", fontSize = 17.sp, fontWeight = FontWeight.Bold, color = InkDark)
            store.onlineSentences.take(10).forEach { sentence ->
                Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Text(sentence.zh, fontSize = 16.sp, color = InkDark)
                    Text(sentence.en, fontSize = 14.sp, color = InkGray)
                    Text(
                        if (!sentence.sourceAuthor.isNullOrEmpty()) {
                            "来源：Tatoeba · 作者 ${sentence.sourceAuthor} · CC BY 2.0 FR"
                        } else {
                            "来源：Tatoeba · CC BY 2.0 FR"
                        },
                        fontSize = 12.sp,
                        color = InkGray,
                    )
                }
                ThinDivider()
            }
        }
        AboutDataSources()
        Spacer(Modifier.height(16.dp))
    }
}

@Composable
private fun StatBox(value: String, label: String, modifier: Modifier = Modifier) {
    Column(
        modifier = modifier
            .background(Color(0xFFF2F4F3), RoundedCornerShape(12.dp))
            .padding(vertical = 12.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        Text(value, fontSize = 20.sp, fontWeight = FontWeight.Bold, color = InkDark)
        Text(label, fontSize = 13.sp, color = InkGray)
    }
}

@Composable
fun SettingsScreen(
    store: AppStore,
    openDictionary: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var showAbout by remember { mutableStateOf(false) }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 20.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text("设置", fontSize = 30.sp, fontWeight = FontWeight.Bold, color = InkDark)

        SectionHeader("联网同步")
        SettingRow("在线状态") {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Box(
                    modifier = Modifier
                        .size(9.dp)
                        .background(if (store.isOnline) CorrectGreen else WrongRed, CircleShape)
                )
                Text(if (store.isOnline) "已联网" else "离线", fontSize = 16.sp, color = InkGray)
            }
        }
        ThinDivider()
        SettingRow("词库") {
            Text(
                if (store.isLibraryDownloaded) "${store.words.size} 词" else "未下载（内置 ${StarterWords.all.size} 词）",
                fontSize = 16.sp,
                color = InkGray,
            )
        }
        ThinDivider()
        SettingRow("在线句子") {
            Text("已缓存 ${store.onlineSentences.size} 句", fontSize = 16.sp, color = InkGray)
        }
        ThinDivider()
        SettingRow("上次同步") {
            Text(
                if (store.lastSyncAt > 0) {
                    SimpleDateFormat("M月d日 HH:mm", Locale.CHINA).format(Date(store.lastSyncAt))
                } else {
                    "还没有同步过"
                },
                fontSize = 16.sp,
                color = InkGray,
            )
        }
        if (store.isDownloading) {
            Row(
                modifier = Modifier.padding(vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                CircularProgressIndicator(color = BrandTeal, modifier = Modifier.size(20.dp))
                Text(
                    store.downloadFraction?.let { "词库下载中 ${(it * 100).toInt()}%…" } ?: "词库下载中…",
                    fontSize = 15.sp,
                    color = InkGray,
                )
            }
        }
        if (store.syncMessage.isNotEmpty()) {
            Text(store.syncMessage, fontSize = 14.sp, color = InkGray, lineHeight = 20.sp)
        }
        Box(modifier = Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
            Text(
                if (store.isSyncing) "同步中…" else "立即同步",
                fontSize = 18.sp,
                fontWeight = FontWeight.SemiBold,
                color = if (store.isSyncing) InkGray else BrandTeal,
                modifier = Modifier
                    .clickable(enabled = !store.isSyncing) { store.syncNow(scope) }
                    .padding(vertical = 12.dp, horizontal = 24.dp),
            )
        }

        SectionHeader("学习")
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("每日新词", fontSize = 16.sp, color = InkDark)
            SegmentedControl(
                options = listOf("10 个", "20 个", "30 个"),
                selectedIndex = listOf(10, 20, 30).indexOf(store.dailyNewCount).coerceAtLeast(0),
                modifier = Modifier.fillMaxWidth(),
            ) { store.updateDailyNewCount(listOf(10, 20, 30)[it]) }
        }
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("练习量", fontSize = 16.sp, color = InkDark)
            SegmentedControl(
                options = listOf("轻量（每课4句）", "完整（每课8句）"),
                selectedIndex = store.mode.ordinal,
                modifier = Modifier.fillMaxWidth(),
            ) { store.updateMode(StudyMode.entries[it]) }
        }

        SectionHeader("内容与进度")
        SettingRow("词库总数") { Text("${store.sourceWords.size}", fontSize = 16.sp, color = InkGray) }
        ThinDivider()
        SettingRow("已学单词") { Text("${store.learnedCount}", fontSize = 16.sp, color = InkGray) }
        ThinDivider()
        SettingRow("待复习") { Text("${store.dueCount}", fontSize = 16.sp, color = InkGray) }
        ThinDivider()
        SettingRow("已掌握") { Text("${store.masteredCount}", fontSize = 16.sp, color = InkGray) }
        ThinDivider()
        SettingRow("已完成课程") {
            Text("${store.completedLessons.size} / ${CourseData.lessons.size}", fontSize = 16.sp, color = InkGray)
        }
        ThinDivider()
        SettingRow("连续打卡") { Text("${store.streak} 天", fontSize = 16.sp, color = InkGray) }

        SectionHeader("其他")
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clickable { openDictionary() }
                .padding(vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text("在线查词", fontSize = 17.sp, color = InkDark)
            Spacer(Modifier.weight(1f))
            Text("›", fontSize = 20.sp, color = InkGray)
        }
        ThinDivider()
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clickable { showAbout = !showAbout }
                .padding(vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text("关于与数据来源", fontSize = 17.sp, color = InkDark)
            Spacer(Modifier.weight(1f))
            Text(if (showAbout) "▲" else "›", fontSize = 16.sp, color = InkGray)
        }
        if (showAbout) AboutDataSources()
        ThinDivider()
        SettingRow("版本") { Text("2.1.2", fontSize = 16.sp, color = InkGray) }
        Spacer(Modifier.height(20.dp))
    }
}

@Composable
private fun SectionHeader(text: String) {
    Text(
        text,
        fontSize = 14.sp,
        color = InkGray,
        modifier = Modifier.padding(top = 18.dp, bottom = 4.dp),
    )
}

@Composable
private fun SettingRow(label: String, value: @Composable () -> Unit) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(label, fontSize = 17.sp, color = InkDark)
        Spacer(Modifier.weight(1f))
        value()
    }
}

@Composable
fun DictionaryScreen(store: AppStore, speak: (String, Boolean) -> Unit) {
    val scope = rememberCoroutineScope()
    var query by remember { mutableStateOf("") }
    var result by remember { mutableStateOf<DictResult?>(null) }
    var message by remember { mutableStateOf("输入一个英文单词，联网查音标和释义。课程本身不用联网，离线也能练。") }
    var isLoading by remember { mutableStateOf(false) }

    fun search() {
        val word = query.trim().lowercase()
        if (word.isEmpty() || isLoading) return
        isLoading = true
        result = null
        scope.launch {
            try {
                result = store.lookupDictionary(word)
            } catch (e: Exception) {
                result = DictResult.Failed("联网失败，请检查网络后再试。课程练习不受影响，离线也能用。")
            }
            isLoading = false
        }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 20.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Text("在线查词", fontSize = 26.sp, fontWeight = FontWeight.Bold, color = InkDark)
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(
                value = query,
                onValueChange = { query = it },
                modifier = Modifier.weight(1f),
                placeholder = { Text("输入英文单词，如 hello") },
                singleLine = true,
            )
            PrimaryButton("查词", enabled = !isLoading && query.isNotBlank()) { search() }
        }
        if (isLoading) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                CircularProgressIndicator(color = BrandTeal, modifier = Modifier.size(20.dp))
                Text("正在联网查询…", fontSize = 15.sp, color = InkGray)
            }
        }
        when (val r = result) {
            is DictResult.Found -> {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text(r.word, fontSize = 34.sp, fontWeight = FontWeight.Bold, color = InkDark)
                    if (r.phonetic.isNotEmpty()) {
                        Text(r.phonetic, fontSize = 18.sp, color = InkGray)
                    }
                    OutlinedChip("🔊") { speak(r.word, false) }
                }
                r.meanings.forEach { (partOfSpeech, definitions) ->
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text(partOfSpeech, fontSize = 17.sp, fontWeight = FontWeight.Bold, color = BrandTeal)
                        definitions.forEach { (definition, example) ->
                            Column {
                                Text("• $definition", fontSize = 16.sp, color = InkDark, lineHeight = 22.sp)
                                if (example.isNotEmpty()) {
                                    Text("例：$example", fontSize = 14.sp, color = InkGray)
                                }
                            }
                        }
                    }
                }
                Text(
                    "释义来自免费在线词典 dictionaryapi.dev，为英文释义。",
                    fontSize = 12.sp,
                    color = InkGray,
                )
            }
            is DictResult.Failed -> Text(r.message, fontSize = 15.sp, color = InkGray, lineHeight = 22.sp)
            null -> if (!isLoading) {
                Text(message, fontSize = 15.sp, color = InkGray, lineHeight = 22.sp)
            }
        }
        Spacer(Modifier.height(16.dp))
    }
}

@Composable
fun AboutDataSources() {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text("数据来源", fontSize = 16.sp, fontWeight = FontWeight.Bold, color = InkDark)
        Text(
            "• 课程句子：内置 30 课 240 句HI说英语。\n" +
                "• 单词词库：柯林斯星级词库（cd155/collins-vocabulary，数据来自 ECDICT，MIT 许可），联网下载后缓存离线可用。\n" +
                "• 在线句子：Tatoeba（CC BY 2.0 FR），练习时标注作者。\n" +
                "• 在线查词：dictionaryapi.dev 免费词典。",
            fontSize = 14.sp,
            color = InkGray,
            lineHeight = 21.sp,
        )
    }
}
