# Security Policy — Tesselfold

## Supported Versions

Security patches are provided for the latest release of Tesselfold on macOS (Apple silicon `arm64` / Universal).

## Security Architecture

- **macOS App Sandbox:** Enabled (`com.apple.security.app-sandbox = true`) with least-privilege entitlements and hardened runtime signing (`--options runtime`).
- **Document Parsing Hardening:** Strict size caps (10 MiB plain text/HTML/RTF, 80 MiB archives/PDFs, 50 MiB decompressed ZIP entry cap), stored ZIP `compressedSize == uncompressedSize` verification, ZIP-slip path rejection, explicit `DOCTYPE`/`ENTITY` rejection + `XMLParser.shouldResolveExternalEntities = false` (anti-XXE), linear `O(n)` HTML stripping, and resolved-path workspace containment.
- **Prompt Injection & Network Defense:** Optional AI keyword analysis wraps excerpts inside per-request random nonce boundaries, validates strict JSON responses (capped at 512 KiB, 36 keywords, 60 edges, exact LCC A–Z letters, verbatim keyword presence), enforces strict HTTPS endpoint & Gemini model allow-lists, and uses an ephemeral `URLSession` that refuses all HTTP redirects.
- **Secret Protection:** User-supplied API keys are stored exclusively in macOS Keychain (`kSecClassGenericPassword`, `kSecAttrSynchronizable = false`, `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`).

## Reporting a Vulnerability (EU CRA Art. 14 Readiness)

To report a security vulnerability privately, please use the responsible disclosure instructions at:
https://www.crispvanelabs.com/tesselfold

- Initial acknowledgement target: within 24 hours.
- Critical/High security patch & advisory target: within 72 hours.
