import AppKit
import ObjectiveC

// MARK: - Appearance (light / dark), whole app

enum Theme {
    /// 0 = follow system, 1 = light, 2 = dark
    static var mode: Int {
        get { UserDefaults.standard.integer(forKey: "appearanceMode") }
        set { UserDefaults.standard.set(newValue, forKey: "appearanceMode"); apply() }
    }
    static let changed = Notification.Name("OrdCatThemeChanged")
    private static var watch: NSKeyValueObservation?

    static func apply() {
        switch mode {
        case 1: NSApp.appearance = NSAppearance(named: .aqua)
        case 2: NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
        NotificationCenter.default.post(name: changed, object: nil)
    }
    /// Also follow the system switching between light and dark while we run.
    static func start() {
        apply()
        watch = NSApp.observe(\.effectiveAppearance, options: [.new]) { _, _ in
            DispatchQueue.main.async { NotificationCenter.default.post(name: changed, object: nil) }
        }
    }
    static var isDark: Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
    /// Text colour inside the cat's bubble.
    static var fg: NSColor { isDark ? .white : NSColor(calibratedWhite: 0.08, alpha: 1) }
    static var bubbleAppearance: NSAppearance? { NSAppearance(named: isDark ? .vibrantDark : .vibrantLight) }
}

// MARK: - Interface language (中文 / English), whole app

enum L10n {
    static let changed = Notification.Name("OrdCatLanguageChanged")
    static var english: Bool {
        get { UserDefaults.standard.string(forKey: "uiLanguage") == "en" }
        set { UserDefaults.standard.set(newValue ? "en" : "zh", forKey: "uiLanguage") }
    }

