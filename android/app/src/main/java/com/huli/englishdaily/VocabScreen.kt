package com.huli.englishdaily

import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch

enum class VocabMode(val label: String) { CARD("卡片"), QUIZ("四选一"), SPELL("拼写") }

@Composable
fun VocabScreen(store: AppStore, speak: (String, Boolean) -> Unit) {
    val scope = rememberCoroutineScope()
    var mode by remember { mutableStateOf(VocabMode.CARD) }
    var queue by remember { mutableStateOf<List<VocabWord>>(emptyList()) }
    var index by remember { mutableIntStateOf(0) }
    var sessionDone by remember { mutableIntStateOf(0) }
    var showFilterList by remember { mutableStateOf(false) }

    fun rebuild() {
        queue = store.buildQueue()
        index = 0
        sessionDone = 0
    }

    LaunchedEffect(store.words, store.wordFilter, store.dailyNewCount) {
        rebuild()
    }

    val current = queue.getOrNull(index)

    fun answer(known: Boolean) {
        val word = current ?: return
        store.recordWord(word, known)
        store.recordCheckin()
        sessionDone++
        index++
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 20.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(18.dp),
    ) {
        Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text("背单词", fontSize = 26.sp, fontWeight = FontWeight.Bold, color = InkDark)
            Spacer(Modifier.weight(1f))
            Pill("🔥 连续 ${store.streak} 天", AccentOrangeLight, InkDark)
        }

        SegmentedControl(
            options = VocabMode.entries.map { it.label },
            selectedIndex = mode.ordinal,
            modifier = Modifier.fillMaxWidth(),
        ) { mode = VocabMode.entries[it] }

        if (current == null) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(vertical = 30.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text("🎉", fontSize = 40.sp)
                Text(
                    if (sessionDone > 0) "今天的单词背完了！" else "今天没有要背的单词了。",
                    fontSize = 20.sp,
                    fontWeight = FontWeight.Bold,
                    color = InkDark,
                )
                Text(
                    "已学 ${store.learnedCount} 词，已掌握 ${store.masteredCount} 词，待复习 ${store.dueCount} 词。",
                    fontSize = 15.sp,
                    color = InkGray,
                    textAlign = TextAlign.Center,
                )
                SecondaryButton("再来一轮") { rebuild() }
            }
        } else {
            when (mode) {
                VocabMode.CARD -> CardMode(current, speak) { answer(it) }
                VocabMode.QUIZ -> QuizMode(store, current, speak) { answer(it) }
                VocabMode.SPELL -> SpellMode(current, speak) { answer(it) }
            }
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(
                    "今日进度 $sessionDone / ${queue.size}",
                    fontSize = 13.sp,
                    color = InkGray,
                    modifier = Modifier.fillMaxWidth(),
                    textAlign = TextAlign.Center,
                )
                LinearProgressIndicator(
                    progress = { if (queue.isEmpty()) 0f else sessionDone.toFloat() / queue.size },
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(5.dp),
                    color = BrandTeal,
                    trackColor = LineGray,
                )
            }
        }

        ThinDivider()

        // 词库与设置收在下方，不打扰背词
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text("词库", fontSize = 17.sp, fontWeight = FontWeight.Bold, color = InkDark)
            if (store.isLibraryDownloaded) {
                Text(
                    "完整词库 ${store.words.size} 词，已缓存，离线可用。",
                    fontSize = 15.sp,
                    color = InkGray,
                )
            } else {
                Text(
                    "还没下载完整词库，现在背的是内置起步词表（${StarterWords.all.size} 词）。联网会自动下载，也可以手动点。",
                    fontSize = 15.sp,
                    color = InkGray,
                )
            }
            if (store.isDownloading) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    CircularProgressIndicator(color = BrandTeal, modifier = Modifier.width(22.dp).height(22.dp))
                    Text(
                        store.downloadFraction?.let { "正在下载 ${(it * 100).toInt()}%…" } ?: "正在下载词库…",
                        fontSize = 15.sp,
                        color = InkGray,
                    )
                }
            } else {
                SecondaryButton(if (store.isLibraryDownloaded) "重新下载词库" else "下载完整词库") {
                    scope.launch { store.downloadLibrary() }
                }
            }
            if (store.vocabStatus.isNotEmpty()) {
                Text(store.vocabStatus, fontSize = 14.sp, color = InkGray)
            }
        }

        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text("每日新词", fontSize = 17.sp, fontWeight = FontWeight.Bold, color = InkDark)
            SegmentedControl(
                options = listOf("10 个", "20 个", "30 个"),
                selectedIndex = listOf(10, 20, 30).indexOf(store.dailyNewCount).coerceAtLeast(0),
                modifier = Modifier.fillMaxWidth(),
            ) { store.updateDailyNewCount(listOf(10, 20, 30)[it]) }
        }

        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text("背词范围", fontSize = 17.sp, fontWeight = FontWeight.Bold, color = InkDark)
                Spacer(Modifier.weight(1f))
                Text(
                    "${store.wordFilter.label}  ${if (showFilterList) "▲" else "▼"}",
                    fontSize = 15.sp,
                    color = BrandTeal,
                    modifier = Modifier.clickable { showFilterList = !showFilterList },
                )
            }
            if (showFilterList) {
                WordFilter.entries.forEach { filter ->
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable {
                                store.updateWordFilter(filter)
                                showFilterList = false
                            }
                            .padding(vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            filter.label,
                            fontSize = 16.sp,
                            color = if (filter == store.wordFilter) BrandTeal else InkDark,
                            fontWeight = if (filter == store.wordFilter) FontWeight.Bold else FontWeight.Normal,
                        )
                        Spacer(Modifier.weight(1f))
                        if (filter == store.wordFilter) Text("✓", color = BrandTeal, fontSize = 16.sp)
                    }
                    ThinDivider()
                }
            }
        }

        Text(
            "统计：已学 ${store.learnedCount} 词 · 已掌握 ${store.masteredCount} 词 · 待复习 ${store.dueCount} 词",
            fontSize = 14.sp,
            color = InkGray,
        )
        Spacer(Modifier.height(16.dp))
    }
}

