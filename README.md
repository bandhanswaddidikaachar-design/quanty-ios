# Quanty for iOS (`quanty-ios`)

Native SwiftUI companion app for **Quanty** by **Quantrinity** — a Muse-style
5-tab iPhone/iPad client for `https://quanty.quantrinity.in` with QuantID OIDC
PKCE sign-in, Infinitary-style Decision Cards, a native Brain editor, the Quanty
Mobile Connector (EventKit, HealthKit, Contacts, CoreLocation, timers, voice) and a
QuantCode / Quantrinity apps launcher.

- Bundle id: `in.quantrinity.quanty`
- Deployment target: iOS 17.0 (iPhone + iPad)
- Language: Swift (Swift 5 language mode under the Xcode 16+/Swift 6 compiler)
- Project generation: [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`project.yml`)
- License: MIT (`LICENSE`); upstream MIT references in `THIRD_PARTY_NOTICES.md`

> **Local compile status:** this scaffolding was authored on a Windows host
> without `xcodebuild`/`swiftc`. Structural, branding, license, workflow, asset and
> bracket-balance checks run via `node scripts/verify-project.mjs`; the first real
> compile and XCTest run happens in GitHub Actions (`ios-build.yml`) on
> `macos-latest`.

---

## 1. What is genuinely functional vs scaffolded

### Genuinely functional (real APIs, no hardcoded demo data)

| Area | What works |
| --- | --- |
| App shell | Dark obsidian `#070812` + prism accent theme, orbit-Q mark drawn in SwiftUI, 5-tab glass dock (Chat, Feed, Brain, Decisions, Apps & Code), toasts, deep-link routing (`quanty://open/...`). |
| Chat | `WKWebView` loads `https://quanty.quantrinity.in` with native header, host status pill, voice sheet button, sign-in sheet button, pull-to-refresh (`UIRefreshControl`), progress indicator, error + retry, external scheme handoff, and cookie mirroring into `HTTPCookieStorage` so native API calls reuse the dashboard session. |
| Sign-in | QuantID OIDC Authorization Code + PKCE (S256) via `ASWebAuthenticationSession`: discovery at `https://id.quantmail.in/oidc/.well-known/openid-configuration` (fallback `/.well-known/openid-configuration`), authorization request with `state` + `nonce` + `code_challenge`, callback parsing for `quanty://auth/callback`, state/nonce validation, token exchange at the discovered token endpoint, refresh-token support, ID-token claim display. Tokens stored in Keychain (`KeychainStore`/`AuthStore`), never UserDefaults. |
| Feed | Signed-in view queries `GET /api/cron/jobs` (routines/briefing digests) and `GET /api/plugins/quantos-ecosystem/connections` (QuantMail + Quantrinity app health). Honest loading, empty and error states; nothing is fabricated when the server returns nothing or 404/401. |
| Brain | Signed-in view loads `GET /api/profiles`, selects the default profile, loads `SOUL.md` from the real `GET /api/profiles/{profile}/soul` endpoint and saves with `PUT` (JSON `{content, text}`). `USER.md`, `MEMORY.md`, `GOALS.md` try documented candidate file routes (`/api/profiles/{p}/files/{f}`, `/api/memory/files/{f}`, `/api/files/{f}`) and show an honest "not exposed on this server" state if none exist. Notebooks/Playbooks open the Quanty web workspace. |
| Decisions | Loads live approvals from `/api/plugins/{quantos-ecosystem,quantcode-bridge,quanty-phone-control,freefall-bridge}/approvals`, tolerantly decodes Decision Cards (title/action summary, risk badge, evidence, target, expiry), and posts Approve / Reject / Steer to `POST /api/plugins/{plugin}/approvals/{id}/{approve|reject|steer}`. Server errors stay visible on screen (card is only removed after a 2xx). FreeFall section lists `GET /v1/freefall/runs` and pulls `POST /v1/freefall/runs/{id}/ripcord` with confirmation. |
| Apps & Code | QuantCode quick launch (in-app Chat tab or Safari), live Quantrinity app health list from the connections endpoint, paired-device panel, native pairing QR generation (`CIFilter.qrCodeGenerator`), camera QR scanning (`AVCaptureSession`), manual link/code entry, unpair. |
| Quanty Mobile Connector | Pairing: create/fetch code via `POST/GET /api/plugins/hermes-mobile-app-connector/pair` (dashboard session), claim via `POST .../pair` with `{code, device_id, device_name, platform: "ios"}` or locally from a QR embedding `device_id` + `token`; credentials stored in Keychain. Polling: `POST .../devices/{id}/pending` every 12 s with `X-Hermes-Mobile-Device-Token`, dispatches commands, posts results to `POST .../devices/{id}/results/{reqId}`. |
| Native services | Real async/await wrappers: `EventKit` calendar list/create and reminders list/create (iOS 17 full-access APIs), `HealthKit` authorization + steps/active energy/heart rate summary + water/body-mass writes, `Contacts` search, `CoreLocation` when-in-use current location, `UserNotifications` timers/alarms. |
| Connector commands | `ping`, `calendar.list`, `calendar.create`, `reminders.list`, `reminders.create`, `health.summary`, `health.logWater`, `health.logBodyMass`, `contacts.search`, `location.current`, `alarms.schedule`/`timer` (seconds or ISO `fire_at`), `alarms.cancel`, `freefall.ripcord`. Unknown commands return a structured error result to the server. |
| Voice mode | Native sheet using `SFSpeechRecognizer` + `AVAudioEngine` with explicit speech/microphone permission handling, live transcript, copy-to-clipboard and "Open Chat". |
| Tests | `QuantyTests`: DecisionCard decoding (canonical + alternate keys + risk mapping + envelope parse + round-trip), PKCE S256 RFC 7636 vector, deep-link and pairing payload parsing, HMAC ticket envelope parser, connector/connection/routine/FreeFall payload parsing. |

