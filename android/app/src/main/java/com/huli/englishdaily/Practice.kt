package com.huli.englishdaily

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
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
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay

enum class WordState { PENDING, CORRECT, WRONG }

/**
 * 练习页：上方大字中文，下方一词一空打字。
 * 打字区无背景填充，只留底部横线；整词字母对绿错红，红词重打，全绿过关。
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun PracticeScreen(
    store: AppStore,
    title: String,
    sentences: List<SentenceItem>,
    lesson: Lesson? = null,
    isWrongPractice: Boolean = false,
    compactHeader: Boolean = false,
    speak: (String, Boolean) -> Unit,
    footer: (@Composable () -> Unit)? = null,
) {
    var sentenceIndex by remember { mutableIntStateOf(0) }
    val inputs = remember { mutableStateListOf<String>() }
    val states = remember { mutableStateListOf<WordState>() }
    var focusedIndex by remember { mutableStateOf<Int?>(null) }
    var hintUsed by remember { mutableStateOf(false) }
    var hadWrong by remember { mutableStateOf(false) }
    val hintLevels = remember { mutableMapOf<Int, Int>() }
    var hintMessage by remember { mutableStateOf("") }
    var showAnswer by remember { mutableStateOf(false) }
    var passedCurrent by remember { mutableStateOf(false) }
    var finished by remember { mutableStateOf(false) }
    val keyboard = LocalSoftwareKeyboardController.current

    val sentence = sentences.getOrNull(sentenceIndex)
    val focusRequesters = remember(sentence?.id, sentenceIndex) {
        List(sentence?.words?.size ?: 0) { FocusRequester() }
    }

    fun normalize(text: String): String =
        text.trim().trim('.', ',', '?', '!').lowercase()

    fun resetSentence() {
        val current = sentences.getOrNull(sentenceIndex) ?: return
        inputs.clear()
        inputs.addAll(List(current.words.size) { "" })
        states.clear()
        states.addAll(List(current.words.size) { WordState.PENDING })
        hintUsed = false
        hadWrong = false
        hintLevels.clear()
        hintMessage = ""
        showAnswer = false
        passedCurrent = false
    }

    fun focusAt(index: Int) {
        focusedIndex = index
        runCatching { focusRequesters.getOrNull(index)?.requestFocus() }
    }

    fun focusNext(after: Int) {
        val current = sentences.getOrNull(sentenceIndex) ?: return
        for (next in after + 1 until current.words.size) {
            if (states.getOrNull(next) != WordState.CORRECT) {
                focusAt(next)
                return
            }
        }
        for (next in 0 until after) {
            if (states.getOrNull(next) != WordState.CORRECT) {
                focusAt(next)
                return
            }
        }
    }

    fun passCurrent(current: SentenceItem) {
        passedCurrent = true
        focusedIndex = null
        keyboard?.hide()
        val clean = !hadWrong && !hintUsed
        if (clean) {
            if (isWrongPractice) store.removeWrong(current)
        } else if (!isWrongPractice) {
            store.addWrong(current)
        }
        speak(current.en, false)
    }

    fun judge(index: Int) {
        val current = sentences.getOrNull(sentenceIndex) ?: return
        if (index !in inputs.indices || index !in states.indices) return
        if (states[index] == WordState.CORRECT) return
        val answer = normalize(inputs[index])
        if (answer.isEmpty()) {
            focusNext(index)
            return
        }
        if (answer == normalize(current.words[index])) {
            states[index] = WordState.CORRECT
            if (states.all { it == WordState.CORRECT }) passCurrent(current) else focusNext(index)
        } else {
            states[index] = WordState.WRONG
            hadWrong = true
            focusNext(index)
        }
    }

    fun judgeAll(current: SentenceItem) {
        for (index in current.words.indices) {
            if (index !in states.indices || states[index] == WordState.CORRECT) continue
            val answer = normalize(inputs.getOrElse(index) { "" })
            if (answer.isNotEmpty() && answer == normalize(current.words[index])) {
                states[index] = WordState.CORRECT
            } else {
                states[index] = WordState.WRONG
                hadWrong = true
            }
        }
        if (states.all { it == WordState.CORRECT }) {
            passCurrent(current)
        } else {
            val firstWrong = states.indexOfFirst { it == WordState.WRONG }
            if (firstWrong >= 0) focusAt(firstWrong)
        }
    }

    fun giveHint(current: SentenceItem) {
        val index = states.indexOfFirst { it != WordState.CORRECT }
        if (index < 0) return
        hintUsed = true
        val level = (hintLevels[index] ?: 0) + 1
        hintLevels[index] = level
        val word = current.words[index]
        hintMessage = if (level == 1) {
            "提示：第 ${index + 1} 个词的首字母是 ${word.firstOrNull() ?: ""}，一共 ${word.length} 个字母。"
        } else {
            "提示：第 ${index + 1} 个词是 $word。"
        }
        focusAt(index)
    }

    fun nextSentence() {
        if (sentenceIndex + 1 >= sentences.size) {
            finished = true
            focusedIndex = null
            keyboard?.hide()
            if (lesson != null) store.completeLesson(lesson) else store.recordCheckin()
        } else {
            sentenceIndex++
        }
    }

    LaunchedEffect(sentenceIndex, sentences) {
        if (!finished) {
            resetSentence()
            delay(150)
            if (sentences.isNotEmpty()) focusAt(0)
        }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 20.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(18.dp),
    ) {
        Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            if (!compactHeader) {
                Text(title, fontSize = 20.sp, fontWeight = FontWeight.Bold, color = InkDark)
            }
            Spacer(Modifier.weight(1f))
            if (sentences.isNotEmpty() && !finished) {
                Text(
                    "第 ${sentenceIndex + 1} / ${sentences.size} 句",
                    fontSize = 15.sp,
                    color = InkGray,
                )
            }
        }

        when {
            finished -> {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(vertical = 36.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    Text("🎉", fontSize = 44.sp)
                    Text(
                        if (isWrongPractice) "错句重练完成！" else "这一课学完了！",
                        fontSize = 24.sp,
                        fontWeight = FontWeight.Bold,
                        color = InkDark,
                    )
                    Text(
                        "连续打卡 ${store.streak} 天，已完成 ${store.completedLessons.size} / ${CourseData.lessons.size} 课，错句本里还有 ${store.wrongIDs.size} 句。",
                        fontSize = 16.sp,
                        color = InkGray,
                        textAlign = TextAlign.Center,
                    )
                    SecondaryButton("再练一遍") {
                        finished = false
                        sentenceIndex = 0
                        resetSentence()
                    }
                }
            }
            sentence == null -> Text("这里还没有句子。", color = InkGray, fontSize = 16.sp)
            else -> {
                Text(
                    sentence.zh,
                    fontSize = 30.sp,
                    fontWeight = FontWeight.Bold,
                    color = InkDark,
                    lineHeight = 38.sp,
                )
                if (sentence.sourceName != null) {
                    Text(
                        if (!sentence.sourceAuthor.isNullOrEmpty()) {
                            "来源：${sentence.sourceName} · 作者 ${sentence.sourceAuthor} · CC BY 2.0 FR"
                        } else {
                            "来源：${sentence.sourceName} · CC BY 2.0 FR"
                        },
                        fontSize = 12.sp,
                        color = InkGray,
                    )
                }

                if (inputs.size == sentence.words.size) {
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        sentence.words.forEachIndexed { index, word ->
                            WordBlank(
                                value = inputs[index],
                                state = states.getOrElse(index) { WordState.PENDING },
                                isFocused = focusedIndex == index,
                                answerLength = word.length,
                                focusRequester = focusRequesters.getOrNull(index),
                                onValueChange = { raw ->
                                    if (raw.contains(' ') || raw.contains('\n')) {
                                        inputs[index] = raw.substringBefore(' ').substringBefore('\n')
                                        judge(index)
                                    } else {
                                        inputs[index] = raw
                                        if (states.getOrNull(index) == WordState.WRONG) {
                                            states[index] = WordState.PENDING
                                        }
                                    }
                                },
                                onFocus = {
                                    focusedIndex = index
                                    if (states.getOrNull(index) == WordState.WRONG) {
                                        states[index] = WordState.PENDING
                                    }
                                },
                                onImeAction = { judge(index) },
                            )
                        }
                        if (sentence.endPunctuation.isNotEmpty()) {
                            Box(
                                modifier = Modifier.height(58.dp),
                                contentAlignment = Alignment.Center,
                            ) {
                                Text(
                                    sentence.endPunctuation,
                                    fontSize = 26.sp,
                                    fontWeight = FontWeight.Bold,
                                    color = InkDark,
                                )
                            }
                        }
                    }
                }

                when {
                    passedCurrent -> Text(
                        "✓ 全对了，这句过关！",
                        fontSize = 17.sp,
                        fontWeight = FontWeight.Bold,
                        color = CorrectGreen,
                    )
                    states.contains(WordState.WRONG) -> Text(
                        "红色的词填错了，点进去重新打。",
                        fontSize = 15.sp,
                        color = WrongRed,
                    )
                    else -> Text(
                        "一个单词一个空，填完按空格跳到下一个。",
                        fontSize = 15.sp,
                        color = InkGray,
                    )
                }

                if (hintMessage.isNotEmpty()) {
                    Text(hintMessage, fontSize = 15.sp, color = AccentOrange)
                }

                if (showAnswer) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(Color(0xFFF2F4F3), RoundedCornerShape(12.dp))
                            .padding(12.dp),
                        verticalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        Text("答案对照", fontSize = 12.sp, color = InkGray)
                        Text(sentence.en, fontSize = 20.sp, fontWeight = FontWeight.Bold, color = InkDark)
                        Text(sentence.zh, fontSize = 15.sp, color = InkGray)
                    }
                }

                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    SecondaryButton("🔊 听发音", modifier = Modifier.weight(1f)) {
                        speak(sentence.en, false)
                    }
                    if (passedCurrent) {
                        PrimaryButton(
                            if (sentenceIndex + 1 >= sentences.size) "完成" else "下一句",
                            modifier = Modifier.weight(1.4f),
                        ) { nextSentence() }
                    } else {
                        PrimaryButton("检查", modifier = Modifier.weight(1.4f)) {
                            judgeAll(sentence)
                        }
                    }
                }

                Row(horizontalArrangement = Arrangement.spacedBy(24.dp)) {
                    Text(
                        "慢速听",
                        color = BrandTeal,
                        fontSize = 15.sp,
                        modifier = Modifier.clickable { speak(sentence.en, true) },
                    )
                    Text(
                        "提示",
                        color = if (passedCurrent) InkGray else BrandTeal,
                        fontSize = 15.sp,
                        modifier = Modifier.clickable(enabled = !passedCurrent) { giveHint(sentence) },
                    )
                    Text(
                        if (showAnswer) "收起答案" else "先看一遍",
                        color = BrandTeal,
                        fontSize = 15.sp,
                        modifier = Modifier.clickable {
                            if (!showAnswer) hintUsed = true
                            showAnswer = !showAnswer
                        },
                    )
                }

                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(
                        "已练 ${sentenceIndex + if (passedCurrent) 1 else 0} / ${sentences.size} 句",
                        fontSize = 13.sp,
                        color = InkGray,
                        modifier = Modifier.fillMaxWidth(),
                        textAlign = TextAlign.Center,
                    )
                    LinearProgressIndicator(
                        progress = {
                            if (sentences.isEmpty()) 0f
                            else (sentenceIndex + if (passedCurrent) 1 else 0).toFloat() / sentences.size
                        },
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(5.dp),
                        color = BrandTeal,
                        trackColor = LineGray,
                    )
                }
            }
        }

        footer?.invoke()
        Spacer(Modifier.height(16.dp))
    }
}

/** 一个单词一个空：无背景色，只留底部横线，整词字母变色。 */
@Composable
fun WordBlank(
    value: String,
    state: WordState,
    isFocused: Boolean,
    answerLength: Int,
    focusRequester: FocusRequester?,
    onValueChange: (String) -> Unit,
    onFocus: () -> Unit,
    onImeAction: () -> Unit,
) {
    val textColor = when (state) {
        WordState.CORRECT -> CorrectGreen
        WordState.WRONG -> WrongRed
        WordState.PENDING -> InkDark
    }
    val underlineColor = when (state) {
        WordState.CORRECT -> CorrectGreen
        WordState.WRONG -> WrongRed
        WordState.PENDING -> if (isFocused) BrandTeal else LineGray
    }
    val width = maxOf(74, answerLength * 17 + 32).dp
    Column(modifier = Modifier.width(width)) {
        BasicTextField(
            value = value,
            onValueChange = onValueChange,
            modifier = Modifier
                .fillMaxWidth()
                .height(48.dp)
                .then(if (focusRequester != null) Modifier.focusRequester(focusRequester) else Modifier)
                .onFocusChanged { if (it.isFocused) onFocus() }
                .padding(horizontal = 6.dp),
            textStyle = TextStyle(
                color = textColor,
                fontSize = 25.sp,
                fontWeight = FontWeight.SemiBold,
            ),
            singleLine = true,
            cursorBrush = SolidColor(BrandTeal),
            keyboardOptions = KeyboardOptions(
                capitalization = KeyboardCapitalization.None,
                autoCorrectEnabled = false,
                keyboardType = KeyboardType.Ascii,
                imeAction = ImeAction.Next,
            ),
            keyboardActions = KeyboardActions(onNext = { onImeAction() }, onDone = { onImeAction() }),
        )
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 4.dp)
                .height(3.dp)
                .background(underlineColor, RoundedCornerShape(2.dp))
        )
        Spacer(Modifier.height(7.dp))
    }
}
