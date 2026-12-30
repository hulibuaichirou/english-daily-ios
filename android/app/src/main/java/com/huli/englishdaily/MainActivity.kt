package com.huli.englishdaily

import android.os.Bundle
import android.speech.tts.TextToSpeech
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.util.Locale

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            EnglishDailyTheme {
                AppRoot()
            }
        }
    }
}

enum class Tab(val label: String, val icon: String) {
    PRACTICE("练习", "💬"),
    VOCAB("背单词", "📖"),
    COURSE("课程", "▶️"),
    WRONG("错句本", "📝"),
    SETTINGS("设置", "⚙️"),
}

sealed class Overlay {
    data class LessonPractice(val lesson: Lesson) : Overlay()
    data class WrongPractice(val sentences: List<SentenceItem>) : Overlay()
    data class OnlinePractice(val sentences: List<SentenceItem>) : Overlay()
    data object OnlineList : Overlay()
    data object Dictionary : Overlay()
}

@Composable
fun AppRoot() {
    val context = LocalContext.current
    val store = remember { AppStore(context.applicationContext) }
    val scope = rememberCoroutineScope()

    var tts by remember { mutableStateOf<TextToSpeech?>(null) }
    var ttsReady by remember { mutableStateOf(false) }
    DisposableEffect(Unit) {
        val engine = TextToSpeech(context.applicationContext) { status ->
            if (status == TextToSpeech.SUCCESS) {
                ttsReady = true
            }
        }
        tts = engine
        onDispose {
            engine.stop()
            engine.shutdown()
        }
    }
    val speak: (String, Boolean) -> Unit = remember(tts, ttsReady) {
        { text, slow ->
            val engine = tts
            if (engine != null && ttsReady) {
                engine.language = Locale.US
                engine.setSpeechRate(if (slow) 0.65f else 0.95f)
                engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, "english-daily")
            }
        }
    }

    LaunchedEffect(Unit) {
        store.loadCachedLibrary(scope)
        store.startNetworkMonitor(scope)
    }

    var tab by remember { mutableStateOf(Tab.PRACTICE) }
    var overlay by remember { mutableStateOf<Overlay?>(null) }

    BackHandler(enabled = overlay != null) {
        overlay = when (overlay) {
            is Overlay.OnlinePractice -> Overlay.OnlineList
            else -> null
        }
    }

    Scaffold(
        containerColor = Color.White,
        bottomBar = {
            if (overlay == null) {
                BottomBar(tab) { tab = it }
            }
        },
    ) { padding ->
        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .background(Color.White)
        ) {
            when (val current = overlay) {
                null -> when (tab) {
                    Tab.PRACTICE -> HomeScreen(store, speak) { overlay = Overlay.OnlineList }
                    Tab.VOCAB -> VocabScreen(store, speak)
                    Tab.COURSE -> CourseScreen(store) { overlay = Overlay.LessonPractice(it) }
                    Tab.WRONG -> WrongBookScreen(store) { overlay = Overlay.WrongPractice(it) }
                    Tab.SETTINGS -> SettingsScreen(store) { overlay = Overlay.Dictionary }
                }
                is Overlay.LessonPractice -> OverlayPage(
                    title = "第 ${current.lesson.id} 课 · ${current.lesson.title}",
                    onBack = { overlay = null },
                ) {
                    key(current.lesson.id) {
                        PracticeScreen(
                            store = store,
                            title = "第 ${current.lesson.id} 课 · ${current.lesson.title}",
                            sentences = current.lesson.sentences,
                            lesson = current.lesson,
                            speak = speak,
                        )
                    }
                }
                is Overlay.WrongPractice -> OverlayPage(
                    title = "错句重练",
                    onBack = { overlay = null },
                ) {
                    key(current.sentences.map { it.id }.joinToString()) {
                        PracticeScreen(
                            store = store,
                            title = "错句重练",
                            sentences = current.sentences,
                            isWrongPractice = true,
                            speak = speak,
                        )
                    }
                }
                is Overlay.OnlinePractice -> OverlayPage(
                    title = "在线句子练习",
                    onBack = { overlay = Overlay.OnlineList },
                ) {
                    key(current.sentences.map { it.id }.joinToString()) {
                        PracticeScreen(
                            store = store,
                            title = "在线句子练习",
                            sentences = current.sentences,
                            speak = speak,
                        )
                    }
                }
                Overlay.OnlineList -> OverlayPage(
                    title = "在线句子",
                    onBack = { overlay = null },
                ) {
                    OnlineSentencesScreen(store) { overlay = Overlay.OnlinePractice(it) }
                }
                Overlay.Dictionary -> OverlayPage(
                    title = "在线查词",
                    onBack = { overlay = null },
                ) {
                    DictionaryScreen(store, speak)
                }
            }
        }
    }
}

@Composable
private fun OverlayPage(title: String, onBack: () -> Unit, content: @Composable () -> Unit) {
    Column(modifier = Modifier.fillMaxSize()) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                "‹ 返回",
                fontSize = 17.sp,
                color = BrandTeal,
                fontWeight = FontWeight.SemiBold,
                modifier = Modifier
                    .clickable { onBack() }
                    .padding(horizontal = 8.dp, vertical = 6.dp),
            )
            Text(title, fontSize = 17.sp, fontWeight = FontWeight.Bold, color = InkDark)
        }
        ThinDivider()
        Box(modifier = Modifier.weight(1f)) { content() }
    }
}

@Composable
private fun BottomBar(selected: Tab, onSelect: (Tab) -> Unit) {
    Column {
        ThinDivider()
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(Color.White)
                .padding(vertical = 6.dp),
        ) {
            Tab.entries.forEach { item ->
                val isSelected = item == selected
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .clickable { onSelect(item) }
                        .padding(vertical = 4.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(2.dp),
                ) {
                    Text(item.icon, fontSize = 20.sp)
                    Text(
                        item.label,
                        fontSize = 12.sp,
                        color = if (isSelected) BrandTeal else InkGray,
                        fontWeight = if (isSelected) FontWeight.Bold else FontWeight.Normal,
                    )
                }
            }
        }
    }
}