### Scaffolded / contract-dependent (honest limitations)

- **Connector wire shapes:** the Host 1 `hermes-mobile-app-connector` request/response
  JSON shapes are not in this repo; decoders accept multiple key variants and every
  failure is surfaced in the UI. Verify field names against Host 1 during CI/Agent 8
  integration; adjust `MobileConnectorService` if needed.
- **Approval decision path:** the app POSTs to
  `/api/plugins/{plugin}/approvals/{id}/{approve|reject|steer}` with
  `{decision, approval_id, note}` (plus `instruction`/`steer` for steer). If a plugin
  exposes a different sub-route, `submitDecision(card:decision:note:)` in
  `QuantyAPI.swift` is the single place to change.
- **Brain non-SOUL files:** `USER.md`/`MEMORY.md`/`GOALS.md` use candidate routes and
  show an honest unavailable state when the server does not expose them. `SOUL.md`
  uses the verified `/api/profiles/{profile}/soul` contract discovered in the
  quanty-agent desktop client.
- **QuantMail highlights:** Feed shows live QuantMail connection status and scopes; it
  does not fetch email bodies because no QuantMail digest endpoint is wired yet.
- **FreeFall routes:** `/v1/freefall/runs` and `/v1/freefall/runs/{id}/ripcord` follow
  the Wave 48 quant-ai contract; if the host proxies them elsewhere, update
  `AppConfig.endpoint(path:)` call sites in `QuantyAPI`.
- **AlarmKit:** `#if canImport(AlarmKit)` + `@available(iOS 26.0, *)` is used only to
  report capability. Actual timer/alarm scheduling always uses local notifications,
  which is compile-safe on Xcode 16/26 and works on iOS 17+.
- **Voice mode:** transcription is local/Apple Speech only; it does not auto-send the
  transcript into the web chat (copy or switch to Chat). The remote
  `/api/audio/transcribe` route is not wired.
- **Push notifications:** no APNs/blind push relay is implemented (the upstream relay
  was intentionally excluded).
- **Signing / App Store:** CI produces simulator builds, tests, and an **unsigned**
  `.ipa` only. App Store signing, provisioning, HealthKit capability enablement in
  App Store Connect, and TestFlight are out of scope for this scaffold.
- **iOS 17-only APIs:** uses `requestFullAccessToEvents`, `requestFullAccessToReminders`,
  `AVAudioApplication.requestRecordPermission()`, `@Observable`-free `ObservableObject`
  and `NavigationStack`.

---

## 2. Architecture

