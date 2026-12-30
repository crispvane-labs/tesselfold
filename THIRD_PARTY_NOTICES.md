# Third-Party Notices & Consent — Tesselfold

## Native Apple Frameworks

Tesselfold is built natively using Apple macOS system frameworks:
- Swift Standard Library & Observation
- SwiftUI & AppKit
- CoreServices (`FSEventStream`)
- Compression (`COMPRESSION_ZLIB`)
- CryptoKit
- PDFKit
- Security (macOS Keychain)
- ServiceManagement (`SMAppService`)

No third-party runtime packages or remote executable scripts are bundled.

## Optional User-Configured AI Endpoints

When explicitly enabled by the user with their own API keys and opt-in consent, Tesselfold communicates over HTTPS strictly with the user-selected AI API provider(s) configured in `Settings → API Keys`.
