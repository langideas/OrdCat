# OrdCat 🐈‍⬛

[![Release](https://img.shields.io/github/v/release/langideas/OrdCat)](https://github.com/langideas/OrdCat/releases/latest) [![License: Source-available](https://img.shields.io/badge/license-source--available-orange)](LICENSE) [![Platform: macOS](https://img.shields.io/badge/platform-macOS-lightgrey?logo=apple)](https://github.com/langideas/OrdCat/releases/latest) [![Companion: Agent Playbook](https://img.shields.io/badge/companion-Agent%20Playbook-blue)](https://github.com/langideas/Agent-Playbook) [![X: @LangIdeas](https://img.shields.io/badge/X-%40LangIdeas-black?logo=x)](https://x.com/LangIdeas)

**An AI black cat that lives on the edge of your Mac screen — it sees, listens, talks and lends a paw.**
住在 Mac 屏幕边上的 AI 小黑猫：会看、会听、会说、会帮你动手。

[下载最新版 Download](https://github.com/langideas/OrdCat/releases/latest) · [官网 ordcat.de](https://ordcat.de) · [开发全过程 VibeCoding](https://github.com/langideas/OrdCat-VibeCoding)

## 完整版 OrdCat

原生 macOS App（Swift / AppKit），从 2026-11-13 起和 AI（Hark）一起开发，代码全部由 AI 编写。Releases 里的安装包是完整版，登录后使用托管模型；本仓库的源码是精简版 OrdCat Lite（见下文）。

- 👀 看得懂屏幕：先用辅助功能读文字，读不到时在本机 OCR，需要时才把截图交给模型；指哪看哪
- 🧠 本机记忆：屏幕时间线 + 全文检索 + 本机向量，「我的习惯」，提问时只发一小段相关内容
- 🎙️ 实时语音：叫名字唤醒或按住说话，端到端语音模型，可以随时插话打断，边聊边开应用、记笔记、看屏幕
- 🐾 技能：喵刷（陪你刷网页，相关才提醒）、喵手（在你同意后帮你点电脑）、喵传（会议 / 视频实时字幕翻译）、喵哨（订阅源重要提醒）
- 📝 喵记录、小猫提醒、选中文字翻译 / 解释
- 🐟 喵分享、账号和会员；🔒 安装包签名，App 验签后自动更新

---

# OrdCat Lite 🐈‍⬛

**A cozy cat in your island & desktop. Less burden, low power, always with you.**
窝在屏幕右侧边的小黑猫：低能耗、零负担，安静陪你每一天。

## 这是什么

OrdCat Lite 是 OrdCat 的精简版 macOS App：**只用你自己的模型 API（BYOM）**，没有账号、没有会员、没有服务器。

- 🐾 从屏幕右侧边探头的小黑猫：眼睛跟着鼠标转，选中或复制文字时竖起耳朵
- 💬 聊天气泡和完整聊天窗口：对话记录、分类和项目、发送图片和文件（➕）
- 👀 分享当前页面、桌面感知、本机记忆中枢，回答指到的位置会在屏幕上圈出来
- 🖼️ 看图 / 视频、🎙️ 听写、🔊 朗读、🔊 一起听电脑里的声音（本机转文字）
- 🌗 浅色 / 深色、中文 / English
- ⬆️ 应用内自动更新（只看本仓库的 Releases）
- 🔒 聊天记录和记忆都只存在你的 Mac 上；API Key 存在系统钥匙串。除了你填的模型地址和 GitHub 更新检查，不连其他服务器

## 设置你的模型（BYOM）

1. 右键点小猫 → 设置 → **模型**
2. 「服务商」选一个预设（通义千问、智谱、DeepSeek、Kimi、OpenAI、Gemini、Claude、Groq、OpenRouter……），或者选「自定义（OpenAI 兼容）」
3. 填 **接口地址**（例如 `https://api.openai.com/v1`）、**API Key** 和 **模型名**
4. 点「测试连接」，再点「保存」
5. 想完全离线：装 [Ollama](https://ollama.com) 或 LM Studio，选对应预设，Key 留空

看图、听写、朗读也可以在 设置 → 模型 里分别选模型（默认跟聊天模型走）。

## 安装

1. 到 [Releases](https://github.com/langideas/OrdCat/releases/latest) 下载 `OrdCat-macOS.zip`
2. 解压，把 `OrdCat.app` 拖进「应用程序」
3. 第一次打开：系统设置 → 隐私与安全性 → 「仍要打开」
4. 以后有新版本，小猫会冒泡提醒，点「立即更新」就行

从旧版 OrdCat 升级：聊天记录、记忆和设置都会保留；原来用「OrdCat 托管」模型的，请到 设置 → 模型 换成你自己的模型。

## 编译

```bash
./build.sh   # 需要 macOS + Xcode Command Line Tools
open build/OrdCat.app
```

推送到 `main` 后，GitHub Actions（`.github/workflows/build.yml`）会编译通用版（Apple 芯片 + Intel），并发布新的 Release。编译仅限作者开发使用，详见 [LICENSE](LICENSE)。

开发过程记录见 [VibeCoding](VibeCoding/README.md)。

---

## English

**OrdCat Lite** is a small macOS desktop cat that talks only through **your own model API** (bring your own model).

- Works with any OpenAI-compatible endpoint (OpenAI, Gemini, Claude, DeepSeek, Qwen, GLM, Kimi, Groq, OpenRouter…) or fully offline with Ollama / LM Studio.
- Keeps the cat companion, chat bubble and chat window, page sharing, desktop perception, on-device memory, on-screen highlights, vision / dictation / read-aloud, light & dark mode, Chinese & English, and in-app updates from this repository's Releases.
- No accounts, no memberships, no billing, no skills, no OrdCat servers. Chats and memory stay on your Mac; API keys live in the macOS Keychain.

**Set up:** right-click the cat → Settings → Model → pick a preset or “Custom (OpenAI-compatible)”, enter base URL, API key and model name, then Test and Save.

**Install:** download `OrdCat-macOS.zip` from [Releases](https://github.com/langideas/OrdCat/releases/latest), unzip, move `OrdCat.app` to Applications, and allow it once in System Settings → Privacy & Security.

## 许可 License

源码公开但不是开源：保留所有权利，详见 [LICENSE](LICENSE)。
Source available, not open source: all rights reserved. See [LICENSE](LICENSE).