    static let en: [String: String] = [
        "高级设置": "Advanced",
        "外观与语言": "Appearance & language",
        "切换语言后重启 OrdCat 生效。": "Language changes take effect after restarting OrdCat.",
        "还没设置模型哦～右键点我 → 设置 → 模型，填上你自己的模型地址、Key 和模型名，就能和我聊天啦。": "No model set up yet~ Right-click me → Settings → Model and enter your own model address, key and model name, then we can chat.",
        "反馈": "Feedback",
        "先在 设置 → 模型 填上你自己的模型地址、Key 和模型名（本地 Ollama 不用 Key），我们就能聊天啦。": "First enter your own model address, key and model name in Settings → Model (local Ollama needs no key), then we can chat.",
        "去设置模型": "Set up model",
        "MiniMax · 国际站": "MiniMax · International",
        "小猫会读这个页面上的文字来回答你（密码框不会读，隐私信息会先打码）": "The cat reads this page's text to answer you (password fields are never read, private info is masked)",
        "没有权限写入「应用程序」文件夹，请用管理员账户登录后再试。": "No permission to write to the Applications folder. Sign in with an admin account and try again.",
        "有问题或建议，欢迎到 GitHub 提 Issue。": "Questions or ideas? Open an issue on GitHub.",
        "💬 提交反馈": "💬 Send feedback",
        "  ⚙︎  设置": "  ⚙︎  Settings",
        "说话": "Talking",
        "开启语音对话": "Voice chat",
        "按快捷键或 🎤 和小猫说话": "Talk to the cat with the hotkey or 🎤",
        "打开对话时分享当前页面": "Share the current page when a chat opens",
        "气泡里点 ✕ 就不分享": "Click ✕ in the bubble to stop sharing",
        "陪伴": "Companion",
        "兼容模式": "Compatibility mode",
        "读不到选中内容时，自动复制再还原剪贴板": "If the selection can't be read, copy it and restore the clipboard",
        "权限": "Permissions",
        "需要时看图片和视频画面": "Look at images and video when needed",
        "只在你提问时截这个窗口": "Only captures this window when you ask",
        "看视频时顺便听 6 秒声音": "Listen to 6 seconds of audio for videos",
        "用「听写」转成文字": "Transcribed with Dictation",
        "开启桌面感知": "Desktop perception",
        "回答时参考你屏幕上的内容": "Answers use what's on your screen",
        "读不到文字时用 OCR 识别": "Use OCR when text can't be read",
        "需要「屏幕录制」权限": "Needs Screen Recording permission",
        "提问时附带当前窗口截图": "Attach a screenshot of the current window",
        "需要识图模型": "Needs a vision model",
        "云端声音": "Cloud voice",
        "更新": "Updates",
        "签名与授权": "Signing & permissions",
        "更新内容": "What's new",
        "信号": "Signals",
        "方式": "Method",
        "语速": "Speed",
        "音调": "Pitch",
        "快捷键": "Hotkey",
        "记忆保留": "Keep memory",
        "永久": "Forever",
        "排除应用": "Excluded apps",
        "名称": "Name",
        "Bundle ID，用逗号分隔，例如 com.tencent.xinWeChat": "Bundle IDs, comma separated, e.g. com.tencent.xinWeChat",
        "Groq Qwen3.8 看图（可用同一个 Groq Key）": "Groq Qwen3.8 vision (same Groq key works)",
        "Groq Whisper Turbo（可用同一个 Groq Key）": "Groq Whisper Turbo (same Groq key works)",
        "Ollama 本地 qwen2.5vl（离线）": "Ollama local qwen2.5vl (offline)",
        "Ollama（本地离线）": "Ollama (local, offline)",
        "LM Studio（本地离线）": "LM Studio (local, offline)",
        "通义千问 · 阿里云百炼": "Qwen · Alibaba Cloud Model Studio",
        "智谱 GLM": "Zhipu GLM",
        "硅基流动 SiliconFlow": "SiliconFlow",
        "Kimi · 月之暗面": "Kimi · Moonshot AI",
        "豆包 · 火山方舟": "Doubao · Volcano Engine Ark",
        "Groq（极快，听写便宜）": "Groq (very fast, cheap transcription)",
        "Mistral（欧盟）": "Mistral (EU)",
        "OpenRouter（一个 Key 用几百个模型）": "OpenRouter (one key, hundreds of models)",
        "通义千问 · 国际站（新加坡）": "Qwen · International (Singapore)",
        "智谱 Z.ai · 国际站": "Z.ai · International",
        "Kimi · 国际站": "Kimi · International",
        "通义千问 Qwen3.7-Plus 看图（百炼）": "Qwen3.7-Plus vision (Model Studio)",
        "Mistral Small 看图（欧盟）": "Mistral Small vision (EU)",
        "OrdCat 设置 · v": "OrdCat Settings · v",
        "· 项目说明": "· Project notes",
        "↗ 完整对话": "↗ Full chat",
        "⌃ Control + ⌥ Option + 空格": "⌃ Control + ⌥ Option + Space",
        "⌘ Command + ⇧ Shift + 空格": "⌘ Command + ⇧ Shift + Space",
        "⌥ Option + 空格": "⌥ Option + Space",
        "▶︎ 系统声音试听中": "▶︎ Previewing system voice",
        "▶︎ 试听": "▶︎ Preview",
        "⚠️ 检查失败：": "⚠️ Check failed:",
        "⚠️ 还没授权「辅助功能」，选中文字提示暂时用不了": "⚠️ Accessibility not allowed yet, selection hints won't work",
        "⚪️ 未分享当前页面 · 点这里分享": "⚪️ Not sharing this page · click to share",
        "✅ 已保存": "✅ Saved",
        "✅ 已经是最新版本（线上最新 v": "✅ Up to date (latest online v",
        "✅ 已获得辅助功能权限": "✅ Accessibility permission granted",
        "✅ 看得到：": "✅ Can see:",
        "✅ 连接成功：": "✅ Connected:",
        "✏️  发起新对话": "✏️  New chat",
        "中文": "中文",
        "久坐 / 熬夜温柔提醒": "Gentle reminders for long sitting / late nights",
        "之前的聊天": "Earlier chats",
        "云端声音的 API Key（只存在本机钥匙串）": "Cloud voice API key (kept only in this Mac's keychain)",
        "云端声音需要对应服务的 API Key；失败时会自动改用系统声音。": "Cloud voices need that service's API key; falls back to the system voice on failure.",
        "云端服务": "Cloud service",
        "云端自然声音（更像真人）": "Natural cloud voice (more human)",
        "以后": "Later",
        "任何 OpenAI 兼容接口都能用。API Key 只保存在你 Mac 的钥匙串里。聊天模型只懂文字也没关系：图片会交给「看图」模型，声音交给「听写」。": "Any OpenAI-compatible API works. The API key is kept only in your Mac's keychain. Text-only chat models are fine: images go to the Vision model, audio to Dictation.",
        "保存": "Save",
        "修复授权": "Repair permissions",
        "全部分类": "All categories",
        "关于": "About",
        "关闭窗口": "Close window",
        "写下这个项目的背景、要求或偏好。在这个项目里的每个对话，小猫都会先看这段说明。": "Write this project's background, requirements or preferences. The cat reads this first in every chat of the project.",
        "分类 ▾": "Category ▾",
        "划选文字": "Selected text",
        "创作": "Creative",
        "删除": "Delete",
        "删除后无法恢复。": "This can't be undone.",
        "删除对话": "Delete chat",
        "删除正在看的这个对话（全部清空在左栏右键或设置里）": "Delete the chat you're viewing (clear all via right-click in the sidebar or Settings)",
        "去「声音」设置": "Go to Voice settings",
        "去修复": "Fix it",
        "发布页": "Releases",
        "取消": "Cancel",
        "只删项目": "Delete project only",
        "和 OrdCat 聊天 🐈‍⬛": "Chat with OrdCat 🐈‍⬛",
        "和小猫的对话": "Chat with the cat",
        "和小猫聊天": "Chat with the cat",
        "和小猫说点什么…（回车发送）": "Say something to the cat… (Enter to send)",
        "和聊天同一家可留空": "Leave empty if same as chat",
        "喵～想聊点什么？": "Meow~ what shall we talk about?",
        "喵～我能看到你正在看的页面，想问点什么？": "Meow~ I can see the page you're on. What would you like to ask?",
        "回答里指到的位置，在屏幕上高亮出来": "Highlight on screen the spots the answer points to",
        "声音": "Voice",
        "声音来源": "Voice source",
        "复制文字时提示": "Hint when I copy text",
        "外观": "Appearance",
        "好～我们聊你现在看的这个页面。": "OK~ let's talk about the page you're looking at.",
        "小猫": "Cat",
        "小猫说话的声音（系统声音或云端自然声音、语速、音调）在「声音」标签里设置。": "The cat's voice (system or natural cloud voice, speed, pitch) is set in the Voice tab.",
        "工作": "Work",
        "已经连续看屏幕 2 小时啦，喝口水、伸个懒腰歇一歇吧 🍵": "You've been looking at the screen for 2 hours. Drink some water and stretch 🍵",
        "帧 / 丢弃重复": "frames / dropped duplicates",
        "开一个新对话（⌘N）": "New chat (⌘N)",
        "当前会发给模型的上下文": "Context that will be sent to the model",
        "想在你选中文字时竖起耳朵，需要先授权「辅助功能」哦～": "To perk up when you select text, please allow “Accessibility” first~",
        "想更自然：系统设置 → 辅助功能 → 朗读内容 → 系统声音 → 管理声音，下载带「高级」或「增强」的中文声音（如 Lilian、Tingting 增强版），装好后在上面选。": "For a more natural voice: System Settings → Accessibility → Spoken Content → System Voice → Manage Voices, download a Premium or Enhanced voice, then pick it above.",
        "感知与记忆": "Perception & memory",
        "打开独立聊天窗口（聊天记录、发送图片和文件）": "Open the chat window (history, send images and files)",
        "打开聊天窗口": "Open chat window",
        "打开设置": "Open Settings",
        "按分类筛选": "Filter by category",
        "授权屏幕录制": "Allow Screen Recording",
        "授权成功啦～小猫重启一下马上生效 🐾": "Permission granted~ the cat will restart to apply it 🐾",
        "授权辅助功能": "Allow Accessibility",
        "接口地址": "API URL",
        "搜索聊天记录": "Search chats",
        "数据文件夹": "Data folder",
        "新对话": "New chat",
        "新话题开始啦，之前的聊天这次不带上。": "New topic started; earlier chats aren't included.",
        "新项目": "New project",
        "显示 / 隐藏小猫": "Show / hide the cat",
        "显示/隐藏左侧的对话和项目栏": "Show/hide the chats and projects sidebar",
        "显示全部对话": "Show all chats",
        "暂停朗读": "Pause reading",
        "更改分类": "Change category",
        "有新版本 v": "New version v",
        "服务商": "Provider",
        "本地 Ollama 可留空": "Leave empty for local Ollama",
        "本机保存的屏幕卡片、划选记录和实体都会删除，无法恢复。": "Screen cards, selections and entities saved on this Mac will be deleted. This can't be undone.",
        "本机苹果语音识别（离线、免费）": "On-device Apple speech recognition (offline, free)",
        "查看当前上下文": "View current context",
        "桌面感知": "Desktop perception",
        "检查更新": "Check for updates",
        "模型": "Model",
        "模型名称": "Model name",
        "正在检查…": "Checking…",
        "正在检查签名…": "Checking signature…",
        "正在测试…": "Testing…",
        "正在用这台 Mac 的签名重新签…": "Re-signing with this Mac's signature…",
        "正在请求云端声音…": "Requesting cloud voice…",
        "正在连接…": "Connecting…",
        "没听清呢，再说一次？🐾": "Didn't catch that, say it again? 🐾",
        "浅色": "Light",
        "测试听写": "Test dictation",
        "测试看图": "Test vision",
        "测试连接": "Test connection",
        "深色": "Dark",
        "清空": "Clear",
        "清空后无法恢复，小猫也会忘掉之前聊过的内容。": "This can't be undone; the cat will forget what you talked about.",
        "清空所有桌面记忆？": "Clear all desktop memory?",
        "清空所有聊天记录？": "Clear all chat history?",
        "清空聊天记录": "Clear chat history",
        "清空记忆": "Clear memory",
        "现在没有可以分享的页面，直接聊也可以～": "No page to share right now, we can just chat~",
        "理财": "Finance",
        "用在两个地方：你对小猫说话（⌃⌥空格 / 🎤），和看视频时听声音。本机识别完全离线；云端 Whisper 更准，会把录音发给你选的服务商。": "Used in two places: when you talk to the cat (⌃⌥Space / 🎤) and when listening to video audio. On-device is fully offline; cloud Whisper is more accurate and sends the recording to your chosen provider.",
        "用语音读出小猫的回复": "Read the cat's replies aloud",
        "看图模型名称": "Vision model name",
        "硅基流动 CosyVoice2（中文最自然）": "SiliconFlow CosyVoice2 (most natural Chinese)",
        "硅基流动 Qwen2.5-VL": "SiliconFlow Qwen2.5-VL",
        "硅基流动 SenseVoice（中文好）": "SiliconFlow SenseVoice (good for Chinese)",
        "移出项目": "Remove from project",
        "移到项目": "Move to project",
        "移除附件": "Remove attachment",
        "立即更新": "Update now",
        "立即重启": "Restart now",
        "系统声音": "System voice",
        "系统声音（离线、免费）": "System voice (offline, free)",
        "继续朗读": "Resume reading",
        "编程": "Coding",
        "网页": "Web",
        "聊天软件（微信、QQ…）按位置识别谁说了什么": "Chat apps (WeChat, QQ…): tell who said what by position",
        "自动检查更新（每 6 小时）": "Check for updates automatically (every 6 hours)",
        "自动（聊天模型会看图就用它，不会就用同服务商的看图模型）": "Auto (use the chat model if it can see images, otherwise the same provider's vision model)",
        "自动（选最自然的中文声音）": "Auto (most natural voice)",
        "自定义（OpenAI 兼容 /audio/speech）": "Custom (OpenAI-compatible /audio/speech)",
        "自定义（OpenAI 兼容 /audio/transcriptions）": "Custom (OpenAI-compatible /audio/transcriptions)",
        "自定义（OpenAI 兼容）": "Custom (OpenAI-compatible)",
        "记忆": "Memory",
        "设置": "Settings",
        "设置…": "Settings…",
        "语言": "Language",
        "语音对话": "Voice chat",
        "语音对话还没开哦～右键点我 → 小猫 → 开启语音对话。": "Voice chat isn't on~ right-click me → Cat → Turn on voice chat.",
        "语音识别模型名称": "Speech recognition model name",
        "说点什么…（回车发送，⌥+回车换行）": "Say something… (Enter to send, ⌥+Enter for new line)",
        "跟随系统": "System",
        "还没有对话记录": "No chat history yet",
        "还没检查过更新": "Haven't checked for updates yet",
        "这一版没能用本机固定签名，所以每次更新都要重新授权。可以在 设置 → 关于 点「修复授权」再试一次。": "This build couldn't use this Mac's fixed signature, so each update needs permissions again. Try “Repair permissions” in Settings → About.",
        "这个页面": "this page",
        "这次对话不分享这个页面": "Don't share this page in this chat",
        "这页": "this page",
        "连对话一起删": "Delete chats too",
        "退出": "Quit",
        "退出 OrdCat": "Quit OrdCat",
        "选中文字提示需要「辅助功能」权限：系统设置 → 隐私与安全性 → 辅助功能，打开 OrdCat。从 v0.2.8 起小猫用这台 Mac 自己的签名，授权一次以后更新不会再丢。如果开关是开着却没用，先用「−」删掉旧的 OrdCat 再重新添加。": "Selection hints need Accessibility: System Settings → Privacy & Security → Accessibility, turn on OrdCat. Since v0.2.8 the cat uses this Mac's own signature, so one grant survives updates. If it's on but not working, remove the old OrdCat with “−” and add it again.",
        "选中文字时竖起耳朵提示": "Perk up ears when I select text",
        "闲聊": "Chit-chat",
        "项目": "Projects",
        "项目里没有对话。": "No chats in this project.",
        "默认只参考当前页面；想接着聊以前的内容，在这里选": "Only the current page by default; pick here to continue an earlier topic",
        "＋  新建项目": "＋  New project",
        "＋ 新建项目并移入…": "＋ New project and move…",
        "，点「立即更新」，小猫会自己换新并重启。": ", click “Update now” and the cat will update and restart itself.",
        "🆕 新话题（不带之前的聊天）": "🆕 New topic (without earlier chats)",
        "🎉 有新版本 v": "🎉 New version v",
        "🎙️ 听写": "🎙️ Dictation",
        "🎙️ 我在听…（说完停一下就好，再按一次快捷键结束）": "🎙️ Listening… (pause when done, or press the hotkey again)",
        "🎬 我看几眼画面、听几秒声音…": "🎬 Watching a few frames and listening a few seconds…",
        "👀 桌面感知打开啦，问我问题时我会先看看你的屏幕。": "👀 Desktop perception is on; I'll look at your screen when you ask.",
        "💬 在聊之前的「": "💬 Continuing earlier chat",
        "💬 聊天": "💬 Chat",
        "📄 当前页面（默认）": "📄 Current page (default)",
        "🔊 朗读": "🔊 Read aloud",
        "🖼️ 看图 / 视频": "🖼️ Images / Video",
        "🖼️ 看图模型正在看图…": "🖼️ Vision model is looking…",
        "🗂 对话记录": "🗂 Chat history",
        "🙈 桌面感知已关闭，我不会再看你的屏幕。": "🙈 Desktop perception is off, I won't look at your screen.",
        "用户": "Profile",
        "消息": "Messages",
        "简体中文": "Simplified Chinese",
        "开始": "Start",
        "翻译成": "Translate into",
        "颜色": "Colour",
        "英语": "English",
        "中文（普通话）": "Chinese (Mandarin)",
        "中文（台湾）": "Chinese (Taiwan)",
        "日语": "Japanese",
        "韩语": "Korean",
        "德语": "German",
        "法语": "French",
        "西班牙语": "Spanish",
        "俄语": "Russian",
        "🖼 图片或文件…": "🖼 Image or file…",
        "📋 剪贴板里的图片": "📋 Image from clipboard",
        "有些文件读不出内容，没加进来": "Some files couldn't be read and weren't added",
        "添加图片或文件": "Add an image or file",
        "听的语言": "Language to listen for",
        "不带这个声音": "Don't include this sound",
        "这次对话不带这个声音": "Don't include this sound in this chat",
        "让小猫一起听这个应用的声音（在本机转成文字，只留最近 10 分钟，不保存）": "Let the cat listen to this app's sound too (turned into text on your Mac, only the last 10 minutes kept, never saved)",
        "快": "Fast",
        "安全": "Safety",
        "移除": "Remove",
        "添加": "Add",
        "清空全部": "Clear all",
        "正在听": "Listening",
        "已关闭": "Off",
        "下载": "Download",
        "重命名": "Rename",
        "格式": "Format",
        "时间": "Time",
        "应用": "App",
        "原文": "Original",
        "译文": "Translation",
        "（这次没在屏幕上找到能圈出来的位置。）": "(I couldn't find a spot on screen to circle this time.)",
        "（这次没在屏幕上找到能圈出来的位置。先选中那段文字，或打开「分享页面」再问我。）": "(I couldn't find a spot on screen to circle this time. Select the text first, or turn on page sharing, then ask me again.)",
        "分享当前桌面": "Share my screen",
        "查看": "View",
        "关闭": "Close",
        "发出信号": "Send signal",
        "来源": "Source",
        "标题": "Title",
        "内容": "Content",
        "提醒": "Notifications",
        "发布": "Post",
        "发布任务": "Post a task",
        "提交答案": "Submit answer",
        "停止": "Stop",
        "还没设置看图模型": "No vision model set up yet",
        "看图模型没有回答": "The vision model didn't answer",
        "读不到录音": "Couldn't read the recording",
        "不可用（仅全文检索）": "Unavailable (full-text search only)",
        "🎬 我多看几眼画面…": "🎬 Taking a few more looks…",
        "👂 我听几秒声音…": "👂 Listening for a few seconds…",
        "全部": "All",
        "这个项目里还没有对话": "No chats in this project yet",
        "还没有对话": "No chats yet",
        "没找到相关的聊天": "No matching chats",
        "✏️ 发起新对话": "✏️ New chat",
        "＋ 新建项目": "＋ New project",
        "清空全部聊天记录…": "Clear all chat history…",
        "重命名…": "Rename…",
        "取消置顶": "Unpin",
        "📌 置顶": "📌 Pin",
        "在这个项目里新对话": "New chat in this project",
        "项目说明（小猫会记住）…": "Project notes (the cat remembers)…",
        "好": "OK",
        "新建项目": "New project",
        "比如「OrdCat🐈‍⬛」「健身计划🏋️」。名字前面可以放一个表情当图标。": "e.g. “OrdCat🐈‍⬛” or “Workout plan🏋️”. Start the name with an emoji to use it as the icon.",
        "创建": "Create",
        "重命名对话": "Rename chat",
        "这个对话会移到新项目里。": "This chat will move into the new project.",
        "删除这个对话？": "Delete this chat?",
        "重命名项目": "Rename project",
        "类型": "Type",
        "说明": "Description",
        "链接": "Links",
        "附件": "Attachments",
        "替换": "Replace",
        "放弃": "Give up",
        "不了": "No thanks",
        "\n\n附件：\n": "\n\nAttachments:\n",
        "没拿到版本信息": "Couldn't get version info",
        "复制失败": "Copy failed",
        "替换失败": "Replace failed",
        "签好了，小猫马上重启，然后到「辅助功能」里把 OrdCat 打开一次就行": "Signed! The cat will restart now; then just turn on OrdCat once in Accessibility",
        "还没有可用的更新": "No update available yet",
        "正在下载新版本…": "Downloading the new version…",
        "解压失败，稍后再试试": "Couldn't unzip, try again later",
        "更新启动失败，稍后再试试": "Couldn't start the update, try again later",
        "更新好啦，小猫马上重启～": "Updated! The cat is restarting~",
        "✅ 本机固定签名：授权一次，以后更新不用再授权": "✅ Fixed local signature: grant permissions once and they survive updates",
        "还没签过": "Not signed yet",
        "语气": "Tone",
        "还没检查过": "Not checked yet",
        "模型那边的免费额度暂时用满了（每分钟 token 上限），不是小猫坏了。等一分钟再问，或在 设置 → 模型 换一个额度更高的模型。": "The model's free quota is used up for now (per-minute token limit); the cat isn't broken. Wait a minute and ask again, or switch to a model with a higher limit in Settings → Model.",
        "温柔女声 Claire": "Gentle female · Claire",
        "沉稳女声 Anna": "Calm female · Anna",
        "欢快女声 Diana": "Cheerful female · Diana",
        "激情女声 Bella": "Passionate female · Bella",
        "沉稳男声 Alex": "Calm male · Alex",
        "低沉男声 Benjamin": "Deep male · Benjamin",
        "磁性男声 Charles": "Magnetic male · Charles",
        "欢快男声 David": "Cheerful male · David",
        "Coral 温暖女声": "Coral · warm female",
        "Nova 明亮女声": "Nova · bright female",
        "Shimmer 柔和女声": "Shimmer · soft female",
        "Sage 平静女声": "Sage · calm female",
        "Alloy 中性": "Alloy · neutral",
        "Ash 男声": "Ash · male",
        "Echo 男声": "Echo · male",
        "Onyx 低沉男声": "Onyx · deep male",
        "高级 ✨": "Premium ✨",
        "增强": "Enhanced",
        "标准": "Standard",
        "普通话": "Mandarin",
        "台湾国语": "Taiwanese Mandarin",
        "粤语": "Cantonese",
        "⚠️ 云端声音还没填接口地址，先用系统声音读": "⚠️ Cloud voice has no API URL yet, using the system voice for now",
        "✅ 云端声音播放中": "✅ Playing cloud voice",
        "未知错误": "Unknown error",
        "需要「语音识别」权限：系统设置 → 隐私与安全性 → 语音识别，打开 OrdCat。": "Needs Speech Recognition permission: System Settings → Privacy & Security → Speech Recognition, turn on OrdCat.",
        "需要「麦克风」权限：系统设置 → 隐私与安全性 → 麦克风，打开 OrdCat。": "Needs Microphone permission: System Settings → Privacy & Security → Microphone, turn on OrdCat.",
        "语音识别暂时不可用，稍后再试试～": "Speech recognition isn't available right now, try again later~",
        "☁️ 正在识别…": "☁️ Recognizing…",
        "结束语音（再按一次快捷键也可以）": "End voice (or press the hotkey again)",
        "语音对话 · 快捷键没开（右键小猫 → 设置 → 小猫 里打开）": "Voice chat · hotkey is off (turn it on via right-click the cat → Settings → Cat)",
        "停止朗读（Esc 也可以）": "Stop reading (or press Esc)",
        "发送": "Send",
        "添加图片或文件（也可以直接拖进窗口）": "Add images or files (or drag them into the window)",
        "选择要发给小猫的图片或文件": "Choose images or files to send to the cat",
        "待发送：": "To send: ",
        "小猫会记着这个项目的说明。\n": "The cat will keep this project's notes in mind.\n",
        "在下面和小猫打个招呼吧 🐾\n": "Say hi to the cat below 🐾\n",
        "已授权": "Allowed",
        "未授权": "Not allowed",
        "喵～我是 OrdCat。今天辛苦啦，要不要先喝口水，休息一下眼睛？我一直在这儿陪着你。": "Meow~ I'm OrdCat. You've worked hard today. How about a sip of water and a little rest for your eyes? I'm right here with you.",
        "看图已关闭。": "Vision is off.",
        " 还需要「屏幕录制」权限。": " Also needs Screen Recording permission.",
        "失败": "Failed",
        "✅ 本机语音识别可用（离线）": "✅ On-device speech recognition is available (offline)",
        "本机识别需要「语音识别」权限，第一次和小猫说话时会弹出来。": "On-device recognition needs Speech Recognition permission; it'll pop up the first time you talk to the cat.",
        "你好呀，我是 OrdCat 🐾 点我聊天，右键点我打开设置；选中一段文字我会竖起耳朵～": "Hi, I'm OrdCat 🐾 Click me to chat, right-click me for Settings. Select some text and my ears perk up~",
        "编辑": "Edit",
        "撤销": "Undo",
        "重做": "Redo",
        "剪切": "Cut",
        "拷贝": "Copy",
        "粘贴": "Paste",
        "全选": "Select All",
        "稍后": "Later",
        "总结这页": "Summarize page",
        "重点是什么": "Key points",
        "帮我解释": "Explain it",
        "重点+核实": "Key points + fact-check",
        "返回": "Back",
        "在哪": "Where is it",
        "打开": "Open",
        "👀 我先看一眼你的屏幕…": "👀 Let me take a look at your screen…",
        "去授权": "Allow",
        "帮我看看 🐾": "Take a look 🐾",
        "问这段": "Ask about this",
        "确认": "Confirm",
        "朗读引擎、声音和云端声音的地址、模型、Key 会换成现在填的内容。": "The reading engine, voice, and cloud voice URL, model and key will be replaced with what you entered.",
        "对话、看图和听写模型的地址、模型名和 Key 会换成现在填的内容。": "The chat, vision and dictation model URLs, model names and keys will be replaced with what you entered.",
        "现在安装更新？": "Install the update now?",
        "下载完成后 OrdCat 会自动重启，聊天记录和设置都会保留。": "OrdCat restarts automatically after downloading; your chats and settings are kept.",
        "安装并重启": "Install and restart",
        "会用这台 Mac 的签名重新签 OrdCat，完成后自动退出，需要你再打开一次。": "OrdCat will be re-signed with this Mac's signature and then quit; you'll need to open it again.",
        "修复": "Repair",
        "验证码": "Code",
        "密码": "Password",
        "保存声音设置？": "Save voice settings?",
        "保存模型设置？": "Save model settings?",
        "修复授权？": "Repair permissions?",
        "刚刚": "just now",
        "（空）": "(empty)",
        "关掉": "Turn off",
        "总结": "Summary",
        "模型没有回答": "The model didn't answer",
        "成功": "won",
        "提交": "Submit",
        "复制": "Copy",
        "任务": "Task",
        "价格": "Price",
        "预算": "Budget",
        "交给": "Assign to",
        "暂停": "Pause",
        "继续": "Continue",
    ]
    /// Templates for UI text built with values ("把验证码发到 {}？"): {} stands for any text, kept as is.
    static let enTemplates: [(String, String)] = [
        ("⋯  所有项目（{}）", "⋯  All projects ({})"),
        ("{} {} · 项目说明", "{} {} · Project notes"),
        ("删除项目「{}」？", "Delete project “{}”?"),
        ("项目里有 {} 个对话。可以只删项目、把对话留在「全部」里。", "This project has {} chats. You can delete just the project and keep the chats in “All”."),
        ("连不上看图模型：{}", "Can't reach the vision model: {}"),
        ("连不上识别服务：{}", "Can't reach the speech service: {}"),
        ("Apple 本地句向量 · {} 维", "Apple on-device sentence embeddings · {} dims"),
        ("共 {} 个", "{} total"),
        ("签名失败：{}", "Signing failed: {}"),
        ("⚠️ 临时签名（每次更新都要重新授权）。原因：{}", "⚠️ Ad-hoc signature (permissions must be re-granted after each update). Reason: {}"),
        ("标题：{}", "Title: {}"),
        ("模型这分钟的额度用满了，小猫等 {} 秒自动再试…", "The model hit its per-minute limit; the cat will retry in {} s…"),
        ("模型那边返回了错误（{}）：{}", "The model returned an error ({}): {}"),
        ("连不上模型：{}", "Can't reach the model: {}"),
        ("⚠️ 云端声音失败：{}。先用系统声音读", "⚠️ Cloud voice failed: {}. Using the system voice for now"),
        ("麦克风启动失败：{}", "Couldn't start the microphone: {}"),
        ("语音对话 · 快捷键 {}", "Voice chat · hotkey {}"),
        ("🟢 正在分享「{}」", "🟢 Sharing “{}”"),
        ("⚪️ 正在听「{}」· 点这里带上", "⚪️ Hearing “{}” · click to include"),
        ("🔊 正在听「{}」· 已带上", "🔊 Hearing “{}” · included"),
        ("🔊 刚才听到「{}」· 已带上", "🔊 Just heard “{}” · included"),
        ("📎 待发送：{}", "📎 To send: {}"),
        ("💬 在聊之前的「{}」· 点这里改回当前页面", "💬 Continuing “{}” · click to go back to the current page"),
        ("删除对话「{}」？", "Delete chat “{}”?"),
        ("🖼 {} 张图片", "🖼 {} images"),
        ("新对话 · {} {}\\n", "New chat · {} {}\\n"),
        ("记忆 {} 条 · {} MB · 本次保留 {} 帧 / 丢弃重复 {} 帧\\n向量引擎：{} · 全文检索：{} · 屏幕录制：{}", "{} memories · {} MB · this session kept {} frames / dropped {} duplicates\\nVector engine: {} · Full-text search: {} · Screen Recording: {}"),
        ("🎉 有新版本 v{}，点「立即更新」，小猫会自己换新并重启。", "🎉 New version v{}. Click “Update now” and the cat will update and restart itself."),
        ("✅ 已经是最新版本（线上最新 v{}）", "✅ Up to date (latest online v{})"),
        ("OrdCat 设置 · v{}", "OrdCat Settings · v{}"),
        ("⚠️ 检查失败：{}", "⚠️ Check failed: {}"),
        ("现在用聊天模型「{}」直接看图。", "The chat model “{}” looks at images directly."),
        ("现在用「{}」看图，再把描述交给聊天模型。", "“{}” looks at images and passes a description to the chat model."),
        ("⚠️ 聊天模型「{}」只懂文字，请在上面选一个看图模型。", "⚠️ The chat model “{}” is text-only. Pick a vision model above."),
        ("✅ 连接成功，「{}」可以用", "✅ Connected, “{}” works"),
        ("我回来啦～这是我们一起的第 {} 天 🐾", "I'm back~ This is day {} together 🐾"),
        ("桌面感知（{}）", "Desktop perception ({})"),
        ("约 {} tokens · 预算 {}\\n\\n", "About {} tokens · budget {}\\n\\n"),
        ("OrdCat v{} · ⬆️ 可更新到 v{}", "OrdCat v{} · ⬆️ Update to v{} available"),
        ("有新版本 v{} 啦～要我现在换新吗？", "New version v{} is out~ Want me to update now?"),
        ("好的，我们接着聊「{}」～这次不读当前页面。", "OK, let's continue “{}”~ I won't read the current page this time."),
        ("关于「{}」：", "About “{}”:   (pre-fills the user's input box; optional)"),
        ("✂️ 你{}了「{}」～要我帮忙吗？", "✂️ You {} “{}”~ Want a hand?   (verb is 选中/复制 → selected/copied)"),
        ("你{}了「{}」～要我帮忙吗？", "You {} “{}”~ Want a hand?"),
        ("已经 {} 啦，手头这件事收个尾就去睡吧，我陪你到这里 🌙", "It's already {}. Wrap up what you're doing and get some sleep. I'm here till then 🌙"),
        ("第 {} 份", "Part {}"),
    ]
    private static let templateRegex: [(NSRegularExpression, String)] = enTemplates.compactMap { t in
        let parts = t.0.components(separatedBy: "{}").map { NSRegularExpression.escapedPattern(for: $0) }
        guard let re = try? NSRegularExpression(pattern: "^" + parts.joined(separator: "([\\s\\S]*?)") + "$") else { return nil }
        return (re, t.1)
    }.sorted { $0.0.pattern.count > $1.0.pattern.count }

