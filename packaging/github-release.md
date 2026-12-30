Phosphor 0.5.0

Upgrade from 0.4.37. Open **Phosphor.dmg** and drag Phosphor to Applications. **Phosphor.zip** is the same app if a disk image does not open.

Phosphor is not signed with an Apple Developer ID and is not notarized. On macOS 15 and later, right-click and Open does not bypass Gatekeeper. Open Phosphor once, then go to System Settings → Privacy & Security and click **Open Anyway**. On macOS 14, right-click Phosphor and choose **Open**.

## What you get since 0.4.37

- A floating HUD for AI usage, subscription cost, and GitHub pull-request efficiency. Rows stay grouped by company. Compact view, held credits, today's usage, and unused services folded at the bottom are unchanged.
- The usage chart includes today. Dates drop the repeated month inside the same month, for example `11/18`, `25`, `12/1`.
- Command-Shift-M shows a hidden HUD even when another app is in front. Caps Lock does not block it. The first Hide shows a short note that names that shortcut.
- Right-click anywhere on the HUD, including a service row, opens the same menu. A short click and a long hold both leave the menu open. Escape or a click outside closes it and leaves it closed. Hide is always on that row menu. Usage, billing, and Connect appear when that service has those actions.
- Dialogs come to the front, focus the first text field or the Extra accounts text view, and keep the whole string you type. Return, Escape, Cancel, and Command-W close the dialog they belong to.
- ROI, cost per pull request, and tokens per pull request use the same labeled window. The private-rank badge stays readable in English.
- Reset news can read the public OpenAI, Claude, and xAI status feeds. Those feeds are incident history, so the ticker usually stays hidden. A line appears only when a current title is about a reset, a rate limit, or a quota. A custom https feed URL is optional.
- An in-app update downloads Phosphor.zip only after its SHA-256 matches the digest on the GitHub release.
- Phone sync stays off until you turn it on. The pairing window says the traffic is local HTTP on the same Wi-Fi.

The menu and the bottom of the usage panel read `Φ · Phosphor · 0.5.0`.