```
quanty-ios/
├── project.yml                       XcodeGen project (app + unit tests + scheme)
├── .github/workflows/ios-build.yml   macOS CI: build, test, unsigned IPA, artifacts
├── Quanty/
│   ├── Info.plist                    Bundle id, quanty:// URL scheme, usage strings
│   ├── Quanty.entitlements           HealthKit entitlement
│   ├── QuantyApp.swift               @main entry, URL handling, bootstrap
│   ├── App/
│   │   ├── AppConfig.swift           Endpoints, OIDC client id, connector namespace
│   │   ├── AppState.swift            Auth/selection/badge/toast state
│   │   ├── RootView.swift            5-tab shell + custom glass tab bar
│   │   ├── Theme.swift               Obsidian + prism design tokens & controls
│   │   ├── BrandMark.swift           Orbit-Q mark + wordmark
│   │   ├── DeepLink.swift            quanty:// auth/pair/open parsing + QR payloads
│   │   └── SignInSheet.swift         QuantID sign-in / sign-out sheet
│   ├── Models/
│   │   ├── DecisionCard.swift        DecisionCard, RiskLevel, EvidenceItem, ApprovalTicket
│   │   ├── OIDCModels.swift          Discovery, token response, stored session, AuthStore
│   │   ├── QuantyModels.swift        Connections, routines, Brain docs, FreeFall runs
│   │   └── ConnectorModels.swift     Pending request queue + result JSON value
│   ├── Services/
│   │   ├── PKCE.swift                S256 verifier/challenge + JWT claims decode
│   │   ├── KeychainStore.swift       Generic-password Keychain wrapper
│   │   ├── OIDCClient.swift          Discovery + ASWebAuthenticationSession + tokens
│   │   ├── QuantyAPI.swift           REST client (approvals, connections, routines…)
│   │   ├── PairingStore.swift        Keychain pairing credentials
│   │   ├── MobileConnectorService.swift  Pairing, polling, command dispatch
│   │   ├── CalendarService.swift     EventKit calendar
│   │   ├── RemindersService.swift    EventKit reminders
│   │   ├── HealthService.swift       HealthKit summary + writes
│   │   ├── ContactsService.swift     Contacts lookup
│   │   ├── LocationService.swift     CoreLocation current location
│   │   ├── NotificationService.swift Timers/alarms (local notifications)
│   │   ├── SpeechRecognizerService.swift  Speech + AVAudioEngine
│   │   └── NativeServiceError.swift  Shared service errors + ISO8601 helpers
│   ├── Features/
│   │   ├── Chat/                     ChatView, QuantyWebView (WKWebView + cookies)
│   │   ├── Feed/                     FeedView + FeedViewModel
│   │   ├── Brain/                    BrainView + BrainViewModel
│   │   ├── Decisions/                DecisionsView, DecisionCardView, FreeFall ripcord
│   │   ├── Apps/                     AppsCodeView (QuantCode, apps, pairing)
│   │   ├── Voice/                    VoiceModeView
│   │   └── Pairing/                  QRScannerView, QRCodeView, PairingSheet
│   └── Resources/Assets.xcassets/    AppIcon (18 sizes), AccentColor, QuantyMark
├── QuantyTests/                      XCTest unit tests (no external dependencies)
├── scripts/
│   ├── generate_icons.py             Builds opaque AppIcon PNGs from brand icon-512
│   └── verify-project.mjs            Local structure/brand/license/hygiene verifier
├── README.md · THIRD_PARTY_NOTICES.md · LICENSE
```

### Tabs

| Tab | Purpose | Data source |
| --- | --- | --- |
| **Chat** | Web-backed Quanty chat with native chrome and session sharing | `https://quanty.quantrinity.in` in `WKWebView` |
| **Feed** | Morning briefing, routine digests, QuantMail highlights | `/api/cron/jobs`, `/api/plugins/quantos-ecosystem/connections` |
| **Brain** | Editable `SOUL.md`, `USER.md`, `MEMORY.md`, `GOALS.md` + library links | `/api/profiles`, `/api/profiles/{p}/soul`, candidate file routes |
| **Decisions** | Decision Card deck + FreeFall ripcord | `/api/plugins/*/approvals`, `/v1/freefall/runs{/id/ripcord}` |
| **Apps & Code** | QuantCode launch, Quantrinity app health, paired iPhone connector, capabilities | connections endpoint + connector API |

---

## 3. QuantID OIDC PKCE flow

1. App fetches OIDC discovery (`https://id.quantmail.in/oidc/.well-known/openid-configuration`).
2. Generates a 43-char URL-safe `code_verifier`, `code_challenge = BASE64URL(SHA256(verifier))`, random `state` and `nonce`.
3. Opens `authorization_endpoint` in `ASWebAuthenticationSession` (shared Safari session, not ephemeral) with `redirect_uri=quanty://auth/callback`, `client_id`, scopes `openid profile email offline_access`.
4. Receives `quanty://auth/callback?code=...&state=...`, verifies `state`, exchanges the code at `token_endpoint` with `code_verifier` (`application/x-www-form-urlencoded`).
5. Checks the ID-token `nonce` claim (signature verified by the server/TLS; the client only decodes claims for display/checks).
6. Saves `{accessToken, refreshToken, idToken, expiresAt, subject, email, name}` in the **Keychain** (`oidc.session.v1`). `refresh(refreshToken:)` is implemented and ready to hook into a 401 retry.