    /// Fill an English template with the values a Chinese template captured.
    private static func fromTemplate(_ s: String) -> String? {
        let ns = s as NSString
        for (re, en) in templateRegex {
            guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { continue }
            var out = ""
            let pieces = en.components(separatedBy: "{}")
            for (i, piece) in pieces.enumerated() {
                out += piece
                if i + 1 < pieces.count, i + 1 < m.numberOfRanges {
                    let v = ns.substring(with: m.range(at: i + 1))
                    out += hasCJK(v) ? t(v) : v
                }
            }
            return out
        }
        return nil
    }

    /// Longer pieces first so whole phrases win over the words inside them.
    private static let pieces: [String] = en.keys.filter { cjkCount($0) >= 2 }.sorted { $0.count > $1.count }

    static func cjkCount(_ s: String) -> Int {
        s.unicodeScalars.filter { (0x4E00...0x9FFF).contains($0.value) }.count
    }
    static func hasCJK(_ s: String) -> Bool { cjkCount(s) > 0 }

    /// Chinese UI text → English when English is on. Non-Chinese text is left alone.
    static func t(_ s: String) -> String {
        guard english, hasCJK(s) else { return s }
        if let x = en[s] { return x }
        let trimmed = s.trimmingCharacters(in: .whitespaces)
        if let x = en[trimmed] { return x }
        guard s.count <= 400 else { return s }
        if let x = fromTemplate(s) { return x }
        var out = s
        for k in pieces where out.contains(k) {
            out = out.replacingOccurrences(of: k, with: en[k]!)
            if !hasCJK(out) { return out }
        }
        // Only partly known (e.g. a chat title you wrote): keep the original rather than mix languages.
        return s
    }