@Composable
private fun WordHeader(word: VocabWord, showWord: Boolean, speak: (String, Boolean) -> Unit) {
    Column(
        modifier = Modifier.fillMaxWidth(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (showWord) {
            Text(word.word, fontSize = 46.sp, fontWeight = FontWeight.Bold, color = InkDark)
            if (word.phonetic.isNotEmpty()) {
                Text("/${word.phonetic}/", fontSize = 18.sp, color = InkGray)
            }
        }
        StarsRow(word.stars)
        OutlinedChip("🔊 听发音") { speak(word.word, false) }
    }
}

@Composable
private fun CardMode(word: VocabWord, speak: (String, Boolean) -> Unit, onAnswer: (Boolean) -> Unit) {
    var revealed by remember(word.id) { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
        WordHeader(word, showWord = true, speak = speak)
        if (revealed) {
            Text(
                word.translation,
                fontSize = 28.sp,
                fontWeight = FontWeight.Bold,
                color = InkDark,
                textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth(),
            )
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                SecondaryButton("记不住", modifier = Modifier.weight(1f)) { onAnswer(false) }
                PrimaryButton("认识", modifier = Modifier.weight(1f)) { onAnswer(true) }
            }
        } else {
            PrimaryButton("看意思", modifier = Modifier.fillMaxWidth()) { revealed = true }
        }
    }
}

