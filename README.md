# Phosphor

Phosphor is a floating macOS HUD for AI usage, subscription cost, and GitHub pull-request efficiency. It puts the limits and reset clocks of the tools you already use — Claude Code, Codex, Google AI, Grok, Copilot, and others — on one always-on-top panel.

The menu and the bottom of the usage panel read `Φ · Phosphor · 0.5.0`.

<p align="center">
  <a href="#install">Install</a> · <a href="#features">Features</a> · <a href="#windows">Windows</a> · <a href="#privacy">Privacy</a> · <a href="docs/GUIDE.md">Guide</a> · <a href="#한국어">한국어</a>
</p>

## Download

**[Get Phosphor.dmg from the latest release](https://github.com/nirvanasangsara-AI/phosphor-hud/releases/latest)**

macOS 14 or later. Phosphor.zip on the same page is a fallback when a disk image does not open.

## Install

1. Open the DMG.
2. Drag Phosphor to the Applications folder.
3. Launch Phosphor from Applications.

### The first time you open it

Phosphor is not signed with an Apple Developer ID and is not notarized, so macOS can block the first launch.

On **macOS 15 and later**, right-click and Open does not bypass Gatekeeper. Open Phosphor once and dismiss the warning. Then open **System Settings → Privacy & Security** and click **Open Anyway**. Confirm **Open**.

On **macOS 14**, you can still right-click Phosphor in Finder and choose **Open**, then click **Open** again.

After that first launch it opens normally. Right-click the HUD to open the full menu. Command-Shift-M shows the HUD again after it is hidden. The menu and the usage panel read `Φ · Phosphor · 0.5.0`.

<p align="center">
  <img src="docs/assets/menubar.png" width="140" alt="Phosphor menu bar item showing Φ 74% in the macOS menu bar. Demo data."><br>
  <sub>Menu bar indicator. Click it to show or hide the panel.</sub>
</p>

<p align="center">
  <img src="docs/assets/hero.gif" width="420" alt="Phosphor panel with Claude Code, Codex, Google AI, Grok, and Copilot. Demo data.">
</p>

## Why

You're on Claude Max, ChatGPT Pro, Google AI and a couple more. Each one hides its limits on a different settings page, with a different reset clock. Phosphor puts all of them in one small floating panel, works out your burn rate, and tells you **`▲ limit 15:20 · in 1h 21m`** before you hit the wall, not after.

## What's new in 0.5.0

If you are coming from 0.4.37:

- Command-Shift-M shows a hidden HUD while another app is in front. Caps Lock does not block it.
- Right-click anywhere on the HUD, including a service row, opens the same menu and leaves it open after a short click or a long hold.
- Dialogs focus the first text field, including Extra accounts, so typing immediately keeps the whole string.
- The chart includes today. Dates omit the repeated month inside the same month (`11/18`, `25`, `12/1`).
- ROI, cost per pull request, and tokens per pull request share one labeled window.
- Reset news stays hidden unless a public status feed has a current line about a reset, a rate limit, or a quota.

## Features

- **30+ providers, auto-detected.** Claude Code, Codex / ChatGPT, Antigravity, Gemini CLI, Grok CLI, GitHub Copilot, Muse Code, Cursor, Windsurf, Cline, Roo Code, Aider, Kiro, Warp, Amp, OpenRouter, Ollama, LM Studio, OpenAI and Anthropic API spend, and more. Phosphor finds installed CLIs, apps and logs and turns the right rows on. Cursor is detected from the install and from a billing-screen reading; it does not expose a live quota API that Phosphor can call.
- **Burn rate and run-out time on every quota bar.** Two recent samples are enough to fit a slope (last hour for 5-hour windows, last 6 hours for weekly ones). You get `+3.2%/h` and the time you'll hit 100 % (in the warning colour if that comes before the reset), or `≈ 83% at reset` if you'll make it.
- **Always on top, natively.** A SwiftUI panel with no web runtime that floats over every Space. Compact mode, opacity, click-through, and a `Φ 94%` menu bar item.
- **Fold.** Pin stays open. Double-click (the default) folds or opens from the header. Automatic starts as a one-line strip, opens under the pointer, and folds about 0.8s after the pointer leaves. Command-Shift-J toggles compact view.
- **Drag to reorder.** Grab the grip that appears on hover. The order is saved. **Reset order** is in the menu.
- **Icon colour.** Pace (the default) colours the menu-bar icon by whether usage is on track for the reset. Usage colours it by the percent alone.
- **Only services you actually use.** A row appears after recent non-zero use. Unused services stay folded at the bottom. Always show and Hide still override that per service.
- **Language.** English by default, with English, Korean, or the macOS system language.
- **Subscription ROI.** Local logs are priced at API list rates and set against plan cost. A 14-day stacked chart shows tokens or dollars per tool. The chart and the GitHub strip stay off until you turn them on.
- **GitHub PR efficiency.** Merged PRs and commits for today / 7 days / 30 days through your existing `gh` login (read-only), plus cost per PR, tokens per PR and velocity. A personal rank uses the weekly public-PR table when that table is ready.
- **Google AI, grouped.** Antigravity, Gemini CLI, Gemini app, Gemini API, Google AI credits and Vertex AI sit under one collapsible header. Other companies group the same way.
- **Plans, prices, next bill, reset credits.** Hover a row for its plan card. Stale readings are dimmed. Alerts fire at 70% and 90%, on reset, a day before billing, and 3 days before credits expire. **Read Claude reset credits** stays off until you turn it on.
- **Today's usage and held credits.** Each row shows today's use when the logs have it, and a credit balance when the provider reports one.
- **Extra accounts** are supported for Claude Code and Codex.
- **Themes are JSON.** Clean, Retro CRT, Matrix, Glasses HUD, and Raid Frames.

<p align="center">
  <img src="docs/assets/chart.png" width="360" alt="Phosphor with the 14-day API-equivalent cost chart (demo data)">
  &nbsp;
  <img src="docs/screenshots/themes.gif" width="300" alt="Phosphor cycling through its themes">
</p>

<sub>These pictures use the built-in demo data (`Phosphor --demo`), not a real account.</sub>

## Windows

The Mac app is SwiftUI. The part worth sharing is PhosphorCore: forecast slopes, alerts, log parsing, and list-price math, with no AppKit in it. The Windows build is a [Tauri 2](https://v2.tauri.app/) shell around a Rust port of that core.

You get a small always-on-top window you can drag, and a tray icon with Show, Hide, Start at login, and Quit. It reads the same `providers.json`, `accounts.json`, `billing-screens.json`, and `alerts.json` shapes as the Mac build.

### Install

Windows 10 or 11, with the WebView2 runtime. From a clone:

```bash
cd windows/phosphor-hud
npm install
npm run build
```

`npm run build` reads the repo [`VERSION`](VERSION) file and stamps it on the installer and the window. The title and the tray menu say `Phosphor 0.5.0`.

The NSIS installer is under `windows/phosphor-hud/src-tauri/target/release/bundle/nsis/`. A portable `Phosphor.exe` is next to it in `target/release/`. GitHub Actions on `windows-latest` builds the same thing and uploads it as an artifact.

### What works

Live limits when the official CLI has already written a local token file, plus token totals from session logs. Subscription ROI uses local logs against plan prices in `billing-screens.json`. GitHub PR counts are optional, from the tray, and only through `gh`.

Phosphor reads local files. When a CLI has already saved a token in its own file, that token is sent only to that provider's usage API and is not printed. API keys you paste are stored in Windows Credential Manager. Browser cookies are never read.

| Source | Windows path | Confidence |
|---|---|---|
| Claude Code token | `%USERPROFILE%\.claude\.credentials.json` (or `CLAUDE_CONFIG_DIR`) | Official Claude Code docs |
| Claude Code logs | `%USERPROFILE%\.claude\projects` | Inferred from the Mac reader |
| Codex sessions | `%CODEX_HOME%\sessions` if set, else `%USERPROFILE%\.codex\sessions` and `%APPDATA%\codex` | `CODEX_HOME` is official. The two default folders disagree in third-party notes, so both are checked |
| Codex login | `auth.json` in that home | Official only when `cli_auth_credentials_store` is `file`. Windows Credential Manager is not read |
| Gemini CLI logs | `%USERPROFILE%\.gemini\tmp` | Official Gemini CLI layout |
| Grok CLI login | `%USERPROFILE%\.grok\auth.json` | Unverified. Medium confidence, same file the Mac build reads |
| Copilot | `gh.exe auth token` | Official GitHub CLI. The token stays in memory for one request |
| Cline tasks | `%APPDATA%\Code\User\globalStorage\saoudrizwan.claude-dev` | Unverified |
| Roo Code tasks | `%APPDATA%\<host>\User\globalStorage\rooveterinaryinc.roo-cline` | Unverified |
| Phosphor config | `%USERPROFILE%\.config\phosphor` | Same files as macOS |

Antigravity, Muse, and Grok Bot are unknown on Windows. Their rows stay visible and say so, instead of failing or inventing a number.

WSL is not searched. A Windows Phosphor does not read `\\wsl$\` or a Linux home.

### Known limits

- Codex and Grok tokens are not refreshed on Windows. If the access token is expired, the row says so.
- Claude Code's refresh token is not used. An expired access token with a refresh token still on disk shows "Waiting for token refresh" and keeps local logs.
- Spend for OpenRouter, OpenAI API, and Anthropic API keys is not fetched. If the environment variable is set, the row says the key is present and stops there.
- Themes, menu-bar percent, calendar export, and local git commit counts are still Mac-only. The Windows window and tray can switch to Korean.
- Alerts show inside the HUD. There is no Windows toast yet.

## Reset news

**Show reset news** reads the public OpenAI, Claude, and xAI status feeds. Those feeds are incident history. A line appears only when a current title is about a reset, a rate limit, or a quota. On a normal day the feeds have no such title, so the ticker stays hidden. That is expected.

To show reset posts, set **Reset feed URL…** to an `https` feed. A blank Save clears a custom URL. Phosphor does not ship a hosted feed and does not use a third-party reset tracker. Demo mode uses labeled sample lines.

## iPhone

The iPhone app and Home Screen widget show usage from one paired Mac or Windows PC. They are not on the App Store. Build and pairing notes are in [docs/ios.md](docs/ios.md).

## Android

The phone does not read Claude, Codex, or any other app. Turn on **Phone sync** on the Mac or Windows HUD (it is off until you do) and the Android app shows that snapshot in a home-screen widget. Pairing is a QR code on the same Wi-Fi. There is no account. Details are in [docs/android.md](docs/android.md).

## Privacy

- **No cookie or session scraping, no browser automation, no password prompts.** Phosphor reads only what the official tools already keep for you: the CLI's own OAuth token (Claude Code, Codex, Copilot via `gh`), an app's own local usage cache, or a provider's documented API with your key.
- **Tokens are not printed.** CLI logins stay in the tool's own files. On the Mac, an expired Codex or Grok access token can be refreshed and written back to that CLI's `auth.json` (mode 600). API keys you paste are stored in the Keychain and are not shown again.
- **Local logs are read for numbers only.** Token counts and model names, never prompts or replies. Ledgers live in `~/Library/Application Support/Phosphor`. If iCloud Drive is on, the per-Mac usage ledger can sync there. Phone sync, when you turn it on, sends the usage snapshot over local HTTP on the same Wi-Fi.
- **The only network calls** go to the providers' usage endpoints, their public status pages, LiteLLM's public price table, a public FX rate (for ROI), GitHub search through your `gh` login, the optional reset-news feed (or the public status RSS feeds when that URL is blank), and provider icons if you choose to download them. No analytics, no telemetry.
- **No guessed numbers.** If a value can't be read, the row says why instead of making one up.
- **Reset news is real or hidden.** The ticker reads the public OpenAI, Claude, and xAI status RSS feeds and keeps only titles about a reset, a rate limit, or a quota. With nothing current, the bar stays hidden. Demo mode uses sample lines and is labeled as demo data.

## Documentation

[docs/GUIDE.md](docs/GUIDE.md) covers every provider and how it's read, custom providers, themes, files, notifications, extra accounts and building. Themes: [docs/THEMES.md](docs/THEMES.md). Releasing: [docs/RELEASE.md](docs/RELEASE.md).

```bash
swift test
./scripts/hero.sh
./scripts/screenshots.sh
```

## Developers

macOS 14 or later and Xcode Command Line Tools.

```bash
git clone https://github.com/nirvanasangsara-AI/phosphor-hud.git
cd phosphor-hud
./scripts/build-app.sh --run
```

To see the panel with sample numbers and no account data, run `dist/Phosphor.app/Contents/MacOS/Phosphor --demo`.

`./scripts/build-app.sh` reads [`VERSION`](VERSION) and writes it into the app, so a local build shows `Φ · Phosphor · 0.5.0` in the menu and on the usage panel. The build number (`CFBundleVersion`) is the git commit count. See [docs/RELEASE.md](docs/RELEASE.md) for the public release process. A Homebrew cask template is in [`packaging/homebrew`](packaging/homebrew/phosphor.rb).

## 한국어

**Phosphor**는 맥 화면 위에 항상 떠 있는 AI 구독 사용량 HUD입니다. 메뉴와 사용량 패널에는 `Φ · Phosphor · 0.5.0`이 보입니다.

**[최신 릴리스에서 Phosphor.dmg 받기](https://github.com/nirvanasangsara-AI/phosphor-hud/releases/latest)**

### 설치

1. DMG를 엽니다.
2. Phosphor를 Applications 폴더로 끌어다 놓습니다.
3. Applications 폴더에서 Phosphor를 실행합니다.

macOS 15 이상에서는 오른쪽 클릭 후 열기로 Gatekeeper를 건너뛸 수 없습니다. 한 번 실행한 뒤 **시스템 설정 → 개인정보 보호 및 보안 → 그래도 열기**를 누르세요. macOS 14에서는 Finder에서 Phosphor를 오른쪽 클릭하고 **열기**를 고를 수 있습니다.

오른쪽 클릭하면 전체 메뉴가 열립니다. Command-Shift-M은 숨긴 HUD를 다시 보여 줍니다. Command-Shift-J는 간단히 보기를 켜고 끕니다.

### 기능

- Claude Code, Codex, Google AI, Grok, Copilot 등 여러 서비스의 한도와 리셋 시각을 한 창에 모읍니다. 같은 회사의 행은 한 그룹입니다.
- 최근 사용 속도로 언제 한도에 닿는지 미리 알려 줍니다.
- 기본 언어는 영어이며, 앱에서 영어 / 한국어 / macOS 시스템 언어를 고를 수 있습니다.
- 로컬 로그를 API 정가로 환산해 구독 ROI를 계산하고, `gh` 로그인으로 GitHub PR·커밋 효율과 준비된 주간 표의 개인 순위를 보여 줍니다.
- 행의 ≡ 손잡이를 끌어 순서를 바꿉니다. 메뉴 막대 아이콘 색은 속도 또는 사용률입니다.
- 리셋 소식은 공개 상태 피드를 읽습니다. 지금 제목에 리셋·한도 문구가 없으면 줄이 숨겨집니다. 직접 받은 https 피드 주소를 넣을 수 있고, 빈 칸으로 저장하면 그 주소를 지웁니다.
- 쿠키·세션 스크래핑은 하지 않습니다. 토큰은 화면에 출력하지 않습니다. Mac에서는 만료된 Codex·Grok 접근 토큰을 해당 CLI의 `auth.json`에 다시 쓸 수 있고, 붙여 넣은 API 키는 키체인에 저장합니다.
- Windows, Android, iPhone 안내는 위 영어 절과 [docs/android.md](docs/android.md), [docs/ios.md](docs/ios.md)에 있습니다.

## License

MIT. Not affiliated with Anthropic, OpenAI, Google, xAI, GitHub, LinearB or any provider listed.

---

*For my beloved wife, daughter, and son. ♥*  
*사랑하는 아내와 딸, 아들에게 바칩니다. ♥*
