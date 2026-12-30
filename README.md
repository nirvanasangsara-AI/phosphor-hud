# Phosphor

Mac 메뉴 막대에서 쓰는 AI 코딩 구독 사용량 앱입니다. Claude Code, Codex, Google AI, Grok, Copilot처럼 이미 쓰고 있는 서비스의 한도와 리셋 시각을 한 화면에 모읍니다.

이 브랜치는 **0.5.0 초안 후보**입니다. 공개 최신 릴리스는 그대로 **0.4.37**입니다. 0.5.0은 합치거나 게시하지 않은 검토용 빌드입니다.

<p align="center">
  <a href="#설치">설치</a> · <a href="#install">Install</a> · <a href="#windows">Windows</a> · <a href="#features">Features</a> · <a href="#privacy">Privacy</a> · <a href="docs/GUIDE.md">Guide</a> · <a href="#한국어">한국어</a>
</p>

## 다운로드

**[최신 릴리스에서 Phosphor.dmg 받기](https://github.com/nirvanasangsara-AI/phosphor-hud/releases/latest)**

macOS 14 이상이 필요합니다. 같은 페이지의 Phosphor.zip은 디스크 이미지를 열 수 없을 때의 대안입니다.

## 설치

1. 받은 DMG를 엽니다.
2. Phosphor를 Applications 폴더로 끌어다 놓습니다.
3. Applications 폴더에서 Phosphor를 실행합니다.

### 처음 열 때

Apple 개발자 서명과 공증을 하지 않은 앱입니다. macOS가 첫 실행을 막을 수 있습니다.

Finder에서 Phosphor를 마우스 오른쪽 단추로 클릭하고 **열기**를 고릅니다. 확인 창이 나오면 **열기**를 다시 누릅니다.

macOS 15 이상에서는 시스템 설정 > 개인정보 보호 및 보안으로 가서 **그래도 열기**를 눌러도 됩니다.

한 번 이렇게 열면 다음부터는 그대로 실행됩니다. 메뉴 맨 위와 사용량 패널 아래의 `Φ · Phosphor · 0.5.0`에서 설치한 버전을 확인할 수 있습니다. 이 브랜치의 `VERSION`은 0.5.0입니다. 0.4.0에는 업데이트 메뉴가 없습니다. 0.5.0은 초안 빌드입니다. Phosphor.dmg 또는 Phosphor.zip으로 한 번 설치합니다. 메뉴의 **업데이트**는 공개 릴리스만 확인하며 이 초안을 받지 않습니다.

---

## Download

**[Get Phosphor.dmg from the latest release](https://github.com/nirvanasangsara-AI/phosphor-hud/releases/latest)**

macOS 14 or later. Phosphor.zip on the same page is a fallback when a disk image does not open.

## Install

1. Open the DMG.
2. Drag Phosphor to the Applications folder.
3. Launch Phosphor from Applications.

### The first time you open it

Phosphor is not signed with an Apple Developer ID and is not notarized, so macOS can block the first launch.

In Finder, right-click Phosphor and choose **Open**. When the dialog appears, click **Open** again.

On macOS 15 and later you can also open System Settings, go to Privacy & Security, and click **Open Anyway**.

After that first launch it opens normally. Right-click the HUD background, or press Command-Shift-M, to open the full menu when the menu-bar icon is hidden in the overflow. The top line of the menu and the bottom of the usage panel read `Φ · Phosphor · 0.5.0`. This branch's `VERSION` file is 0.5.0. 0.4.0 has no Update item. 0.5.0 is a draft build. Install it once from Phosphor.dmg or Phosphor.zip. **Update** only checks public releases and does not offer this draft.

---

<p align="center">
  <img src="docs/assets/menubar.png" width="140" alt="Phosphor menu bar item showing Φ 74% in the macOS menu bar. Demo data."><br>
  <sub>Menu bar indicator. Click it to show or hide the panel.</sub>
</p>

<p align="center">
  <img src="docs/assets/hero.gif" width="420" alt="Phosphor panel with Claude Code, Codex, Google AI, Grok, and Copilot. Demo data.">
</p>

## Why

You're on Claude Max, ChatGPT Pro, Google AI and a couple more. Each one hides its limits on a different
settings page, with a different reset clock. Phosphor puts all of them in one small floating panel, works
out your burn rate, and tells you **`▲ limit 15:20 · in 1h 21m`** before you hit the wall, not after.

This branch is a **0.5.0 draft candidate**. The public latest release stays **0.4.37**. 0.5.0 is a review build: it is not merged and not published.

## Features

- **30+ providers, auto-detected.** Claude Code, Codex / ChatGPT, Antigravity, Gemini CLI, Grok CLI, GitHub Copilot,
  Muse Code, Cursor, Windsurf, Cline, Roo Code, Aider, Kiro, Warp, Amp, OpenRouter, Ollama, LM Studio, OpenAI and
  Anthropic API spend, and more. Phosphor finds installed CLIs, apps and logs and turns the right rows on. Toggle any of them.
- **Burn rate and run-out time on every quota bar.** Two recent samples are enough to fit a slope (last hour for 5-hour windows, last 6 hours for weekly ones).
  You get `+3.2%/h` and the time you'll hit 100 % (in the warning colour if that comes before the reset), or `≈ 83% at reset` if you'll make it. When a slope can't be fitted yet the line stays up as `measuring pace`, `steady · 0%/h`, `▲ limit reached`, or `no active session`.
- **Always on top, natively.** A SwiftUI panel with no web runtime that floats over every Space. Compact mode, opacity, click-through, and a `Φ 94%` menu bar item.
- **Fold.** **접기 방식** remembers one of three modes. **고정** stays open. **더블클릭** (the default) folds or opens from the header. **자동 접기** starts as a one-line strip, opens under the pointer, and folds about 0.8s after the pointer leaves. A click on the open strip holds it until the pointer leaves. The pin button in the header does the same as **고정** and returns to the mode you had chosen. The window keeps its top-left corner.
- **Only services you actually use.** **표시할 서비스** is **자동** until you change it. A row appears after recent non-zero use: a quota above 0%, tokens in the last 30 days, API spend, or a model loaded in Ollama. A login file, an installed app, a config file, or a billing-screen reading does not open a row. **항상 표시** and **숨김** still override that per service.
- **Language.** English by default, with in-app language switching (English, Korean, or follow your macOS system language) covering menus, settings, and burn-rate / depletion descriptions.
- **Subscription ROI.** Local Claude Code / Codex / Gemini CLI logs are priced at API list rates (LiteLLM's public table) and set against what your plans cost: `ROI 8.4x`.
  A 14-day stacked chart shows tokens or dollars per tool.
- **GitHub PR efficiency.** Merged PRs and commits for today / 7D / 30D through your existing `gh` login (read-only), plus cost per PR, tokens per PR and velocity.
  A tier badge places your merged-PRs-per-week within the published [LinearB 2026 benchmark](https://linearb.io/resources/engineering-benchmarks) bands.
  There's no fake global leaderboard.
- **Google AI, grouped.** Antigravity, Gemini CLI, Gemini app, Gemini API, Google AI credits and Vertex AI are separate meters at Google.
  Phosphor shows each one under one collapsible *Google AI* header and counts the subscription once.
- **Drag to reorder.** Grab the grip that appears on hover. The order persists, and *Reset Order* is in the menu.
- **Plans, prices, next bill, reset credits.** Hover a row for its plan card. There's also a monthly total across every plan.
  Stale readings are dimmed, and you get alerts at 70 % / 90 %, on reset, a day before billing, and 3 days before credits expire.
- **Service status dots** from each provider's public status page, **multiple accounts** per provider, and a calendar export of upcoming bills.
- **Themes are JSON.** Clean, Retro CRT, Matrix, Glasses HUD, and *Raid Frames* (quota as HP, with a revive animation on reset).
  You can write your own in a few lines.

<p align="center">
  <img src="docs/assets/chart.png" width="360" alt="Phosphor with the 14-day API-equivalent cost chart (demo data)">
  &nbsp;
  <img src="docs/screenshots/themes.gif" width="300" alt="Phosphor cycling through its themes">
</p>

<sub>These pictures use the built-in demo data (`Phosphor --demo`), not a real account.</sub>

## Windows

The Mac app is SwiftUI. The part worth sharing is PhosphorCore: forecast slopes, alerts, log parsing, and list-price math, with no AppKit in it. The Windows build is a [Tauri 2](https://v2.tauri.app/) shell around a Rust port of that core. Tauri draws the HUD in the system webview, so the download is one small installer instead of a bundled browser, and the numbers stay locked to the Mac tests with golden fixtures.

You get a small always-on-top window you can drag, and a tray icon with Show, Hide, Start at login, and Quit. It reads the same `providers.json`, `accounts.json`, `billing-screens.json`, and `alerts.json` shapes as the Mac build.

### Install

Windows 10 or 11, with the WebView2 runtime (already present on current Windows 11). From a clone:

```bash
cd windows/phosphor-hud
npm install
npm run build
```

`npm run build` reads the repo [`VERSION`](VERSION) file and stamps it on the installer and the window. On this branch the title and the tray menu say `Phosphor 0.5.0`. A new `VERSION` shows up on the next build. The Windows HUD uses the same three fold modes. The language menu switches the pin, fold menu, rank, and update line. English is the default. The window keeps the top-left corner when its height changes.

The NSIS installer is under `windows/phosphor-hud/src-tauri/target/release/bundle/nsis/`. A portable `Phosphor.exe` is next to it in `target/release/`. GitHub Actions on `windows-latest` builds the same thing and uploads it as an artifact. Rust and Node are only needed if you build it yourself.

`npm run tauri dev` runs it unpacked. The core tests alone are `cargo test --manifest-path windows/phosphor-core/Cargo.toml`.

### What works

Live limits when the official CLI has already written a local token file, plus token totals from session logs. The forecast line (`▲ limit …`, `measuring pace`, `steady`, `no active session`) uses the same slope rules as on the Mac. Subscription ROI uses local logs against plan prices in `billing-screens.json`. GitHub PR counts are optional, from the tray, and only through `gh`.

The privacy rules match the Mac app. Phosphor reads local files. When a CLI has already saved a token in its own file, that token is sent only to that provider's usage API and is not printed. API keys you paste are stored in Windows Credential Manager. Browser cookies are never read. The public LiteLLM price table and a public exchange rate are downloaded so ROI can be priced.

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

WSL is not searched. A Windows Phosphor does not read `\\wsl$\` or a Linux home. If the CLIs live in WSL, use them from Linux, or install the Windows CLIs so they write under `%USERPROFILE%`.

### Known limits

This is the first Windows cut. It has not been clicked through on a physical PC in this repo's own check, beyond the Windows CI build.

- Codex and Grok tokens are not refreshed. If the access token is expired, the row says so. Phosphor will not write `auth.json` and will not open Credential Manager.
- Claude Code's refresh token is not used, same as on the Mac. An expired access token with a refresh token still on disk shows "Waiting for token refresh" and keeps local logs.
- Spend for OpenRouter, OpenAI API, and Anthropic API keys is not fetched. If the environment variable is set, the row says the key is present and stops there.
- Themes, Korean UI, menu-bar percent, calendar export, and local git commit counts are still Mac-only.
- Alerts show inside the HUD. There is no Windows toast yet.
- The window is translucent, but WebView2 does not match the Mac material, and some machines draw a thin light edge.

## 0.5.0

Draft candidate. Not the public latest. The public latest stays 0.4.37.

A right-click anywhere on the HUD, including a service row, opens the same menu and leaves it open after a short click or a long hold. A dialog focuses its first text field or the Extra accounts text view, so typing immediately keeps the whole string. ROI, cost per PR, and tokens per PR share one labeled window. The English private-rank badge stays readable. Connect on a Devin row that needs a key opens the official key flow. Reset news comes from the public status feeds, or stays hidden.

## 0.4.50

Release candidate. The first right-click on the header opens the menu and leaves it open when another app is in front, the same way a click on the body does. Releasing a long press on empty space leaves the menu open. A dialog keeps its first text field focused, so typing immediately enters the whole string. Escape still closes it. Closing phone sync does not leave another window behind.

## 0.4.49

Release candidate. A right-click on the header, the body, or the footer opens the menu and leaves it open after the button comes up, including when the pointer was already there and another app is in front. A dialog focuses its first text field when it opens, and the whole typed string stays. Escape still closes it. A trackpad flick that stops just short of the top settles at the top.

## 0.4.48

Release candidate. A header drag no longer overflows the stack, including a press that does not move the window. The first right-click still opens the menu when the pointer was already over the HUD as another app came forward. Typing into a dialog field keeps the whole string, and Escape closes the dialog.

## 0.4.47

Release candidate. The first right-click opens the menu during the press, including just after launch, after another app is front, after Settings closes, and when right-clicks follow each other immediately. Submenu hover still works while Finder is in front, including when the pointer crosses another row. Phosphor stays a menu-bar app the whole time: there is no Dock icon while Settings or a connect dialog is open, or after one closes.

## 0.4.46

Release candidate. The first right-click after launch opens the menu, and submenu hover still works while Finder is in front. Phosphor stays a menu-bar app: there is no Dock icon after a right-click, Command-Shift-M, or Hide. Reset window size keeps the default width on the right edge, and a panel taller than the screen scrolls so the header and footer stay reachable. The build records the branch commit.

## 0.4.45

Release candidate. Context-menu submenus open on hover while another app is in front, including when the pointer crosses another row on the way. The menu that just opened is in the accessibility tree. The app icon is a Phosphor mark filling the macOS icon. Reset window size returns to the default width and keeps a window that was on the right edge there after relaunch. A scroll wheel or trackpad moves the HUD when the content is taller than the window.

## 0.4.44

Release candidate. The first right-click opens the menu while Phosphor is inactive, including just after launch and while another app is in front. Walking the accessibility tree does not show a hidden HUD or close the hide note. A visible idle HUD does not keep redrawing. Connect dialogs draw a logo or a monogram. The app has an icon. The menu and the footer read `Φ · Phosphor · 0.4.44`, and the build records its commit.

## 0.4.43

Release candidate. The first right-click opens the menu. Connect dialogs draw the service logo, or a monogram when no logo is installed. Hiding the HUD stops the usage redraws. The sound checkbox follows the menu. Return on an empty GitHub account or feed field keeps the current value. Save and open panels open in the centre. An accessibility client cannot show a hidden HUD or close the hide note.

## 0.4.42

Release candidate. Choosing Automatic from the menu does not tuck a panel that is sitting on an edge, and a restored window does not tuck on launch. A menu also dismisses the row tooltip, so it cannot cover the first rows.

## 0.4.41

Release candidate. The hide note closes without crashing, and its background is readable. Answering a Connect dialog removes that window. Settings opens above the HUD, activates Phosphor, and its title follows the language. The sound checkbox updates when clicked. The panel does not poll while the pointer is still. The first right-click opens the menu. The top item says Show HUD. The folder picker says Choose and opens in the centre.

## 0.4.40

Release candidate. Command-Shift-M is a system hotkey and ignores Caps Lock. CI checks that the hotkey is registered. Carbon does not deliver a session-posted chord, so a MacBook confirms it: TextEdit in front, Caps Lock on, press Command-Shift-M. The HUD shows and the hide note closes. The first Hide shows a note, not a dialog. Show, the menu bar, the Dock, OK, Return, and Escape all close that note. Escape and Command-W close only windows that have a close button. An update zip is kept only when its SHA-256 matches the GitHub digest.

## 0.4.39

Test build only. Command-Shift-M is a system hotkey, so Caps Lock does not block it and no Input Monitoring prompt is required. The first Hide shows a note with OK. The note is not a dialog: OK, Return, Escape, a few seconds, or showing the HUD all close it, and the window is gone afterward. Update downloads the GitHub zip only after its SHA-256 matches the digest on the release. The phone stores its pairing token in encrypted preferences. GitHub Actions are pinned, and the build jobs do not get write access to the repository.

## 0.4.38

Test build only. Command-Shift-M is a system hotkey, so it shows the HUD while another app is front. The first Hide shows a note that names that hotkey. The note closes on its own, and showing the HUD closes it too. It is not a dialog.

## 0.4.37

Test build only. A double-click on the header folds the panel. The first press waits, so the second press is not lost inside the drag. A press that moves still drags.

## 0.4.36

Test build only. The whole header accepts a drag, including the center and the right side while another app window sits underneath. A clear pixel there no longer passes the click through. Flush top-right matches the other corners.

## 0.4.35

Test build only. The header always drags, including flush with a wall and just under the menu bar. A drop on the left display edge stays there instead of being pushed in by the Dock inset.

## 0.4.34

Test build only. A double-click that does not collapse the window no longer leaves a tuck waiting. The next drop on a wall stays open after the pointer leaves. Hide and Show still go through the menu actions.

## 0.4.33

Test build only. A drop no longer hides the HUD. The strip, including the resize band and the left row grip, drags the window. Diagonal drags land on the corner they were released on.

## 0.4.32

Test build only. Edge snap is 10 points, only when the pointer is released, and it eases into place. The panel hides only after it is parked on an edge and the pointer leaves. Pulling a hidden edge out continues as a free drag. Option turns snapping off.

## 0.4.31

Test build only. Replit is a subscription row. You type Core or Pro and a renewal date. The row opens the usage page, and billing is a second link. Credits are the plan's monthly allowance from the pricing page, not a live balance.

## 0.4.30

Test build only. The launch prompt activates Phosphor while another app is front. The hide hint OK button takes one click. Empty Return is silent. Settings and Phone sync hand the keyboard back to the HUD. A cursor jump onto a tucked edge opens it. A tall panel released at 35 percent of the screen stays there.

## 0.4.29

Test build only. The receipt save panel uses the same path as export, so Cancel clicks register. Return writes the file. Dialogs activate the app and hand the keyboard back to the HUD. The first hover opens the right edge. A blank account, feed, or plan does not replace the saved value. Vertical drags move freely and snap only on release. Claude Max 20x is labeled Ultra.

## 0.4.28

Test build only. Thresholds, key confirmation, and the receipt save panel are key when they open. The HUD does not take the keyboard back. The first hover on a left or bottom-left edge opens the panel.

## 0.4.27

Test build only. Thresholds and key confirmation no longer crash. The Hide HUD hint is a one-button dialog, and the panel hides after it closes. The receipt save panel takes the keyboard. Tooltips appear at about 0.3 seconds.

## 0.4.26

Test build only. The packaged app includes its logo bundle and no longer crashes a few seconds after launch. Tooltips wait 0.3 seconds. Dialogs opened from the menu are key, so Return and Escape work. Korean 2-Set still triggers Command-W, Command-Shift-M, Command-Shift-J, and Command-Q. Hide HUD shows how to bring the panel back.

## 0.4.25

Test build only. A refresh no longer plays the system alert sound. Hover cards and tooltips open at about 0.3 seconds, and a card uses the same Today figure as its row. Logos are inside the app. Settings is a window. Command-W hides the panel, and Command-Shift-M or the Dock icon brings it back. Saving a receipt asks where to put the file. A panel on the bottom-left edge tucks after the pointer leaves.

## 0.4.24

Test build only. Launch and refresh no longer play the system alert sound.

## 0.4.23

Test build only. The menu shows each shortcut on the right. Command-comma opens the menu, Command-W closes the panel or a dialog, and Command-Q quits. Cancel stays the default on connect confirmations. About Phosphor shows the version.

## 0.4.22

Test build only. Compact view (간단히 보기) draws each service as one line: logo, name, remaining percent or balance, a thin bar, and the reset countdown. The usage chart, monthly total, and GitHub strip stay. Command-Shift-J toggles it. The full view stays the default. A top-edge strip sits just under the menu bar. A docked panel can be dragged onto another edge. A service with no install, key, or env var stays in the unused fold, and a company group follows its best row.

## 0.4.21

Test build only. Dragging the panel to a screen edge, including a corner or the edge under the menu bar, tucks it. The pointer on that edge opens it, a click keeps it open, and a drag moves it. Services with no evidence of use sit in one folded line. Rows with usage come before plan-only rows, then rows that need connecting.

## 0.4.20

Test build only. OpenAI, Claude, and Google rows that share a company sit in one group. An API row is inside that group. A company with only one row stays a single row. Subscription and API labels stay on the rows.

## 0.4.19

Test build only. Connect's Cancel button is the Return key. Accounts, alert thresholds, themes, and calendar export use in-app dialogs and do not create files until you confirm. Reading Claude reset credits shows what it found.

## 0.4.18

Test build only. Connect asks before it opens Terminal or a sign-in page, and it never installs a CLI. Korean mode keeps product names and environment variables and translates the words around them. Double-click collapse opens on hover, and a panel on a screen edge tucks into that edge.

## 0.4.17

Test build only. Korean mode covers the HUD strings that were still English. The menu uses one word for services and one word for collapse. Notification toggles are saved. Command-Shift-M, or a right-click on the HUD background, opens the full menu when the menu-bar icon is hidden.

## 0.4.16

Test build only. The menu is a short list: Show or hide, Refresh, then Services, Display, Activity, and About. Quit stays at the bottom. English and Korean use the same tree.

## 0.4.15

Test build only. Google AI is one group. Dragging the reorder handle saves the row order and does not move the window. A saved Suno or Perplexity plan replaces the renewal line immediately. The chart legend stays within two lines.

## 0.4.14

Test build only. Clicking an unconnected row opens that service's own key page, CLI login, or plan fields. A saved Suno or Perplexity plan shows immediately. The service list and HUD start in alphabetical order. Chart legend names stay on one line. Quit cancels in-flight Keychain lookups.

## 0.4.13

Test build only. A saved Perplexity Pro or Suno plan shows a row with the plan name, the renewal date and countdown when the date parses, and live usage marked unavailable. Services without a key show an API-key-needed row when Show unavailable or Always show is on. English mode no longer uses the Korean fold and service-list strings. The Windows language menu follows the same split.

## 0.4.12

Test build only. Devin, ElevenLabs, Manus, DeepSeek, HeyGen, LiveAvatar, and Higgsfield read the documented usage endpoints when a key is saved. Perplexity Pro and Suno are subscription rows with a plan and renewal date you type. Numbers the API does not return stay unavailable.

## 0.4.10

Test build only. Pinned day-card tooltips register again after each redraw. A tucked strip opens on hover or click. Moving or resizing it off the screen edge clears the dock immediately and keeps the new width. Quit does not wait on a ledger read. The macOS test run includes this HUD flow and must pass before a draft is attached.

## 0.4.9

Test build only. Ledger files, including iCloud copies that are not downloaded yet, are read after the first frame. A dataless file is started and skipped. Auto mode tucks a restored window that is already on a screen edge. Moving the panel off that edge clears the dock.

## 0.4.8

Test build only. Day-card notes are a child window driven by mouse-moved tracking, and each hit is written to `hover.log`. Auto-collapse measures distance to the display edge. A user-sized panel keeps `hudWidth`.

## 0.4.7

Test build only. A pinned day card has a note on every row. Auto-collapse tucks into the screen edge when the panel is within 8 points of that edge, and folds to one line in place when it is farther away.

## 0.4.6

Test build only. Every panel frame change is clamped inside the screen the window is on, and the call is written to `dock.log`. A relaunch shows the cached rank file, not the bundled 11/28 table.

## 0.4.5

Test build only. The personal percent is shown when the weekly file records at least 160 of 168 GH Archive hours. Below that, Korean mode says `주간 자료 수집 중`.

## 0.4.4

Test build only. An open edge dock's last frame change puts the panel inside that screen. The personal percent is withheld (`확인 중` / Checking) until a rank file says its shares match a full week. Each row of a pinned day card shows its own note.

## 0.4.3

Test build only. Not merged, and not a public release. An open edge dock slides the whole panel inside that screen, including a second monitor. The rank line fetches the weekly `rank-data` file on launch and on refresh. The personal percent is not clipped. A pinned card shows its own note on each line. Korean mode uses the Korean Korea-sample sentence.

## 0.4.2

Choosing 한국 before the weekly table has a Korea sample shows the sample sentence and `순위 기준일`, instead of leaving the rank line blank.

## 0.4.1

Hovering a chart bar shows that day's detail, and the first click is that same day. The detail lists each service and, when you hover a service, the models and token counts the logs actually have. Session count and clock time are marked unavailable. A click no longer docks a tall panel; docking happens when the panel is dragged onto an edge. The personal rank's date is labeled `순위 기준일`, and the number is a soft lime. The rank basis is 전 세계 or 한국. Korea means profiles that list Korea, and the percent stays hidden until cached profiles cover 80% of that week's authors. A menu item can add private pull requests counted by `gh` on this Mac; the percent is marked as a reference because the comparison sample counts public pull requests only. The Mac name under the chart is the computer name. **Update** checks the latest GitHub release.

## 0.4.0

Every service row shows today's usage since local midnight when Phosphor can read that service's logs, and a credit balance when the provider exposes one. If it cannot, the row says so (`오늘 확인 불가`, `잔액 확인 불가`) instead of leaving the line out. Chart dates include today, and a later day in the same month drops the repeated month (`11/18`, `25`, `12/1`). The audit is in [docs/AUDIT-0.4.0.md](docs/AUDIT-0.4.0.md).

## 0.3.9

Each service row uses that service's own color for the name, the bar, the percent, the sparkline, and the countdown. A pace warning is a small mark beside the percent, not a yellow or red bar.

The 14-day chart draws a one-letter weekday under every bar. The date row is still the first day, a middle day, and today, at the left, middle, and right so they do not overlap. The legend sits under the chart instead of inside it, so it stays visible on a short panel. Hover or click a bar for that day's date, each service, and the total.

Dragging the panel onto a screen edge tucks it into a thin strip on that edge. Moving the pointer near the edge slides the panel out, even when the pointer is not yet on the strip. Drag the strip off the edge to undock it.

The reset ticker hides when it has nothing to show. A blank feed URL does not invent reset news. Status headlines are shown only when they are about a reset, a rate limit, or a quota.

## 0.3.8

The 14-day chart names three days: the first, one in the middle, and today. They sit on their own row, the first at the left edge and today at the right, so "11/28" and "11/30" no longer draw on top of each other and the ends are not clipped.

The reset ticker stays on the panel. When there is no current usage-limit news it shows a dim line, **No usage-limit news** / **사용량 한도 소식 없음**, instead of disappearing. A blank reset-feed URL no longer fills that line with general status incidents. Only titles about a reset, a rate limit, or a quota are kept, and they still expire after 48 hours. The line rotates only when more than one of those items is current. Codex usage-reset rows in the list are unchanged.

## 0.3.7

The usage chart names each day in the Mac's own calendar, so a bar no longer slides onto the previous UTC day. It always draws 14 days, fills a missing day with zero, and labels today. A today amount that is above zero but tiny next to the other bars (such as $0.16 beside $99) is drawn tall enough to see. The Today number stays the real amount.

Each Mac writes its own usage ledger into iCloud Drive at `~/Library/Mobile Documents/com~apple~CloudDocs/Phosphor/ledgers/`. The file is named by an id stored on that Mac (`machine-id` in Application Support), and the hostname inside the file is only the label. Renaming the Mac updates the label and overwrites the same file, so the old history is not counted again. There is no server and no extra login. Turn on iCloud Drive on each Mac and open Phosphor once so that Mac publishes. After another Mac's file arrives, the chart defaults to **all Macs**. The button on the chart switches back to **this Mac**. A newer file replaces an older one for the same id, and a file that has not been updated for 45 days is ignored. With more than one Mac, the chart lists each machine's cost under the legend. If iCloud Drive is off, the ledger stays in Application Support and the chart remains this Mac only.

## 0.3.6

The Mac build copies each Swift package resource bundle into `Phosphor.app/Contents/Resources`. Xcode's `Bundle.module` looks there. A native `swift build` looks only at the app root, and codesign will not seal a bundle in that spot, so the app opens `PRRankSnapshot.json` from Resources directly. The package sets `defaultLocalization` so a native build still writes an Info.plist when it can. A native build, a universal build, the DMG script, and the release workflow all stop if that bundle is missing from the app.

## 0.3.5

The rank line is one number from a measured 7-day table, not a band. Eleven public pull requests opened in that week is **개인 상위 15%**. Twenty is **개인 상위 8.5%**. The dim hint is the next milestone: **다음 10% · 17/주 · +6**. From 101 to 117 the line says **상위 1% 안팎**, and from 118 **상위 1% 이내**. The table date stays 2026-11-28. The window is 2026-11-21 through 27 UTC.

## 0.3.4

The HUD can fold to one line (the title, the highest usage, and the next reset) without leaving its top-left corner.

**접기 방식** is in the menu and is remembered. New installs use **더블클릭**.

- **고정.** The panel stays expanded.
- **더블클릭.** Double-click the header to fold or open it.
- **자동 접기.** The panel starts folded. Hover the strip to open it. Move the pointer away and it folds again after about 0.8 seconds. Click the open strip and it stays open until the pointer leaves.

The pin on the header is filled and labelled **고정** while it is holding the panel open. Click it again to go back to the previous mode.

**표시할 서비스** lists every provider. **자동** is the default. **항상 표시** forces the row on. **숨김** forces it off. Under **자동**, a row needs recent non-zero use: a quota above 0%, tokens in the last 30 days, API spend, or a model loaded in Ollama. A login file, an install, a config file, or a billing-screen reading does not open a row. LM Studio only lists models, so that row stays off until you choose **항상 표시**.

The PR strip is two lines. The bright line is today against the 30-day daily average (`today 7 · 2.5× avg`). The next line is `30d 83 · 2.8/day · ~19/wk`. Merged counts on those lines include private pull requests and are only the user's own numbers.

The rank line uses public pull requests opened in the last 7 days. The shipped table is the six fitted curves from the 2026-11-28 GH Archive sample (bots excluded, three 1% thinning calibrations). Eleven public pull requests is a top share of 9.3–21.7%, shown as **개인 상위 9–22%**. Twenty is about 5.3–12.4%, shown as **5–12%**. Twenty-five is **4–10%**. The dim next-tier line is where those fits first reach a top share of 5%: **다음 5% · 22–47/주**. Zero public pull requests hides the line. Counts above 1,000 stay on the 1,000 row. A configured rank URL that fails also hides the line. An empty URL shows this snapshot. There is no week-over-week arrow.

The worker in [`workers/pr-rank`](workers/pr-rank) is the live source and replaces the snapshot after it publishes. CI does not deploy it. `node workers/pr-rank/src/snapshot.mjs` rewrites the shipped table as one `topShare` per count. It does not bring back the old low/high band.

The Elite chip is a thin outline. The outline still shimmers on the same period as before. The help text marks it **팀 기준**: LinearB's team rate, not a personal rank. A per-person fleet comparison is omitted. Public notes on Grok Bot give how many people landed a PR, not a headcount.

## 0.3.3

The menu-bar CRT is 18×18 points again. 0.3.2 drew the Retina bitmap in pixels inside that point-sized slot, so only the left half of the monitor showed. 1× is 18×18 pixels and 2× is 36×36 pixels, both sized as 18 points.

## 0.3.2

The menu bar icon is a small CRT. Its screen fills from the bottom with the highest tracked limit. It is drawn in colour, not as a template image, so the bezel stays visible on a light menu bar and on a dark one. The picture below is the same drawing at a few fill levels, on both backgrounds.

<p align="center">
  <img src="docs/assets/menu-icon-0.3.2.png" width="520" alt="Phosphor menu icon: a mini CRT whose screen fills from the bottom. Shown empty, under pace, on pace, and burning too fast, on light and dark bars."><br>
  <sub>Empty, under pace (yellow), on pace (green), and burning too fast (red).</sub>
</p>

**Icon colour based on** is in the menu and is remembered.

- **Pace** (the default). The aim is to use about all of a limit in the moment before it resets. Full use is good. Green means the projection at reset is about 85–110%. Yellow means it will finish under 85%, so quota would be left unused. Red means the projection is over 110%, or the burn rate hits the cap before reset. While Phosphor is still measuring a slope, it compares usage with how much of the window has already elapsed. The first 5% of a window stays neutral.
- **Usage.** The colour is only the percent: green under 50%, yellow from 50% through 80%, red above 80%.

The same colour is used on the list gauges for each limit. A window Phosphor cannot pace yet keeps the provider colour.

The panel also has a one-line reset ticker at the top. It rotates one item about every 6 seconds, pauses when the pointer is over it, and opens the source when clicked. Official posts and status incidents come first. Unverified posts are dimmed and tagged **Rumor** / **루머**. **Show reset ticker** and **Include rumors** are on until you turn them off. **Reset feed URL…** takes a Worker address; leave it blank and Phosphor reads the OpenAI, Claude, and xAI status feeds itself.

### Reset feed worker

The Worker lives in [`worker/reset-feed`](worker/reset-feed). It does not ship inside the app. Deploy it yourself when you want posts as well as status incidents.

```bash
cd worker/reset-feed
npm install
npx wrangler kv namespace create RESET_FEED
```

Paste the printed namespace id into `wrangler.toml` in place of `REPLACE_WITH_KV_NAMESPACE_ID`. Then:

```bash
npx wrangler secret put X_BEARER_TOKEN
npx wrangler deploy
```

`X_BEARER_TOKEN` is an X API v2 app-only bearer token. The Worker polls every 15 minutes: original posts from an allowlist (including @thsottiaux, @OpenAIDevs, @ClaudeDevs, @cursor_ai, @SpaceXSI, and @bot), a keyword search for other posts about resets and rate limits, and the three status RSS feeds. It does not follow @grok, @xai, or @OpenAIStatus. `GET /feed.json` serves the cache. Put that URL in **Reset feed URL…**.

You need an X developer app (the bearer token) and a Cloudflare account (Workers and one KV namespace). Nothing here is deployed for you.

## Android

The phone does not read Claude, Codex, or any other app. Turn on **Phone sync** on the Mac or Windows HUD (it is off until you do) and the Android app shows that snapshot in a home-screen widget. Pairing is a QR code on the same Wi-Fi. There is no account. Details and the trade-offs are in [docs/android.md](docs/android.md).

## Privacy

- **No cookie or session scraping, no browser automation, no password prompts.** Phosphor reads only what the official tools already keep for you:
  the CLI's own OAuth token (Claude Code, Codex, Copilot via `gh`), an app's own local usage cache, or a provider's documented API with your key.
- **Tokens are not printed.** CLI logins stay in the tool's own files. On the Mac, an expired Codex or Grok access token can be refreshed and written back to that CLI's `auth.json` (mode 600). API keys you paste are stored in the Keychain and are not shown again.
- **Local logs are read for numbers only.** Token counts and model names, never prompts or replies. Ledgers live in `~/Library/Application Support/Phosphor`. If iCloud Drive is on, the per-Mac usage ledger can sync there. Phone sync, when you turn it on, sends the usage snapshot over local HTTP on the same Wi-Fi.
- **The only network calls** go to the providers' usage endpoints, their public status pages, LiteLLM's public price table,
  a public FX rate (for ROI), GitHub search through your `gh` login, the optional reset-news feed (or the public status RSS feeds when that URL is blank), and provider icons if you choose to download them. No analytics, no telemetry.
- **No guessed numbers.** If a value can't be read, the row says why instead of making one up.
- **Reset news is real or hidden.** The ticker reads the public OpenAI, Claude, and xAI status RSS feeds and keeps only titles about a reset, a rate limit, or a quota. With nothing current, the bar stays hidden. Demo mode uses sample lines and is labeled as demo data.

## Documentation

[docs/GUIDE.md](docs/GUIDE.md) covers every provider and how it's read, custom providers, themes, files, notifications,
extra accounts and building. Themes: [docs/THEMES.md](docs/THEMES.md). Releasing: [docs/RELEASE.md](docs/RELEASE.md).

```bash
swift test                    # PhosphorCore unit tests
./scripts/hero.sh             # regenerate README images from demo data
./scripts/screenshots.sh      # theme screenshots + GIF
```

## 개발자

소스에서 빌드하려면 macOS 14 이상과 Xcode Command Line Tools가 필요합니다.

```bash
git clone https://github.com/nirvanasangsara-AI/phosphor-hud.git
cd phosphor-hud
./scripts/build-app.sh --run
```

로그인 없이 화면만 보려면 `dist/Phosphor.app/Contents/MacOS/Phosphor --demo`를 실행합니다. 이 데모에는 실제 계정 데이터가 없습니다.

Mac 버전은 저장소 루트의 [`VERSION`](VERSION) 파일에서 읽습니다. 로컬 빌드와 CI가 같은 파일을 읽고, 메뉴와 사용량 패널에는 `Φ · Phosphor · 0.5.0`처럼 표시됩니다. 빌드 번호(`CFBundleVersion`)는 git 커밋 수라서 커밋마다 올라갑니다. 공개 릴리스 절차는 [docs/RELEASE.md](docs/RELEASE.md)에 있습니다. 이 브랜치는 초안 빌드라서 태그를 푸시하지 않습니다.

## Developers

The commands above build the app locally. `./scripts/build-app.sh` reads [`VERSION`](VERSION) and writes it into the app, so a local build of this branch shows `Φ · Phosphor · 0.5.0` in the menu and on the usage panel. See [docs/RELEASE.md](docs/RELEASE.md) for the public release process. This branch is a draft build, so it is not merged and no version tag is pushed. A Homebrew cask template is in [`packaging/homebrew`](packaging/homebrew/phosphor.rb).

## 한국어

**Phosphor**는 맥 화면 위에 항상 떠 있는 AI 구독 사용량 HUD입니다.

- Claude Code, Codex, Google AI(Antigravity·Gemini), Grok, Copilot 등 30개 이상의 서비스를 자동으로 찾아 한도 %와 리셋 시각을 한눈에 보여 줍니다.
- 최근 사용 속도로 **언제 한도에 닿는지**(`▲ limit 15:20 · in 1h 21m`)를 미리 알려 줍니다.
- 기본 언어는 영어이며, 앱에서 영어 / 한국어 / macOS 시스템 언어를 고를 수 있습니다. 메뉴, 설정, 소진율·예상 소진 안내가 선택한 언어로 바뀝니다.
- 로컬 로그를 API 정가로 환산해 **구독 ROI**를 계산하고, `gh` 로그인으로 **GitHub PR·커밋 효율**을 보여 줍니다. 등급 배지는 LinearB 2026 공개 벤치마크 기준입니다.
- 쿠키·세션 스크래핑은 하지 않습니다. 각 공식 도구가 이미 저장해 둔 값만 읽고, 토큰은 출력하거나 저장하지 않습니다.
- Windows용 첫 빌드도 같은 계산을 씁니다. 설치와 아직 안 되는 항목은 위의 Windows 절에 있습니다. 화면 문구는 영어이고, 접기 방식만 한국어 이름(고정, 더블클릭, 자동 접기)을 씁니다.
- **접기 방식**은 고정, 더블클릭(기본값), 자동 접기 세 가지입니다. 헤더의 핀은 고정을 켰다 끄며, 끄면 이전에 고른 방식으로 돌아갑니다. 창의 왼쪽 위는 그대로입니다.
- **표시할 서비스**의 기본값은 자동입니다. 최근에 실제로 쓴 경우만 행이 나옵니다. 로그인 파일, 설치, 설정 파일, 결제 화면 기록만으로는 나오지 않습니다. 항상 표시와 숨김은 그대로 고를 수 있습니다.
- PR 줄은 최근 30일을 하루 평균과 주 평균으로 나누고, 오늘과 이번 주가 그 평균의 몇 배인지 보여 줍니다. GitHub 작성자 개인 백분위는 인용할 공개 분포가 없어 넣지 않았습니다. 등급 배지는 **팀 기준**이며 LinearB의 팀 평균입니다.

## License

MIT. Not affiliated with Anthropic, OpenAI, Google, xAI, GitHub, LinearB or any provider listed.

---

*For my beloved wife, daughter, and son. ♥*  
*사랑하는 아내와 딸, 아들에게 바칩니다. ♥*
