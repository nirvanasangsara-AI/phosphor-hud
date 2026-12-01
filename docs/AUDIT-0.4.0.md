# Phosphor 0.4.0 audit

Reviewed against merged pull requests #1–#17, `README.md`, `packaging/github-release.md`, and the owner's requests through 2026-12-01. GitHub issues are not the request log: almost every ask arrived as a pull request or a direct instruction.

Status is **before this pull request**, then **after**.

## Feature requests

| Request | Before | After | Evidence |
| --- | --- | --- | --- |
| Snap, resize, hide a provider, Codex spend, weekly sparklines | done | done | PR #1 |
| Version on the panel and in the menu | done | done | PR #7, `Phosphor.identity` |
| Drag-to-Applications DMG | done | done | PR #4, release workflow |
| Price-table fallback, live PR counts, panel name | done | done | PR #8 |
| CRT menu-bar icon, Retina size | done | done | PR #9, #10 |
| Fold modes, pin, Elite outline, hide unused services, pace vs average | done | done | PR #11 |
| One public-PR rank number, not a wide band | done | done | PR #12 |
| Ship `Phosphor_PhosphorCore.bundle` so the app launches | done | done | PR #13 |
| Chart days in the Mac's calendar, 14 slots, tiny today bar, iCloud ledgers | done | done | PR #14 |
| Chart date labels that do not overlap | partial | done | 0.3.8/0.3.9 separated three labels; 0.4.0 drops the month when it does not change and always keeps today |
| One color per service row; warnings not by recoloring | done | done | PR #17 |
| Weekday letter under each bar, legend outside the plot, hover/click day detail | done | done | PR #17 |
| Edge dock: thin strip, peek when the pointer nears the edge | done | done | PR #17 |
| Remaining or held credits on every row | partial | done | Shown when the provider or a balance window has them; otherwise `잔액 확인 불가` |
| Today's usage since local midnight on every row | partial | done | Local logs for Claude, Codex, Gemini, Cline, Roo; otherwise `오늘 확인 불가` |
| Reset-news ticker with real limit news | missing | missing | No public feed without an X token. The bar stays hidden when empty. A news server was not built in this pass |
| Windows HUD as a public download | partial | partial | Code is in `windows/`. This Mac release does not ship it |
| Android widget as a public download | partial | partial | Code is in `android/`. This Mac release does not ship it |
| README hero GIF | missing | missing | PR #3 is still open |

## What similar meters show that Phosphor still does not

CodexBar, ccusage, and other Claude menu-bar meters usually show a session window, a weekly window, and a dollar estimate from local logs. Phosphor already does those for the tools whose files or APIs it can read.

They also often show a credit balance and "used today" on every row. Phosphor now shows both, and says when the number is not available instead of leaving a blank.

They do not reliably show a live feed of other people's reset announcements. That still needs a source. This pass does not add one.

## What each service can actually be read for

| Service | Plan | Credit balance | Today (local midnight) | Window reset |
| --- | --- | --- | --- | --- |
| Claude Code | Account cache, when the token is valid | Not in the CLI quota payload. Row says unavailable unless a billing screen listed credits | Local session logs | 5-hour and 7-day windows when the API answers |
| Codex | Account / `gh` when signed in | Usage-reset rows when the API returns them | Local session logs | 5-hour and weekly windows when the API answers |
| Gemini CLI | Not a subscription plan | Not exposed | Local session logs | Not a quota window |
| Cline, Roo | Not read | Not exposed | Local task logs | Not a quota window |
| Grok Bot | Plan string when the local cache has it | Extra credit when the cache has it; otherwise unavailable | Not in a local token log. Row says unavailable | Weekly window when the cache has it |
| Copilot | `gh` plan when signed in | Not exposed by the CLI | Not in a local token log. Row says unavailable | Not a percent window |
| Ollama | None | None. Row says unavailable | Only if the server reports loaded models; not a token total. Row says unavailable | None |
| LM Studio | None | None. Row says unavailable | Not measured. Row says unavailable | None |
| OpenRouter | Key metadata | Credit balance when the key endpoint returns it | Not a local log. Row says unavailable | Key limit when the API returns one |
| OpenAI API, Anthropic API | None | Not on the key endpoints Phosphor calls | Not computed. Row says unavailable | None |
| Gemini API, Vertex | None | Not on the key or gcloud config Phosphor reads | Not computed. Row says unavailable | None |
| Screen-only tools (Cursor, Windsurf, and the rest of the catalog) | Only if `billing-screens.json` has it | Only if that file lists credits; otherwise unavailable | Not measured. Row says unavailable | Only if that file lists a window |

"Unavailable" is the honest state. It is not a zero.