**Client ID configuration:** defaults to `in.quantrinity.quanty` (`AppConfig.oidcDefaultClientID`).
Override without code changes by editing `QuantyOIDCClientID` in `Quanty/Info.plist`
(e.g. `quanty-agent` if QuantID registers the shared public client), or at runtime via
`UserDefaults.standard.set("quanty-agent", forKey: "quanty.oidcClientID")`. This is a
public PKCE client — never put a client secret in the app.

---

## 4. API + connector contract

Base host: `https://quanty.quantrinity.in` (override `QuantyAPIBaseURL` in Info.plist).

| Method | Path | Auth | Used by |
| --- | --- | --- | --- |
| GET | `/api/status` | none | Host status pill |
| GET | `/api/plugins/quantos-ecosystem/connections` | bearer/cookie | Feed, Apps & Code |
| GET | `/api/cron/jobs` | bearer/cookie | Feed |
| GET | `/api/plugins/{plugin}/approvals` | bearer/cookie | Decisions (plugins: `quantos-ecosystem`, `quantcode-bridge`, `quanty-phone-control`, `freefall-bridge`) |
| POST | `/api/plugins/{plugin}/approvals/{id}/{approve\|reject\|steer}` | bearer/cookie | Decision Card actions |
| GET | `/v1/freefall/runs` | bearer/cookie | FreeFall run list |
| POST | `/v1/freefall/runs/{id}/ripcord` | bearer/cookie | Ripcord |
| GET | `/api/profiles` | bearer/cookie | Brain profile list |
| GET/PUT | `/api/profiles/{profile}/soul` | bearer/cookie | Brain `SOUL.md` |
| GET/PUT | candidate `/api/profiles/{p}/files/{f}` → `/api/memory/files/{f}` → `/api/files/{f}` | bearer/cookie | Brain `USER.md`/`MEMORY.md`/`GOALS.md` |
| POST/GET | `/api/plugins/hermes-mobile-app-connector/pair` | dashboard session | Create/fetch pairing code; claim with `{code, device_id, device_name, platform}` |
| POST | `/api/plugins/hermes-mobile-app-connector/devices/{id}/pending` | `X-Hermes-Mobile-Device-Token` | Poll pending commands |
| POST | `/api/plugins/hermes-mobile-app-connector/devices/{id}/results/{reqId}` | `X-Hermes-Mobile-Device-Token` | Post command result `{request_id, ok, result, error, completed_at}` |
| GET | `/api/plugins/hermes-mobile-app-connector/requests/{reqId}` | dashboard session | Documented connector status route (available for follow-up) |

The connector plugin path/header keep their historical technical names so Host 1's
existing plugin works; they are never shown in UI (see `THIRD_PARTY_NOTICES.md`).
Auth precedence: Keychain bearer token when present, plus `Cookie` headers from
`HTTPCookieStorage` mirrored out of the `WKWebView` cookie store. Sessions created by
logging in inside the Chat web view work for native reads/writes too.

### Connector command payloads

Pending entries accept `{id|request_id, type|kind|command|action, payload|params|arguments|...}`
or flat fields. Normalized command names replace `.`/`-`/`:` with `_`.

| Command | Payload | Result |
| --- | --- | --- |
| `ping` / `device_info` | — | `{pong, platform, alarm_kit_detected, capabilities}` |
| `calendar.list` | `start?, end?, limit?` | `{events: [...], count}` |
| `calendar.create` | `title, start (ISO), end?, notes?, location?, all_day?` | `{event}` |
| `reminders.list` | `include_completed?, limit?` | `{reminders: [...], count}` |
| `reminders.create` | `title, notes?, due?` | `{reminder}` |
| `health.summary` | `days?` | `{stepsToday, activeEnergyTodayKcal, latestHeartRateBPM, generatedAt}` |
| `health.logWater` | `liters` | `{logged_liters, type}` |
| `health.logBodyMass` | `kilograms` | `{logged_kilograms, type}` |
| `contacts.search` | `query?, limit?` | `{contacts: [...], count}` |
| `location.current` | — | `{latitude, longitude, horizontalAccuracy, altitude, timestamp}` |
| `alarms.schedule` | `title?, seconds` **or** `fire_at (ISO)` | `{alarm: {id, title, fireAt, scheduler}}` |
| `alarms.cancel` | `id` | `{cancelled}` |
| `freefall.ripcord` | `run_id` | `{ripcord, run_id}` |

