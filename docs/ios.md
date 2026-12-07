# Phosphor on iPhone (0.4.51)

The app and Home Screen widget show usage from **one** paired Mac or Windows PC, using the [same Wi-Fi protocol as Android](android.md). They do not read your other apps, create an account, or use a hosted service. Pair only on a trusted network: the desktop serves the usage rows and bearer token over local HTTP, not HTTPS.

## Install on a development iPhone

Requires an iPhone on iOS 17 or later, a Mac with Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen), and an Apple Developer Program team that can register App Groups. A free Apple ID can sign some apps through Xcode's Personal Team, but cannot provision the App Groups capability required to share the snapshot and Keychain credential with this widget. Use the Simulator without a paid account.

1. From the repository root run `xcodegen generate --spec ios/project.yml`, then open `ios/Phosphor.xcodeproj`.
2. Choose a bundle ID you own, such as `com.yourcompany.phosphor`. At the project level in **Build Settings**, set `PHOSPHOR_BUNDLE_ID` to that ID. The app uses that ID, the widget uses the ID with `.widget` appended, and both use `group.<your-bundle-id>`. Set this again after regeneration or pass it to the archive script below.
3. In the Apple Developer portal, register those two explicit App IDs, enable App Groups on both, and associate both with that one App Group. In Xcode, add your Apple ID under **Settings → Accounts** and select the same team with **Automatically manage signing** in **Signing & Capabilities** for **Phosphor** and **PhosphorWidget**.
4. Connect and trust the iPhone, enable **Settings → Privacy & Security → Developer Mode** if prompted (restart and confirm), select the iPhone destination and the **Phosphor** scheme, then **Run**. The app embeds the widget; don't install the extension separately.

## Pair and add the widget

1. Connect both devices to the same trusted Wi-Fi. In desktop Phosphor choose **Phone sync (same Wi-Fi)** on Mac or check **Phone sync** on Windows. Allow incoming connections if the desktop firewall asks.
2. Open Phosphor on iPhone. Tap **Scan QR Code** (allow camera access) or enter the displayed IPv4 address, port (47321–47330), and six-digit code. The QR fills the form; review it and tap **Pair**. Allow **Local Network** access at the prompt. If declined, enable it in **Settings → Privacy & Security → Local Network** and retry (generate a fresh code if needed).
3. Touch and hold the Home Screen, choose **Edit → Add Widget** (or **+**, depending on iOS), search for **Phosphor**, select the small or medium **Phosphor Usage** widget, and tap **Add Widget**.
4. The app refreshes when opened and via **Refresh** or pull-to-refresh. The widget uses the shared snapshot and requests a refresh approximately every 15 minutes, subject to WidgetKit scheduling and local-network availability. If the computer is off, Phosphor is closed, or the network changes, the last snapshot stays visible with its age; it is not live data. Tap the widget to open the app. To switch computers, use **Forget Desktop** and pair again.

## Private TestFlight or signed export

A paid Apple Developer Program team must set up the two App IDs and App Group as above, have an Apple Distribution certificate **with its private key** available in the signing Mac's Keychain (or let Xcode provision one), and create an iOS app record in App Store Connect for the **app** bundle ID. For unattended provisioning, provide an authorized App Store Connect team API key via `APPLE_API_KEY_PATH` (path to the downloaded `.p8`), `APPLE_API_KEY_ID`, and `APPLE_API_ISSUER_ID`. Keep the key and any signing identities outside the repository. If not passing an API key, sign in to Xcode with an account authorized to sign and upload for your team.

```sh
# Set APPLE_TEAM_ID and PHOSPHOR_BUNDLE_ID in the environment first.
bash ios/archive.sh export      # App Store Connect-signed IPA in ios/DerivedData/distribution/export
bash ios/archive.sh testflight  # Upload a signed archive to App Store Connect
```

The export IPA is for App Store Connect; it is **not** a sideloadable download. To share with testers, let the upload process, complete any requested compliance details, and assign the build to an internal TestFlight group (external testing may require Beta App Review). Testers accept the invitation on iPhone and install in Apple's **TestFlight** app. Do not submit the build for App Store review or enable public distribution. Do not advertise an IPA or TestFlight link in draft release notes until your team has verified that install path on an iPhone.

## Simulator checks

```sh
xcodegen generate --spec ios/project.yml
xcodebuild -project ios/Phosphor.xcodeproj -scheme Phosphor \
  -destination 'platform=iOS Simulator,name=iPhone 17' test
```

Use manual entry or a `phosphor://pair` deep link in the Simulator; physical camera scanning and device Local Network permission require an iPhone to verify. Simulator installs do not verify development signing, device installation, or TestFlight.
