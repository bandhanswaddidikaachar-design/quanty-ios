# Third-Party Notices

`quanty-ios` is a Quantrinity application. Its SwiftUI source is an original
clean-room implementation that reuses architectural **patterns** (not source
files, assets or branding) from the permissively licensed MIT projects below.
No upstream source file was copied verbatim into this repository.

## Upstream references

### 1. uzairansaruzi/hermex

- Repository: https://github.com/uzairansaruzi/hermex
- Commit inspected: `c48f89889310c9ed25e2fe4d95fcdc1d53c54622` (default branch `master`)
- SPDX license: `MIT`
- Copyright: Copyright (c) 2026 Uzair Ansar
- License file: `LICENSE` at the commit above
- Patterns referenced (re-implemented from scratch for Quanty):
  - SwiftUI companion-app structure: dedicated `App/`, `Models/`, `Services/`, `Features/` groups and an XcodeGen-generated Xcode project.
  - Tolerant decoding of server payloads so unknown fields never crash the app.
  - Native shell + `WKWebView` pattern for a web-backed chat surface with native chrome.
  - `ASWebAuthenticationSession` + PKCE (S256) sign-in with Keychain-backed session storage.
- Files copied: **none**.
- Modifications / divergences: every identifier, view, model and service was written
  for Quanty (`in.quantrinity.quanty`); upstream `HermesMobile` sources, assets,
  themes, push relay code and "Hermex"/"Hermes" branding are **not** included.

### 2. infinitary-labs/infinitary-apps (`ios/`)

- Repository: https://github.com/infinitary-labs/infinitary-apps
- Commit inspected: `25421a2271a69a8a268bdd9752dfdbf279c44d47` (default branch `main`)
- SPDX license: `MIT`
- Copyright: Copyright (c) 2026 Infinitary Labs, Inc.
- License file: `LICENSE` at the commit above
- Patterns referenced (re-implemented from scratch for Quanty):
  - Decision Card deck UX: Action Summary, Risk Badge, Evidence section and explicit Approve / Reject / Steer actions.
  - QR-code pairing with a custom URL scheme (`quanty://pair?code=...`) and camera scanning.
  - Relay/transport separation for device commands (Quanty uses its own authenticated Quanty Mobile Connector queue; the upstream blind push relay is not included).
- Files copied: **none**.
- Modifications / divergences: the Decision Card model, card view, risk taxonomy,
  pairing flow, QR scanner, connector polling and push/relay code were written for
  Quanty. No "Infinitary" names, icons, entitlements, widgets or notification
  extensions are included.

### 3. Quantrinity brand assets

- Source: `brand/quanty-v2/` (Quantrinity-owned Quanty v2 brand kit: `icon-512.png`,
  `wordmark-quanty.svg`, `preview-dark.png`).
- Usage: AppIcon geometry generated from `icon-512.png` via
  `scripts/generate_icons.py` (opaque PNGs, 20 pt through 1024 pt marketing icon),
  `QuantyMark.imageset` copied from `icon-512.png`, and color tokens derived from
  the dark obsidian `#070812` + prism accent palette.

## Explicit exclusions

The following were **not** used, copied or referenced in code, assets or strings:

- `milind-soni/mana-voice` — no license (all rights reserved): zero lines copied.
- Any GPL / AGPL / SSPL / source-unavailable code, including retired GPL components.
- `OpenMausBot` enterprise/ folders and any `OpenMausBot` / `MausBot` branding.
- Upstream Hermex/Hermes/Infinitary names, logos, themes, icons, screenshots, push
  relay services or icons; all user-facing strings in the app say **Quanty** /
  **Quantrinity** (or the product names QuantMail, QuantGit, QuantCode, QuantCooks,
  QuantZing).

## Internal technical identifiers

Two server-side technical identifiers intentionally retain historical names so the
existing Host 1 Quanty Mobile Connector plugin keeps working:

- Plugin route namespace: `/api/plugins/hermes-mobile-app-connector`
- Device token header: `X-Hermes-Mobile-Device-Token`

These strings appear only in networking code (`AppConfig`, `QuantyAPI`,
`MobileConnectorService`, `DecisionCard` source routing) and are never rendered in
UI copy. User-facing labels call the feature **Quanty Mobile Connector**.

## Full upstream MIT license texts

### uzairansaruzi/hermex

```
MIT License

Copyright (c) 2026 Uzair Ansar

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### infinitary-labs/infinitary-apps

```
MIT License

Copyright (c) 2026 Infinitary Labs, Inc.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