@Composable
private fun QuizMode(
    store: AppStore,
    word: VocabWord,
    speak: (String, Boolean) -> Unit,
    onAnswer: (Boolean) -> Unit,
) {
    val options = remember(word.id, store.words) {
        val pool = store.sourceWords.filter { it.id != word.id && it.translation != word.translation }
        (pool.shuffled().take(3) + word).shuffled()
    }
    var picked by remember(word.id) { mutableStateOf<String?>(null) }
    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        WordHeader(word, showWord = true, speak = speak)
        Text("选出正确的意思：", fontSize = 16.sp, color = InkGray)
        options.forEach { option ->
            val isPicked = picked == option.id
            val isCorrect = option.id == word.id
            val borderColor = when {
                picked == null -> LineGray
                isCorrect -> CorrectGreen
                isPicked -> WrongRed
                else -> LineGray
            }
            val textColor = when {
                picked == null -> InkDark
                isCorrect -> CorrectGreen
                isPicked -> WrongRed
                else -> InkGray
            }
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .border(1.5.dp, borderColor, RoundedCornerShape(12.dp))
                    .clickable(enabled = picked == null) { picked = option.id }
                    .padding(horizontal = 16.dp, vertical = 14.dp)
            ) {
                Text(option.translation, fontSize = 18.sp, color = textColor)
            }
        }
        if (picked != null) {
            Text(
                if (picked == word.id) "✓ 答对了" else "✗ 正确答案：${word.translation}",
                fontSize = 16.sp,
                fontWeight = FontWeight.Bold,
                color = if (picked == word.id) CorrectGreen else WrongRed,
            )
            PrimaryButton("下一个", modifier = Modifier.fillMaxWidth()) {
                onAnswer(picked == word.id)
            }
        }
    }
}

@Composable
private fun SpellMode(word: VocabWord, speak: (String, Boolean) -> Unit, onAnswer: (Boolean) -> Unit) {
    var input by remember(word.id) { mutableStateOf("") }
    var state by remember(word.id) { mutableStateOf(WordState.PENDING) }
    var judged by remember(word.id) { mutableStateOf(false) }

    fun judge() {
        if (judged) return
        judged = true
        state = if (input.trim().lowercase() == word.word.lowercase()) {
            WordState.CORRECT
        } else {
            WordState.WRONG
        }
        speak(word.word, false)
    }

    Column(
        verticalArrangement = Arrangement.spacedBy(20.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            word.translation,
            fontSize = 30.sp,
            fontWeight = FontWeight.Bold,
            color = InkDark,
            textAlign = TextAlign.Center,
        )
        StarsRow(word.stars)
        OutlinedChip("🔊 听发音") { speak(word.word, false) }

        // 拼写输入：无背景，只留横线，整词红绿
        val textColor = when (state) {
            WordState.CORRECT -> CorrectGreen
            WordState.WRONG -> WrongRed
            WordState.PENDING -> InkDark
        }
        val underlineColor = when (state) {
            WordState.CORRECT -> CorrectGreen
            WordState.WRONG -> WrongRed
            WordState.PENDING -> BrandTeal
        }
        Column(modifier = Modifier.width(maxOf(160, word.word.length * 20 + 40).dp)) {
            BasicTextField(
                value = input,
                onValueChange = { if (!judged) input = it.trim() },
                modifier = Modifier
                    .fillMaxWidth()
                    .height(56.dp)
                    .padding(horizontal = 6.dp),
                textStyle = TextStyle(
                    color = textColor,
                    fontSize = 28.sp,
                    fontWeight = FontWeight.SemiBold,
                    textAlign = TextAlign.Center,
                ),
                singleLine = true,
                cursorBrush = SolidColor(BrandTeal),
                keyboardOptions = KeyboardOptions(
                    capitalization = KeyboardCapitalization.None,
                    autoCorrectEnabled = false,
                    keyboardType = KeyboardType.Ascii,
                    imeAction = ImeAction.Done,
                ),
                keyboardActions = KeyboardActions(onDone = { judge() }),
            )
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 4.dp)
                    .height(3.dp)
                    .background(underlineColor, RoundedCornerShape(2.dp))
            )
        }

        if (!judged) {
            PrimaryButton("检查", modifier = Modifier.fillMaxWidth(), enabled = input.isNotEmpty()) { judge() }
        } else {
            Text(
                if (state == WordState.CORRECT) "✓ 拼对了" else "✗ 正确拼写：${word.word}",
                fontSize = 17.sp,
                fontWeight = FontWeight.Bold,
                color = if (state == WordState.CORRECT) CorrectGreen else WrongRed,
            )
            PrimaryButton("下一个", modifier = Modifier.fillMaxWidth()) {
                onAnswer(state == WordState.CORRECT)
            }
        }
    }
}
