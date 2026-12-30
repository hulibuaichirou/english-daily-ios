# HI说英语 · 安卓版

iOS 版「HI说英语」2.1.2 的安卓移植，Kotlin + Jetpack Compose，单 Activity。
包名 `com.huli.englishdaily`，版本 2.1.2（versionCode 5），minSdk 26，targetSdk 34。

## 功能（与 iOS 2.1.2 对齐）

- 底部五页签：练习 / 背单词 / 课程 / 错句本 / 设置，白底简洁大字，深青主色 + 橙点缀。
- 练习：打开就是题目，上方大字中文、下方一词一空打字（无背景、只留横线，
  整词字母对绿错红，红词重打全绿过关），听发音（系统 TTS 英文）、慢速听、
  提示、先看一遍、今日进度、连续打卡、在线句子入口。
- 课程：30 课 240 句（由 iOS CourseData.swift 脚本转换），编号圆 + 课名 + 完成状态，点击进练习。
- 背单词：联网下载柯林斯星级词库（约 13,633 词，jsDelivr 主地址 + GitHub raw 备用，
  下载后缓存离线可用），内置 94 个起步词；卡片 / 四选一 / 拼写三种模式，
  每日新词 10/20/30，间隔复习（1/3/7/15/30 天），星级与考试标签筛选。
- 在线句子：Tatoeba 拉中英对照句缓存（上限 500 句，CC BY 2.0 FR 标注作者）。
- 联网同步在「设置」里：在线/离线状态、词库词数、在线句缓存、上次同步、立即同步；
  打开 app 及断网恢复联网时自动同步（词库未下载自动下、在线句少于 100 自动补），离线安静用缓存。
- 错句本、在线查词（dictionaryapi.dev）、进度持久化（SharedPreferences + 词库文件缓存）。

## 云端编译（GitHub Actions）

本地不需要 Android SDK。本项目放在仓库 `english-daily-ios` 的 `android/` 目录，
workflow 新增 `build-android` job（ubuntu + JDK 17 + Gradle 8.7）跑 `gradle assembleDebug`，
产出 debug 签名 APK，可直接安装（不上架，不需要证书）。
图标 png 不进仓库（文本推送限制），workflow 编译前用 `tools/make_icons.py`
从同仓库 iOS 图标 base64（`../Assets.xcassets/AppIcon.appiconset/icon-1024.png.b64`）
生成各尺寸 mipmap + adaptive icon 前景。

本地有 Android Studio 时也可直接打开本目录运行；图标已生成好在 `app/src/main/res/mipmap-*`。
重新生成图标：`python3 tools/make_icons.py --png <icon-1024.png>`（需 Pillow）。

## 数据来源

- 单词词库：cd155/collins-vocabulary（数据来自 ECDICT，MIT 许可）
- 在线句子：Tatoeba（CC BY 2.0 FR）
- 在线查词：dictionaryapi.dev
