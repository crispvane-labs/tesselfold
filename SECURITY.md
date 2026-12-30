# Security Policy — Tesselfold

## Supported Versions

Security patches are provided for the latest release of Tesselfold on macOS (Apple silicon `arm64` / Universal).

## Security Architecture

- **macOS App Sandbox:** Enabled (`com.apple.security.app-sandbox = true`) with least-privilege entitlements.
- **Document Parsing Hardening:** Clean-room OOXML `.docx` and `.pages` ZIP extraction enforces a strict 50 MB uncompressed payload limit (anti-ZIP-bomb) and disables XML external entity resolution (`XMLParser.shouldResolveExternalEntities = false`, anti-XXE).
- **Prompt Injection Defense:** Optional AI keyword analysis wraps document text inside explicit `<UNTRUSTED_DOCUMENT_DATA>` delimiters and strictly validates structured JSON responses against typed Swift `Codable` models.
- **Secret Protection:** User-supplied API keys are stored exclusively in macOS Keychain (`kSecClassGenericPassword`, `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`).

## Reporting a Vulnerability (EU CRA Art. 14 Readiness)

To report a security vulnerability privately, please use the responsible disclosure instructions at:
https://www.crispvanelabs.com/tesselfold

- Initial acknowledgement target: within 24 hours.
- Critical/High security patch & advisory target: within 72 hours.