    // MARK: install: translate controls as they are created, titled or added
    private static var installed = false
    static func install() {
        guard english, !installed else { return }
        installed = true
        swap(NSControl.self, #selector(setter: NSControl.stringValue), #selector(NSControl.ord_setStringValue(_:)))
        swap(NSButton.self, #selector(setter: NSButton.title), #selector(NSButton.ord_setTitle(_:)))
        swap(NSWindow.self, #selector(setter: NSWindow.title), #selector(NSWindow.ord_setTitle(_:)))
        swap(NSMenuItem.self, #selector(setter: NSMenuItem.title), #selector(NSMenuItem.ord_setTitle(_:)))
        swap(NSMenu.self, #selector(NSMenu.addItem(_:)), #selector(NSMenu.ord_addItem(_:)))
        swap(NSMenu.self, #selector(NSMenu.insertItem(_:at:)), #selector(NSMenu.ord_insertItem(_:at:)))
        swap(NSSegmentedControl.self, #selector(NSSegmentedControl.setLabel(_:forSegment:)), #selector(NSSegmentedControl.ord_setLabel(_:forSegment:)))
        swap(NSView.self, #selector(NSView.addSubview(_:)), #selector(NSView.ord_addSubview(_:)))
        swap(NSAlert.self, #selector(setter: NSAlert.messageText), #selector(NSAlert.ord_setMessageText(_:)))
        swap(NSAlert.self, #selector(setter: NSAlert.informativeText), #selector(NSAlert.ord_setInformativeText(_:)))
        swap(NSAlert.self, #selector(NSAlert.addButton(withTitle:)), #selector(NSAlert.ord_addButton(withTitle:)))
        NotificationCenter.default.addObserver(forName: NSWindow.didUpdateNotification, object: nil, queue: .main) { n in
            guard let w = n.object as? NSWindow, !walked.contains(ObjectIdentifier(w)) else { return }
            walked.insert(ObjectIdentifier(w))
            translate(window: w)
        }
    }
    private static var walked = Set<ObjectIdentifier>()

    private static func swap(_ cls: AnyClass, _ a: Selector, _ b: Selector) {
        guard let m1 = class_getInstanceMethod(cls, a), let m2 = class_getInstanceMethod(cls, b) else { return }
        // Only exchange on this class itself so subclasses keep working.
        if class_addMethod(cls, a, method_getImplementation(m2), method_getTypeEncoding(m2)) {
            class_replaceMethod(cls, b, method_getImplementation(m1), method_getTypeEncoding(m1))
        } else {
            method_exchangeImplementations(m1, m2)
        }
    }

    static func translate(window w: NSWindow) {
        if hasCJK(w.title) { w.title = w.title }
        if let v = w.contentView { translate(view: v) }
    }

    /// Labels, buttons, menus and placeholders only. Text you type or chat text is never touched.
    static func translate(view v: NSView) {
        guard english else { return }
        if let seg = v as? NSSegmentedControl {
            for i in 0..<seg.segmentCount { if let l = seg.label(forSegment: i), hasCJK(l) { seg.setLabel(t(l), forSegment: i) } }
            for i in 0..<seg.segmentCount { if let tip = seg.toolTip(forSegment: i), hasCJK(tip) { seg.setToolTip(t(tip), forSegment: i) } }
        } else if let pop = v as? NSPopUpButton {
            for item in pop.itemArray where hasCJK(item.title) { item.title = t(item.title) }
            pop.synchronizeTitleAndSelectedItem()
        } else if let b = v as? NSButton {
            let at = b.attributedTitle
            if hasCJK(at.string) {
                let attrs = at.length > 0 ? at.attributes(at: 0, effectiveRange: nil) : [:]
                b.attributedTitle = NSAttributedString(string: t(at.string), attributes: attrs)
            }
        } else if let f = v as? NSTextField {
            if isLabel(f), hasCJK(f.stringValue) { f.stringValue = f.stringValue }
            if let p = f.placeholderString, hasCJK(p) { f.placeholderString = t(p) }
        }
        if let tip = v.toolTip, hasCJK(tip) { v.toolTip = t(tip) }
        if let m = v.menu { translate(menu: m) }
        for s in v.subviews { translate(view: s) }
    }
    static func translate(menu m: NSMenu) {
        for item in m.items {
            if hasCJK(item.title) { item.title = item.title }
            if let sub = item.submenu { translate(menu: sub) }
        }
    }
    static func isLabel(_ f: NSTextField) -> Bool { !f.isEditable && !f.isSelectable }
}

extension NSControl {
    @objc func ord_setStringValue(_ s: String) {
        if let f = self as? NSTextField, L10n.isLabel(f) { ord_setStringValue(L10n.t(s)) } else { ord_setStringValue(s) }
    }
}
extension NSButton {
    @objc func ord_setTitle(_ s: String) { ord_setTitle(L10n.t(s)) }
}
extension NSWindow {
    @objc func ord_setTitle(_ s: String) { ord_setTitle(L10n.t(s)) }
}
extension NSMenuItem {
    @objc func ord_setTitle(_ s: String) { ord_setTitle(L10n.t(s)) }
}
extension NSMenu {
    @objc func ord_addItem(_ item: NSMenuItem) {
        if L10n.hasCJK(item.title) { item.title = L10n.t(item.title) }
        ord_addItem(item)
    }
    @objc func ord_insertItem(_ item: NSMenuItem, at i: Int) {
        if L10n.hasCJK(item.title) { item.title = L10n.t(item.title) }
        ord_insertItem(item, at: i)
    }
}
extension NSSegmentedControl {
    @objc func ord_setLabel(_ s: String, forSegment i: Int) { ord_setLabel(L10n.t(s), forSegment: i) }
}
extension NSView {
    @objc func ord_addSubview(_ v: NSView) {
        ord_addSubview(v)
        L10n.translate(view: v)
    }
}
extension NSAlert {
    @objc func ord_setMessageText(_ s: String) { ord_setMessageText(L10n.t(s)) }
    @objc func ord_setInformativeText(_ s: String) { ord_setInformativeText(L10n.t(s)) }
    @objc func ord_addButton(withTitle s: String) -> NSButton { ord_addButton(withTitle: L10n.t(s)) }
}
