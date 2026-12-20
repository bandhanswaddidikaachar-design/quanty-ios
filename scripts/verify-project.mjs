#!/usr/bin/env node
/**
 * quanty-ios local verification.
 *
 * Runs on Windows/Linux/macOS with Node 18+. It checks project structure,
 * Info.plist permissions/URL scheme, XcodeGen source coverage, zero brand
 * display leaks, license notices, CI workflow wiring, asset catalog integrity,
 * secret hygiene and lightweight Swift bracket balance.
 *
 * It does NOT replace Swift compilation: run `xcodegen generate` +
 * `xcodebuild` on macOS (or the ios-build.yml workflow) to verify types.
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const results = { pass: [], fail: [], warn: [] };

function check(name, condition, detail = '') {
  if (condition) {
    results.pass.push(name);
  } else {
    results.fail.push(detail ? `${name}: ${detail}` : name);
  }
}

function warn(name, detail = '') {
  results.warn.push(detail ? `${name}: ${detail}` : name);
}

function abs(rel) {
  return path.join(ROOT, rel);
}

function exists(rel) {
  return fs.existsSync(abs(rel));
}

function read(rel) {
  return fs.readFileSync(abs(rel), 'utf8');
}

function isDir(rel) {
  return exists(rel) && fs.statSync(abs(rel)).isDirectory();
}

function walk(relDir, filter = () => true) {
  const out = [];
  const start = abs(relDir);
  if (!fs.existsSync(start)) return out;
  const stack = [start];
  while (stack.length) {
    const dir = stack.pop();
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      if (entry.name === '.git' || entry.name === 'node_modules') continue;
      const full = path.join(dir, entry.name);
      const rel = path.relative(ROOT, full).split(path.sep).join('/');
      if (entry.isDirectory()) {
        stack.push(full);
      } else if (filter(rel)) {
        out.push(rel);
      }
    }
  }
  return out.sort();
}

// ---------------------------------------------------------------------------
// 1. Required files
// ---------------------------------------------------------------------------
const REQUIRED_FILES = [
  'project.yml',
  'README.md',
  'LICENSE',
  'THIRD_PARTY_NOTICES.md',
  '.gitignore',
  '.github/workflows/ios-build.yml',
  'Quanty/Info.plist',
  'Quanty/Quanty.entitlements',
  'Quanty/QuantyApp.swift',
  'Quanty/App/AppConfig.swift',
  'Quanty/App/AppState.swift',
  'Quanty/App/RootView.swift',
  'Quanty/App/Theme.swift',
  'Quanty/App/BrandMark.swift',
  'Quanty/App/DeepLink.swift',
  'Quanty/App/SignInSheet.swift',
  'Quanty/Models/DecisionCard.swift',
  'Quanty/Models/OIDCModels.swift',
  'Quanty/Models/QuantyModels.swift',
  'Quanty/Models/ConnectorModels.swift',
  'Quanty/Services/PKCE.swift',
  'Quanty/Services/KeychainStore.swift',
  'Quanty/Services/OIDCClient.swift',
  'Quanty/Services/QuantyAPI.swift',
  'Quanty/Services/PairingStore.swift',
  'Quanty/Services/MobileConnectorService.swift',
  'Quanty/Services/CalendarService.swift',
  'Quanty/Services/RemindersService.swift',
  'Quanty/Services/HealthService.swift',
  'Quanty/Services/ContactsService.swift',
  'Quanty/Services/LocationService.swift',
  'Quanty/Services/NotificationService.swift',
  'Quanty/Services/SpeechRecognizerService.swift',
  'Quanty/Features/Chat/ChatView.swift',
  'Quanty/Features/Chat/QuantyWebView.swift',
  'Quanty/Features/Feed/FeedView.swift',
  'Quanty/Features/Brain/BrainView.swift',
  'Quanty/Features/Decisions/DecisionsView.swift',
  'Quanty/Features/Decisions/DecisionCardView.swift',
  'Quanty/Features/Apps/AppsCodeView.swift',
  'Quanty/Features/Voice/VoiceModeView.swift',
  'Quanty/Features/Pairing/QRScannerView.swift',
  'Quanty/Features/Pairing/QRCodeView.swift',
  'Quanty/Features/Pairing/PairingSheet.swift',
  'Quanty/Resources/Assets.xcassets/Contents.json',
  'Quanty/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json',
  'Quanty/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png',
  'Quanty/Resources/Assets.xcassets/AccentColor.colorset/Contents.json',
  'Quanty/Resources/Assets.xcassets/QuantyMark.imageset/Contents.json',
  'Quanty/Resources/Assets.xcassets/QuantyMark.imageset/quanty-mark.png',
  'QuantyTests/DecisionCardTests.swift',
  'QuantyTests/PKCETests.swift',
  'QuantyTests/DeepLinkTests.swift',
  'QuantyTests/ConnectorModelsTests.swift',
  'scripts/generate_icons.py',
  'scripts/verify-project.mjs',
];
for (const rel of REQUIRED_FILES) {
  check(`required file: ${rel}`, exists(rel), 'missing');
}

// ---------------------------------------------------------------------------
// 2. project.yml wiring
// ---------------------------------------------------------------------------
const projectYml = exists('project.yml') ? read('project.yml') : '';
check('project.yml: name Quanty', /^name:\s*Quanty\s*$/m.test(projectYml));
check('project.yml: bundle id in.quantrinity.quanty', projectYml.includes('PRODUCT_BUNDLE_IDENTIFIER: in.quantrinity.quanty'));
check('project.yml: iOS deployment target 17.0', /deploymentTarget:\s*\n\s*iOS:\s*"17\.0"/.test(projectYml) && /IPHONEOS_DEPLOYMENT_TARGET:\s*"17\.0"/.test(projectYml));
check('project.yml: Swift language version set', /SWIFT_VERSION:\s*"5\.0"/.test(projectYml));
check('project.yml: app target Quanty', /^\s{2}Quanty:\s*$/m.test(projectYml));
check('project.yml: test target QuantyTests', /^\s{2}QuantyTests:\s*$/m.test(projectYml) && /type:\s*bundle\.unit-test/.test(projectYml));
check('project.yml: scheme Quanty', /^schemes:\s*$/m.test(projectYml) && /^\s{2}Quanty:\s*$/m.test(projectYml));
check('project.yml: test host points at Quanty.app', projectYml.includes('TEST_HOST: "$(BUILT_PRODUCTS_DIR)/Quanty.app/Quanty"'));
check('project.yml: asset catalog app icon + accent color', projectYml.includes('ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon') && projectYml.includes('ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME: AccentColor'));
check('project.yml: entitlements + Info.plist wired', projectYml.includes('INFOPLIST_FILE: Quanty/Info.plist') && projectYml.includes('CODE_SIGN_ENTITLEMENTS: Quanty/Quanty.entitlements'));
check('project.yml: HealthKit framework linked', projectYml.includes('HealthKit.framework'));
check('project.yml: EventKit framework linked', projectYml.includes('EventKit.framework'));

const swiftFiles = walk('Quanty', (f) => f.endsWith('.swift'));
const testFiles = walk('QuantyTests', (f) => f.endsWith('.swift'));
check('Swift sources present under Quanty/', swiftFiles.length >= 35, `found ${swiftFiles.length}`);
check('XCTest files present under QuantyTests/', testFiles.length >= 4, `found ${testFiles.length}`);

// All source paths declared in project.yml must exist; all swift files must be inside declared source roots.
const declaredPaths = [...projectYml.matchAll(/^\s*-\s*path:\s*([A-Za-z0-9_./-]+)\s*$/gm)].map((m) => m[1]);
check('project.yml: declares Quanty and QuantyTests source paths', declaredPaths.includes('Quanty') && declaredPaths.includes('QuantyTests'), declaredPaths.join(', '));
for (const p of declaredPaths) {
  check(`project.yml source path exists: ${p}`, exists(p));
}
const undeclaredSwift = [...swiftFiles, ...testFiles].filter((f) => !declaredPaths.some((p) => f.startsWith(`${p}/`)));
check('all Swift files covered by project.yml sources', undeclaredSwift.length === 0, undeclaredSwift.join(', '));
const excludedSwift = (projectYml.match(/excludes:\s*\n((?:\s+-\s+"?[^"\n]+"?\s*\n)+)/g) || []).join('\n');
check('project.yml does not exclude Swift sources', !/\.swift/.test(excludedSwift));

// ---------------------------------------------------------------------------
// 3. Info.plist + entitlements
// ---------------------------------------------------------------------------
const infoPlist = exists('Quanty/Info.plist') ? read('Quanty/Info.plist') : '';
check('Info.plist: CFBundleDisplayName Quanty', infoPlist.includes('<key>CFBundleDisplayName</key>') && /<key>CFBundleDisplayName<\/key>\s*<string>Quanty<\/string>/.test(infoPlist));
check('Info.plist: bundle identifier uses build setting', infoPlist.includes('<string>$(PRODUCT_BUNDLE_IDENTIFIER)</string>'));
check('Info.plist: URL scheme quanty registered', /<key>CFBundleURLSchemes<\/key>\s*<array>\s*<string>quanty<\/string>\s*<\/array>/.test(infoPlist));
check('Info.plist: OIDC client id key present', infoPlist.includes('<key>QuantyOIDCClientID</key>'));
check('Info.plist: API base URL present', infoPlist.includes('<string>https://quanty.quantrinity.in</string>'));
check('Info.plist: ATS arbitrary loads disabled', /<key>NSAllowsArbitraryLoads<\/key>\s*<false\/>/.test(infoPlist));
const USAGE_KEYS = [
  'NSCalendarsUsageDescription',
  'NSCalendarsFullAccessUsageDescription',
  'NSCalendarsWriteOnlyAccessUsageDescription',
  'NSRemindersUsageDescription',
  'NSRemindersFullAccessUsageDescription',
  'NSHealthShareUsageDescription',
  'NSHealthUpdateUsageDescription',
  'NSContactsUsageDescription',
  'NSLocationWhenInUseUsageDescription',
  'NSCameraUsageDescription',
  'NSMicrophoneUsageDescription',
  'NSSpeechRecognitionUsageDescription',
];
for (const key of USAGE_KEYS) {
  check(`Info.plist usage string: ${key}`, new RegExp(`<key>${key}</key>\\s*<string>[^<]{20,}</string>`).test(infoPlist));
}
const entitlements = exists('Quanty/Quanty.entitlements') ? read('Quanty/Quanty.entitlements') : '';
check('entitlements: HealthKit entitlement', /<key>com\.apple\.developer\.healthkit<\/key>\s*<true\/>/.test(entitlements));

// ---------------------------------------------------------------------------
// 4. Feature wiring checks (real integrations, not placeholders)
// ---------------------------------------------------------------------------
const allSwift = [...swiftFiles, ...testFiles].map((f) => [f, read(f)]);
const combinedSwift = allSwift.map(([, src]) => src).join('\n');

function hasFile(pattern, needle, label) {
  const matches = allSwift.filter(([f, src]) => pattern.test(f) && src.includes(needle));
  check(label, matches.length > 0, `no file matching ${pattern} contains ${JSON.stringify(needle)}`);
}

hasFile(/Quanty\/Features\/Chat\/QuantyWebView\.swift$/, 'WKWebView', 'Chat: WKWebView wrapper');
hasFile(/Quanty\/Features\/Chat\/QuantyWebView\.swift$/, 'HTTPCookieStorage.shared.setCookie', 'Chat: mirrors web cookies for native session reuse');
hasFile(/Quanty\/App\/AppConfig\.swift$/, 'https://quanty.quantrinity.in', 'Config: Quanty web/API host');
hasFile(/Quanty\/Services\/OIDCClient\.swift$/, 'ASWebAuthenticationSession', 'Auth: ASWebAuthenticationSession');
hasFile(/Quanty\/Services\/OIDCClient\.swift$/, 'code_challenge_method', 'Auth: PKCE S256 authorization request');
hasFile(/Quanty\/Services\/OIDCClient\.swift$/, 'code_verifier', 'Auth: PKCE code_verifier token exchange');
hasFile(/Quanty\/Services\/OIDCClient\.swift$/, 'stateMismatch', 'Auth: state validation');
hasFile(/Quanty\/Services\/OIDCClient\.swift$/, 'nonceMismatch', 'Auth: nonce validation');
hasFile(/Quanty\/Services\/KeychainStore\.swift$/, 'SecItemAdd', 'Auth: Keychain storage');
hasFile(/Quanty\/Services\/PKCE\.swift$/, 'SHA256.hash', 'Auth: S256 SHA256');
hasFile(/Quanty\/App\/AppConfig\.swift$/, 'https://id.quantmail.in/oidc/.well-known/openid-configuration', 'Auth: QuantID OIDC discovery URL');
hasFile(/Quanty\/App\/AppConfig\.swift$/, 'quanty://auth/callback', 'Auth: redirect URI quanty://auth/callback');
hasFile(/Quanty\/Services\/QuantyAPI\.swift$/, '/api/plugins/quantos-ecosystem/connections', 'API: ecosystem connections endpoint');
hasFile(/Quanty\/Services\/QuantyAPI\.swift$/, '/api/cron/jobs', 'API: routines endpoint');
hasFile(/Quanty\/Services\/QuantyAPI\.swift$/, '/approvals', 'API: approvals endpoints');
hasFile(/Quanty\/Services\/QuantyAPI\.swift$/, '/v1/freefall/runs', 'API: FreeFall runs/ripcord endpoints');
hasFile(/Quanty\/Services\/QuantyAPI\.swift$/, '/api/profiles', 'API: Brain profiles endpoint');
hasFile(/Quanty\/Services\/QuantyAPI\.swift$/, '/soul', 'API: Brain SOUL.md endpoint');
hasFile(/Quanty\/Services\/MobileConnectorService\.swift$/, '/pending', 'Connector: pending queue');
hasFile(/Quanty\/Services\/MobileConnectorService\.swift$/, '/results/', 'Connector: result upload');
hasFile(/Quanty\/Services\/MobileConnectorService\.swift$/, '/pair', 'Connector: pairing endpoint');
hasFile(/Quanty\/Features\/Pairing\/QRScannerView\.swift$/, 'AVCaptureSession', 'Pairing: AVFoundation QR scanner');
hasFile(/Quanty\/Features\/Pairing\/QRCodeView\.swift$/, 'CIFilter.qrCodeGenerator', 'Pairing: native QR generation');
hasFile(/Quanty\/App\/DeepLink\.swift$/, 'case pair', 'Deep links: quanty://pair parsing');
hasFile(/Quanty\/Features\/Voice\/VoiceModeView\.swift$/, 'SpeechRecognizerService', 'Voice: native speech surface');
hasFile(/Quanty\/Services\/SpeechRecognizerService\.swift$/, 'SFSpeechRecognizer', 'Voice: SFSpeechRecognizer');
hasFile(/Quanty\/Services\/SpeechRecognizerService\.swift$/, 'AVAudioEngine', 'Voice: AVAudioEngine');
hasFile(/Quanty\/Services\/CalendarService\.swift$/, 'EKEventStore', 'Native: EventKit calendar');
hasFile(/Quanty\/Services\/RemindersService\.swift$/, 'requestFullAccessToReminders', 'Native: EventKit reminders');
hasFile(/Quanty\/Services\/HealthService\.swift$/, 'HKHealthStore', 'Native: HealthKit store');
hasFile(/Quanty\/Services\/HealthService\.swift$/, 'HKStatisticsQuery', 'Native: HealthKit query');
hasFile(/Quanty\/Services\/ContactsService\.swift$/, 'CNContactStore', 'Native: Contacts store');
hasFile(/Quanty\/Services\/LocationService\.swift$/, 'CLLocationManager', 'Native: CoreLocation');
hasFile(/Quanty\/Services\/NotificationService\.swift$/, 'UNUserNotificationCenter', 'Native: local notification timers');
hasFile(/Quanty\/Services\/NotificationService\.swift$/, 'canImport(AlarmKit)', 'Native: AlarmKit compile guard');
hasFile(/Quanty\/App\/RootView\.swift$/, 'QuantyTabBar', 'UI: custom 5-tab Muse-style dock');
hasFile(/Quanty\/Features\/Decisions\/DecisionCardView\.swift$/, 'Approve', 'UI: Decision Card approve action');
hasFile(/Quanty\/Features\/Decisions\/DecisionCardView\.swift$/, 'Reject', 'UI: Decision Card reject action');
hasFile(/Quanty\/Features\/Decisions\/DecisionCardView\.swift$/, 'Steer', 'UI: Decision Card steer action');

const tabs = ['chat', 'feed', 'brain', 'decisions', 'apps'];
for (const tab of tabs) {
  check(`AppTab includes ${tab}`, combinedSwift.includes(`case ${tab}`));
}
check('RootView renders all five tabs', tabs.every((tab) => read('Quanty/App/RootView.swift').includes(`.${tab}`)));

// Tests: key assertions present
const decisionTest = read('QuantyTests/DecisionCardTests.swift');
check('Tests: DecisionCard Codable decode test', decisionTest.includes('testDecodesCanonicalApprovalPayload') && decisionTest.includes('JSONDecoder().decode(DecisionCard.self'));
check('Tests: RFC 7636 S256 vector test', read('QuantyTests/PKCETests.swift').includes('E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM'));
check('Tests: deep link parser test', read('QuantyTests/DeepLinkTests.swift').includes('quanty://auth/callback'));
check('Tests: ticket parser test', decisionTest.includes('ApprovalTicket.parse'));

// ---------------------------------------------------------------------------
// 5. Display leak scan (user-facing app files)
// ---------------------------------------------------------------------------
const TECHNICAL_ALLOW = [/hermes-mobile-app-connector/gi, /X-Hermes-Mobile-Device-Token/gi];
const LEAK_RE = /(hermex|hermes|infinitary|nousresearch|nous\s+research|openmausbot|mausbot|\bnous\b)/gi;
const appFiles = walk('Quanty', (f) => /\.(swift|plist|json|strings|xcstrings)$/.test(f));
const leaks = [];
for (const file of appFiles) {
  const content = read(file);
  const lines = content.split(/\r?\n/);
  lines.forEach((line, index) => {
    let scrubbed = line;
    for (const allow of TECHNICAL_ALLOW) scrubbed = scrubbed.replace(allow, '');
    if (LEAK_RE.test(scrubbed)) {
      leaks.push(`${file}:${index + 1}: ${line.trim().slice(0, 140)}`);
    }
    LEAK_RE.lastIndex = 0;
  });
}
check('zero brand display leaks in Quanty/ app files', leaks.length === 0, leaks.join(' | '));

const infoLeaks = [];
for (const line of infoPlist.split(/\r?\n/)) {
  if (LEAK_RE.test(line)) infoLeaks.push(line.trim());
  LEAK_RE.lastIndex = 0;
}
check('zero brand display leaks in Info.plist', infoLeaks.length === 0, infoLeaks.join(' | '));

// Technical identifier only allowed in documented networking files
const techUsage = [];
for (const [file, src] of allSwift) {
  if (/hermes-mobile-app-connector|X-Hermes-Mobile-Device-Token/i.test(src)) techUsage.push(file);
}
const allowedTechFiles = [
  'Quanty/App/AppConfig.swift',
  'Quanty/Services/MobileConnectorService.swift',
  'Quanty/Services/QuantyAPI.swift',
  'Quanty/Models/DecisionCard.swift',
  'Quanty/Models/ConnectorModels.swift',
  'Quanty/Features/Decisions/DecisionCardView.swift',
];
const unexpectedTech = techUsage.filter((f) => !allowedTechFiles.includes(f));
check('internal connector identifier confined to networking/model files', unexpectedTech.length === 0, unexpectedTech.join(', '));
check('QuantyAPI keeps connector route namespace constant', read('Quanty/App/AppConfig.swift').includes('/api/plugins/hermes-mobile-app-connector'));

// No upstream directories / branding assets copied
check('no upstream HermesMobile/xcodeproj folders', !isDir('HermesMobile') && !isDir('Quanty.xcodeproj'));
const upstreamAssetHits = walk('.', (f) => /hermex|hermesmobile|infinitary/i.test(f) && !f.startsWith('scripts/') && !f.endsWith('THIRD_PARTY_NOTICES.md') && !f.endsWith('README.md'));
check('no upstream-named files copied', upstreamAssetHits.length === 0, upstreamAssetHits.join(', '));

// ---------------------------------------------------------------------------
// 6. Brand assets
// ---------------------------------------------------------------------------
function isPng(rel) {
  if (!exists(rel)) return false;
  const fd = fs.openSync(abs(rel), 'r');
  const buf = Buffer.alloc(8);
  fs.readSync(fd, buf, 0, 8, 0);
  fs.closeSync(fd);
  return buf.equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]));
}
check('AppIcon 1024 PNG signature valid', isPng('Quanty/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png'));
check('QuantyMark PNG signature valid', isPng('Quanty/Resources/Assets.xcassets/QuantyMark.imageset/quanty-mark.png'));
const appIconContents = JSON.parse(read('Quanty/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json'));
const iconFiles = (appIconContents.images || []).map((i) => i.filename).filter(Boolean);
check('AppIcon set has 18 entries and all files exist', iconFiles.length === 18 && iconFiles.every((f) => exists(`Quanty/Resources/Assets.xcassets/AppIcon.appiconset/${f}`)), `${iconFiles.length} files`);
const accent = JSON.parse(read('Quanty/Resources/Assets.xcassets/AccentColor.colorset/Contents.json'));
check('AccentColor colorset defined', Array.isArray(accent.colors) && accent.colors.length > 0);
const quantyMark = JSON.parse(read('Quanty/Resources/Assets.xcassets/QuantyMark.imageset/Contents.json'));
check('QuantyMark imageset references PNG', (quantyMark.images || []).some((i) => i.filename === 'quanty-mark.png'));

// ---------------------------------------------------------------------------
// 7. CI workflow
// ---------------------------------------------------------------------------
const workflow = exists('.github/workflows/ios-build.yml') ? read('.github/workflows/ios-build.yml') : '';
const workflowNeedles = [
  ['runs-on: macos-latest', /runs-on:\s*macos-latest/],
  ['actions/checkout@v4', /actions\/checkout@v4/],
  ['xcodegen install', /brew install xcodegen/],
  ['xcodegen generate', /xcodegen generate/],
  ['xcodebuild simulator build', /-sdk iphonesimulator/],
  ['generic iOS Simulator destination', /generic\/platform=iOS Simulator/],
  ['CODE_SIGNING_ALLOWED=NO', /CODE_SIGNING_ALLOWED=NO/],
  ['xcodebuild test', /xcodebuild test/],
  ['iOS Simulator test destination', /platform=iOS Simulator,id=/],
  ['unsigned IPA packaging', /Quanty-unsigned\.ipa/],
  ['upload-artifact@v4', /actions\/upload-artifact@v4/],
  ['workflow_dispatch', /workflow_dispatch:/],
  ['push main/master triggers', /branches:\s*\[main,\s*master\]/],
];
for (const [label, re] of workflowNeedles) {
  check(`workflow: ${label}`, re.test(workflow));
}
check('workflow: uploads ios-build-logs artifact', workflow.includes('name: ios-build-logs'));
check('workflow: uploads quanty-ios-unsigned-ipa artifact', workflow.includes('name: quanty-ios-unsigned-ipa'));

// ---------------------------------------------------------------------------
// 8. License / third-party notices
// ---------------------------------------------------------------------------
const license = exists('LICENSE') ? read('LICENSE') : '';
check('LICENSE: MIT text', license.includes('MIT License') && license.includes('Permission is hereby granted, free of charge'));
check('LICENSE: Quantrinity copyright', /Copyright \(c\) 2026 Quantrinity/.test(license));

const notices = exists('THIRD_PARTY_NOTICES.md') ? read('THIRD_PARTY_NOTICES.md') : '';
const noticeNeedles = [
  'uzairansaruzi/hermex',
  'c48f89889310c9ed25e2fe4d95fcdc1d53c54622',
  'infinitary-labs/infinitary-apps',
  '25421a2271a69a8a268bdd9752dfdbf279c44d47',
  'MIT',
  'Uzair Ansar',
  'Infinitary Labs, Inc.',
  'mana-voice',
  'GPL',
  'OpenMausBot',
  'modifications',
];
for (const needle of noticeNeedles) {
  check(`THIRD_PARTY_NOTICES: mentions ${needle}`, notices.toLowerCase().includes(needle.toLowerCase()));
}
check('THIRD_PARTY_NOTICES: includes both full MIT license bodies', (notices.match(/Permission is hereby granted, free of charge/g) || []).length >= 2);

// ---------------------------------------------------------------------------
// 9. Secret scan
// ---------------------------------------------------------------------------
const SECRET_PATTERNS = [
  ['private key block', /-----BEGIN [A-Z ]*PRIVATE KEY-----/],
  ['GitHub token', /\b(ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}/],
  ['GitHub fine-grained token', /github_pat_[A-Za-z0-9_]{20,}/],
  ['OpenAI/Anthropic style key', /\bsk-[A-Za-z0-9_-]{20,}/],
  ['AWS access key', /\bAKIA[0-9A-Z]{16}\b/],
  ['Google API key', /\bAIza[0-9A-Za-z_-]{20,}/],
  ['Slack token', /\bxox[baprs]-[A-Za-z0-9-]{10,}/],
  ['GitLab token', /\bglpat-[A-Za-z0-9_-]{10,}/],
  ['literal JWT', /\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}/],
  ['hardcoded client_secret', /client_secret\s*[:=]\s*["'][A-Za-z0-9_-]{8,}["']/i],
];
const textFiles = walk('.', (f) => /\.(swift|mjs|js|ts|py|yml|yaml|json|plist|md|entitlements|strings|xml|txt)$/.test(f) && !f.startsWith('.git/'));
const secretHits = [];
for (const file of textFiles) {
  const content = read(file);
  const lines = content.split(/\r?\n/);
  for (const [label, re] of SECRET_PATTERNS) {
    lines.forEach((line, index) => {
      if (re.test(line)) secretHits.push(`${file}:${index + 1} [${label}]`);
    });
  }
}
check('secret scan: no credentials/keys committed', secretHits.length === 0, secretHits.join(' | '));
check('secret scan: no .env file present', !exists('.env'));
const envLike = walk('.', (f) => /(^|\/)\.env(\.|$)/.test(f));
check('secret scan: no env files present', envLike.length === 0, envLike.join(', '));

// ---------------------------------------------------------------------------
// 10. Lightweight Swift syntax sanity (bracket balance, @main count)
// ---------------------------------------------------------------------------
function scanSwiftBalance(file, source) {
  const stack = [];
  const pairs = { '}': '{', ')': '(', ']': '[' };
  let line = 1;
  let i = 0;
  const n = source.length;
  while (i < n) {
    const ch = source[i];
    const next = source[i + 1] || '';
    if (ch === '\n') {
      line += 1;
      i += 1;
      continue;
    }
    // line comment
    if (ch === '/' && next === '/') {
      while (i < n && source[i] !== '\n') i += 1;
      continue;
    }
    // block comment (supports nesting)
    if (ch === '/' && next === '*') {
      let depth = 1;
      i += 2;
      while (i < n && depth > 0) {
        if (source[i] === '\n') line += 1;
        if (source[i] === '/' && source[i + 1] === '*') {
          depth += 1;
          i += 2;
        } else if (source[i] === '*' && source[i + 1] === '/') {
          depth -= 1;
          i += 2;
        } else {
          i += 1;
        }
      }
      continue;
    }
    // raw single-line string "#..."#
    if (ch === '#' && next === '"') {
      i += 2;
      while (i < n) {
        if (source[i] === '\n') line += 1;
        if (source[i] === '"' && source[i + 1] === '#') {
          i += 2;
          break;
        }
        i += 1;
      }
      continue;
    }
    // multiline string """..."""
    if (ch === '"' && next === '"' && source[i + 2] === '"') {
      i += 3;
      while (i < n) {
        if (source[i] === '\n') line += 1;
        if (source[i] === '\\') {
          i += 2;
          continue;
        }
        if (source[i] === '"' && source[i + 1] === '"' && source[i + 2] === '"') {
          i += 3;
          break;
        }
        i += 1;
      }
      continue;
    }
    // normal string
    if (ch === '"') {
      i += 1;
      while (i < n) {
        if (source[i] === '\\') {
          if (source[i + 1] === '(') {
            // interpolation: skip until matching ) with nested parens
            i += 2;
            let depth = 1;
            while (i < n && depth > 0) {
              if (source[i] === '(') depth += 1;
              else if (source[i] === ')') depth -= 1;
              else if (source[i] === '"') {
                // nested string inside interpolation
                i += 1;
                while (i < n && source[i] !== '"') {
                  if (source[i] === '\\') i += 1;
                  i += 1;
                }
              }
              i += 1;
            }
            continue;
          }
          i += 2;
          continue;
        }
        if (source[i] === '"') {
          i += 1;
          break;
        }
        if (source[i] === '\n') line += 1;
        i += 1;
      }
      continue;
    }
    if (ch === '{' || ch === '(' || ch === '[') {
      stack.push({ ch, line });
      i += 1;
      continue;
    }
    if (ch === '}' || ch === ')' || ch === ']') {
      const top = stack.pop();
      if (!top || top.ch !== pairs[ch]) {
        return { ok: false, detail: `${file}:${line} unmatched '${ch}'` };
      }
      i += 1;
      continue;
    }
    i += 1;
  }
  if (stack.length) {
    const top = stack[stack.length - 1];
    return { ok: false, detail: `${file}:${top.line} unclosed '${top.ch}'` };
  }
  return { ok: true };
}

const balanceErrors = [];
for (const [file, source] of allSwift) {
  const res = scanSwiftBalance(file, source);
  if (!res.ok) balanceErrors.push(res.detail);
  if (!file.endsWith('.swift')) continue;
  if (!/\bimport\s+(SwiftUI|Foundation|UIKit|WebKit|XCTest)\b/.test(source)) {
    balanceErrors.push(`${file}: missing expected framework import`);
  }
}
check('Swift bracket balance across all files', balanceErrors.length === 0, balanceErrors.join(' | '));

const mainCount = allSwift.filter(([, src]) => /^\s*@main\b/m.test(src)).length;
check('exactly one @main entry point', mainCount === 1, `found ${mainCount}`);

// Duplicate top-level type names
const typeNames = new Map();
for (const [file, src] of allSwift) {
  for (const m of src.matchAll(/^(?:public\s+|internal\s+|private\s+|final\s+|@MainActor\s+)*(class|struct|enum|protocol|actor)\s+([A-Za-z_][A-Za-z0-9_]*)/gm)) {
    const name = m[2];
    if (['Coordinator', 'CodingKeys'].includes(name)) continue;
    if (!typeNames.has(name)) typeNames.set(name, []);
    typeNames.get(name).push(file);
  }
}
const duplicates = [...typeNames.entries()].filter(([, files]) => new Set(files).size > 1);
check('no duplicate top-level type names', duplicates.length === 0, duplicates.map(([n, f]) => `${n} (${[...new Set(f)].join(', ')})`).join(' | '));

// Non-ASCII/control characters in Swift sources
const controlHits = [];
for (const [file, src] of allSwift) {
  const lines = src.split(/\r?\n/);
  lines.forEach((ln, idx) => {
    if (/[\u0000-\u0008\u000B\u000C\u000E-\u001F]/.test(ln)) controlHits.push(`${file}:${idx + 1}`);
  });
}
check('no control characters in Swift sources', controlHits.length === 0, controlHits.join(', '));

// ---------------------------------------------------------------------------
// Report
// ---------------------------------------------------------------------------
const total = results.pass.length + results.fail.length;
console.log('quanty-ios verification');
console.log('=======================');
console.log(`root: ${ROOT}`);
console.log(`swift files: ${swiftFiles.length} app, ${testFiles.length} test`);
console.log('');
for (const w of results.warn) console.log(`WARN  ${w}`);
if (results.warn.length) console.log('');
for (const f of results.fail) console.log(`FAIL  ${f}`);
console.log(`PASS ${results.pass.length}/${total}  FAIL ${results.fail.length}`);
if (results.fail.length === 0) {
  console.log('');
  console.log('All structural, branding, license, workflow and hygiene checks passed.');
  console.log('Swift compilation is intentionally NOT verified on this host (no Xcode/swiftc); CI ios-build.yml compiles and runs XCTest on macOS.');
  process.exit(0);
} else {
  process.exit(1);
}
