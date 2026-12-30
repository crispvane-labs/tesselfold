# Privacy Policy — Tesselfold

**Effective Date:** 30 December 2026  
**Public Privacy Policy URL:** https://www.crispvanelabs.com/tesselfold

## 1. Zero-PII Local-First Architecture

Tesselfold is designed from the ground up as a local-first, zero-PII macOS application:
- **No User Accounts:** Tesselfold does not require sign-up, login, or account creation.
- **No Telemetry or Analytics:** Tesselfold collects zero usage analytics, crash telemetry, advertising identifiers, or behavioral tracking data.
- **Local Document Storage Only:** All documents remain strictly on your local Mac inside your chosen folder (default: `~/Documents/Tesselfold_graph_view_in_document_data`), accessed via macOS App Sandbox Security-Scoped Bookmarks.

## 2. Optional Third-Party AI Analysis (Explicit Opt-In Consent)

In compliance with **Apple App Review Guideline 5.1.2(i)** and the **Australian Privacy Act 1988 (APP 1.7–1.9 Automated Decision-Making transparency)**:
- Tesselfold never transmits document text to any external AI service automatically.
- Outbound AI keyword extraction and Library of Congress Classification (A–Z) analysis run **only** when you manually configure your own API key(s) in `Settings → API Keys` **and** grant explicit opt-in consent (revocable at any time).
- Only excerpts from your explicitly selected document(s) are transmitted (over HTTPS with HTTP redirects disabled). If Priority #1 fails, the same selected text is sent to Priority #2, #3, etc. in top-down waterfall order. Clicking **Test Waterfall Connection** sends only a minimal `"Ping"` check (no document text).
- Your API keys are stored exclusively in **macOS Keychain** (`kSecAttrSynchronizable = false`, `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`) and are never written to plaintext preferences, logs, or source repositories. Data sent to third-party AI providers is governed by the privacy policy of the provider(s) you configure.

## 3. Automated Decision-Making (APP 1.7–1.9)

Tesselfold does not perform automated decision-making that produces legal or similarly significant effects on individuals. Optional AI features solely organize user-selected text into visual keyword graphs for personal study and document navigation.