---

## 5. Deep links, pairing & permissions

**URL scheme `quanty`** (`Info.plist` → `CFBundleURLTypes`):

- `quanty://auth/callback?code=...&state=...` — OIDC redirect.
- `quanty://pair?code=...` (optional `device_id`, `token`, `base_url`) — QR pairing.
- `quanty://open/{chat|feed|brain|decisions|apps}` — in-app route.

**Pairing flow (desktop → iPhone):** Apps & Code → *Create pairing code* (dashboard
session) → shows a generated QR (`quanty://pair?code=...`) and the text code → on the
desktop Quanty Connections screen enter/scan the code → desktop `POST /pair` issues
pairing → on iPhone scan a Quanty pairing QR (camera sheet) or paste a
`quanty://pair?code=...` link / bare code → iPhone `POST /pair` claims it and stores
`{baseURL, deviceID, deviceToken, deviceName}` in Keychain → poll loop starts.
A QR that embeds `device_id` + `token` pairs locally without a claim request.

**Permissions** (all requested lazily, each with a clear error):

| Capability | Info.plist keys | Service |
| --- | --- | --- |
| Calendar | `NSCalendarsUsageDescription`, `NSCalendarsFullAccessUsageDescription`, `NSCalendarsWriteOnlyAccessUsageDescription` | `CalendarService` |
| Reminders | `NSRemindersUsageDescription`, `NSRemindersFullAccessUsageDescription` | `RemindersService` |
| HealthKit | `NSHealthShareUsageDescription`, `NSHealthUpdateUsageDescription` + `com.apple.developer.healthkit` entitlement | `HealthService` |
| Contacts | `NSContactsUsageDescription` | `ContactsService` |
| Location | `NSLocationWhenInUseUsageDescription` | `LocationService` |
| Camera (QR) | `NSCameraUsageDescription` | `QRScannerView` |
| Voice | `NSMicrophoneUsageDescription`, `NSSpeechRecognitionUsageDescription` | `SpeechRecognizerService` |
| Timers/alarms | Local notifications (system prompt) | `NotificationService` |

---

## 6. Build, test & CI

### Locally (macOS with Xcode 16+)

```bash
brew install xcodegen
xcodegen generate
xcodebuild -project Quanty.xcodeproj -scheme Quanty -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build

# unit tests (pick any available simulator from `xcrun simctl list devices available`)
xcodebuild test -project Quanty.xcodeproj -scheme Quanty \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

Open `Quanty.xcodeproj` in Xcode to run on a device (set your team + HealthKit
capability in App Store Connect).

Regenerate brand icons (optional, needs Pillow):

```bash
python scripts/generate_icons.py --source "C:\New folder (2)\brand\quanty-v2\icon-512.png"
```

Run local structural verification (Node 18+, works on Windows):

```bash
node scripts/verify-project.mjs
```

It checks required files, `project.yml` source coverage, Info.plist keys/URL scheme,
usage descriptions, feature wiring, zero brand leaks in app files, asset catalog,
workflow steps, license notices, secret hygiene and Swift bracket balance. It is
**not** a compiler.

### GitHub Actions — `.github/workflows/ios-build.yml`

- Trigger: `push` to `main`/`master`, pull requests, `workflow_dispatch`.
- Runner: `macos-latest`, timeout 45 min.
- Steps: checkout → print Xcode/Swift/runtimes → `brew install xcodegen` →
  `xcodegen generate` → simulator build
  (`xcodebuild -project Quanty.xcodeproj -scheme Quanty -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath build CODE_SIGNING_ALLOWED=NO build`)
  → dynamically select the newest available iPhone simulator (Python over
  `xcrun simctl list devices available -j`) → `xcodebuild test` on that simulator →
  best-effort unsigned device build (`-sdk iphoneos`, `CODE_SIGNING_ALLOWED=NO`) →
  package `Payload/Quanty.app` into `Quanty-unsigned.ipa` + `.sha256`.
- Artifacts: `ios-build-logs` (`build.log`, `test.log`, `device-build.log`,
  `TestResults.xcresult`, always uploaded) and `quanty-ios-unsigned-ipa`
  (`Quanty-unsigned.ipa`, `.sha256`, when the device build succeeds).
- The unsigned `.ipa` is for inspection/sideload experiments only; it is not signed
  for App Store or TestFlight.

---

## 7. License

MIT — see `LICENSE`. Upstream MIT references and explicit exclusions are documented
in `THIRD_PARTY_NOTICES.md`.
