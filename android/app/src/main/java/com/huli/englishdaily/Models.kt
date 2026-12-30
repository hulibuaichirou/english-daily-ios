package com.huli.englishdaily

data class SentenceItem(
    val id: String,
    val zh: String,
    val en: String,
    val sourceName: String? = null,
    val sourceAuthor: String? = null,
) {
    val words: List<String>
        get() = en.split(" ").map { it.trim('.', ',', '?', '!') }

    val endPunctuation: String
        get() = en.lastOrNull()?.takeIf { it in ".?!" }?.toString() ?: ""
}

data class Lesson(
    val id: Int,
    val title: String,
    val scene: String,
    val sentences: List<SentenceItem>,
)

enum class StudyMode(val label: String) {
    LIGHT("轻量"),
    FULL("完整");

    val sentenceLimit: Int get() = if (this == LIGHT) 4 else Int.MAX_VALUE
}

/** 词库中的一个单词。字段来自 cd155/collins-vocabulary（数据来自 ECDICT，MIT 许可）。 */
data class VocabWord(
    val word: String,
    val stars: Int,
    val phonetic: String,
    val translation: String,
    val tags: List<String> = emptyList(),
    val bnc: Int = 0,
    val frq: Int = 0,
) {
    val id: String get() = word.lowercase()
}

data class WordProgress(
    var level: Int = 0,
    var dueAt: Long = System.currentTimeMillis(),
    var firstSeenAt: Long = 0L,
    var correctCount: Int = 0,
    var wrongCount: Int = 0,
)

enum class WordFilter(val label: String) {
    COMMON("常用词（5星+4星）"),
    STAR5("5星最常用"),
    STAR4("4星"),
    STAR3("3星"),
    STAR2("2星"),
    STAR1("1星"),
    ZK("中考"),
    GK("高考"),
    CET4("大学四级"),
    CET6("大学六级"),
    KY("考研"),
    TOEFL("托福"),
    IELTS("雅思");

    fun matches(word: VocabWord): Boolean = when (this) {
        COMMON -> word.stars >= 4
        STAR5 -> word.stars == 5
        STAR4 -> word.stars == 4
        STAR3 -> word.stars == 3
        STAR2 -> word.stars == 2
        STAR1 -> word.stars == 1
        ZK -> "zk" in word.tags
        GK -> "gk" in word.tags
        CET4 -> "cet4" in word.tags
        CET6 -> "cet6" in word.tags
        KY -> "ky" in word.tags
        TOEFL -> "toefl" in word.tags
        IELTS -> "ielts" in word.tags
    }
}
