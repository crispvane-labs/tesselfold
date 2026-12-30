import Foundation
import Observation

public enum APIProviderKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case gemini
    case groq
    case openRouter
    case openAI
    case anthropic
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gemini: return "Google Gemini API"
        case .groq: return "Groq (OpenAI-Compatible)"
        case .openRouter: return "OpenRouter"
        case .openAI: return "OpenAI-Compatible"
        case .anthropic: return "Anthropic Claude API"
        case .custom: return "Custom OpenAI-Compatible URL"
        }
    }

    /// M8 fix: Updated to current non-retired December 2026 model defaults.
    public var defaultModel: String {
        switch self {
        case .gemini: return "gemini-3.5-flash-lite"
        case .groq: return "openai/gpt-oss-120b"
        case .openRouter: return "google/gemma-3-27b-it:free"
        case .openAI: return "gpt-6-luna"
        case .anthropic: return "claude-haiku-5-5"
        case .custom: return "default"
        }
    }
}

/// Metadata stored in UserDefaults (zero secret keys stored here; raw API keys live strictly in macOS Keychain).
public struct APIKeySlot: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var label: String
    public var provider: APIProviderKind
    public var customEndpointURL: String
    public var customModelName: String

    public init(
        id: UUID = UUID(),
        label: String = "",
        provider: APIProviderKind = .gemini,
        customEndpointURL: String = "",
        customModelName: String = ""
    ) {
        self.id = id
        self.label = label
        self.provider = provider
        self.customEndpointURL = customEndpointURL
        self.customModelName = customModelName
    }

    public var effectiveLabel: String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? provider.displayName : trimmed
    }

    public var effectiveModel: String {
        let trimmed = customModelName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? provider.defaultModel : trimmed
    }
}

public struct WaterfallResponse: Sendable {
    public let text: String
    public let usedLabel: String
    public let provider: APIProviderKind
    public let attemptsLog: [String]
}

public enum WaterfallError: LocalizedError, Sendable {
    case consentNotGranted
    case noConfiguredKeys
    case responseTooLarge
    case allKeysFailed([String])

    public var errorDescription: String? {
        switch self {
        case .consentNotGranted:
            return "Explicit opt-in consent is required before sending document text to a third-party AI API."
        case .noConfiguredKeys:
            return "No API keys are configured yet. Add at least one API key in Settings → API Keys."
        case .responseTooLarge:
            return "AI provider response exceeded the 5 MiB safety limit."
        case .allKeysFailed(let log):
            return "All configured API keys in the top-down waterfall failed:\n" + log.joined(separator: "\n")
        }
    }
}

/// H3 fix: Refuses all HTTP redirects so API keys and document text are never forwarded to another host.
private final class NoRedirectSessionDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

@MainActor
@Observable
public final class APIKeyWaterfallManager {
    public static let shared = APIKeyWaterfallManager()

    private enum Keys {
        static let slotsMetadata = "tesselfold.apiKeys.slots.v1"
        static let aiConsentGranted = "tesselfold.ai.explicitConsentGranted.v1"
    }

    private static let maxResponseBytes = 5 * 1024 * 1024

    public var slots: [APIKeySlot] {
        didSet { persistMetadata() }
    }

    public var hasGrantedThirdPartyAIConsent: Bool {
        didSet { defaults.set(hasGrantedThirdPartyAIConsent, forKey: Keys.aiConsentGranted) }
    }

    private var secretCache: [UUID: String] = [:]
    private let defaults = UserDefaults.standard
    private let redirectDelegate = NoRedirectSessionDelegate()
    private let secureSession: URLSession

    public private(set) var lastKeychainError: String?
    public private(set) var lastWaterfallStatus: String = "Top-down waterfall ready. Row #1 is tried first, automatically falling back to Row #2, #3, etc."

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.urlCache = nil
        self.secureSession = URLSession(configuration: config, delegate: redirectDelegate, delegateQueue: nil)

        self.hasGrantedThirdPartyAIConsent = defaults.bool(forKey: Keys.aiConsentGranted)

        if let data = defaults.data(forKey: Keys.slotsMetadata),
           let decoded = try? JSONDecoder().decode([APIKeySlot].self, from: data),
           !decoded.isEmpty {
            self.slots = decoded
        } else {
            self.slots = [APIKeySlot(label: "", provider: .gemini)]
        }

        for slot in self.slots {
            do {
                secretCache[slot.id] = try KeychainStore.readSecret(forAccount: slot.id.uuidString)
            } catch {
                secretCache[slot.id] = ""
                lastKeychainError = error.localizedDescription
            }
        }
    }

    public func secret(for slotID: UUID) -> String {
        secretCache[slotID] ?? ""
    }

    public func setSecret(_ newValue: String, for slotID: UUID) {
        do {
            try KeychainStore.saveSecret(newValue, forAccount: slotID.uuidString)
            secretCache[slotID] = newValue
            lastKeychainError = nil
        } catch {
            lastKeychainError = error.localizedDescription
        }
    }

    public func addSlotBelow(after slotID: UUID?) {
        let newSlot = APIKeySlot(label: "", provider: .gemini)
        if let slotID, let idx = slots.firstIndex(where: { $0.id == slotID }) {
            slots.insert(newSlot, at: idx + 1)
        } else {
            slots.append(newSlot)
        }
        secretCache[newSlot.id] = ""
    }

    public func removeSlot(id: UUID) {
        do {
            try KeychainStore.deleteSecret(forAccount: id.uuidString)
            lastKeychainError = nil
        } catch {
            lastKeychainError = error.localizedDescription
        }
        secretCache.removeValue(forKey: id)
        if slots.count <= 1 {
            let fresh = APIKeySlot(label: "", provider: .gemini)
            slots = [fresh]
            secretCache[fresh.id] = ""
        } else {
            slots.removeAll { $0.id == id }
        }
    }

    public func moveSlotUp(id: UUID) {
        guard let idx = slots.firstIndex(where: { $0.id == id }), idx > 0 else { return }
        slots.swapAt(idx, idx - 1)
    }

    public func moveSlotDown(id: UUID) {
        guard let idx = slots.firstIndex(where: { $0.id == id }), idx < slots.count - 1 else { return }
        slots.swapAt(idx, idx + 1)
    }

    public var configuredKeyCount: Int {
        slots.filter { !secret(for: $0.id).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    public var configuredProviderNamesSummary: String {
        let names = slots.compactMap { slot -> String? in
            let key = secret(for: slot.id).trimmingCharacters(in: .whitespacesAndNewlines)
            return key.isEmpty ? nil : "\(slot.effectiveLabel) (\(slot.provider.displayName))"
        }
        return names.isEmpty ? "None configured yet" : names.joined(separator: " → ")
    }

    /// Executes a prompt strictly top-down through configured API keys, re-checking consent before every provider.
    public func executePromptWithWaterfall(
        systemPrompt: String,
        userPrompt: String
    ) async throws -> WaterfallResponse {
        guard hasGrantedThirdPartyAIConsent else {
            lastWaterfallStatus = WaterfallError.consentNotGranted.localizedDescription
            throw WaterfallError.consentNotGranted
        }

        let activeSlots: [(APIKeySlot, String)] = slots.compactMap { slot in
            let key = secret(for: slot.id).trimmingCharacters(in: .whitespacesAndNewlines)
            return key.isEmpty ? nil : (slot, key)
        }

        guard !activeSlots.isEmpty else {
            lastWaterfallStatus = WaterfallError.noConfiguredKeys.localizedDescription
            throw WaterfallError.noConfiguredKeys
        }

        var attemptsLog: [String] = []

        for (index, pair) in activeSlots.enumerated() {
            // M5 fix: Re-verify consent and task cancellation before every fallback provider attempt
            try Task.checkCancellation()
            guard hasGrantedThirdPartyAIConsent else {
                lastWaterfallStatus = WaterfallError.consentNotGranted.localizedDescription
                throw WaterfallError.consentNotGranted
            }

            let (slot, apiKey) = pair
            let rank = index + 1
            do {
                let text = try await callProvider(
                    slot: slot,
                    apiKey: apiKey,
                    systemPrompt: systemPrompt,
                    userPrompt: userPrompt
                )
                attemptsLog.append("#\(rank) \(slot.effectiveLabel): succeeded")
                lastWaterfallStatus = "Succeeded via Priority #\(rank) (\(slot.effectiveLabel))."
                return WaterfallResponse(
                    text: text,
                    usedLabel: slot.effectiveLabel,
                    provider: slot.provider,
                    attemptsLog: attemptsLog
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                attemptsLog.append("#\(rank) \(slot.effectiveLabel): fallback triggered (\(error.localizedDescription))")
            }
        }

        lastWaterfallStatus = "All \(activeSlots.count) API key(s) in the waterfall failed."
        throw WaterfallError.allKeysFailed(attemptsLog)
    }

    // MARK: - Validated Provider HTTP Clients

    private func callProvider(
        slot: APIKeySlot,
        apiKey: String,
        systemPrompt: String,
        userPrompt: String
    ) async throws -> String {
        switch slot.provider {
        case .gemini:
            return try await callGemini(model: slot.effectiveModel, apiKey: apiKey, systemPrompt: systemPrompt, userPrompt: userPrompt)
        case .groq:
            return try await callOpenAICompatible(
                endpoint: "https://api.groq.com/openai/v1/chat/completions",
                model: slot.effectiveModel,
                apiKey: apiKey,
                systemPrompt: systemPrompt,
                userPrompt: userPrompt
            )
        case .openRouter:
            return try await callOpenAICompatible(
                endpoint: "https://openrouter.ai/api/v1/chat/completions",
                model: slot.effectiveModel,
                apiKey: apiKey,
                systemPrompt: systemPrompt,
                userPrompt: userPrompt
            )
        case .openAI:
            return try await callOpenAICompatible(
                endpoint: "https://api.openai.com/v1/chat/completions",
                model: slot.effectiveModel,
                apiKey: apiKey,
                systemPrompt: systemPrompt,
                userPrompt: userPrompt
            )
        case .anthropic:
            return try await callAnthropic(model: slot.effectiveModel, apiKey: apiKey, systemPrompt: systemPrompt, userPrompt: userPrompt)
        case .custom:
            let validatedURL = try validateCustomHTTPSURL(slot.customEndpointURL)
            return try await callOpenAICompatible(
                endpoint: validatedURL.absoluteString,
                model: slot.effectiveModel,
                apiKey: apiKey,
                systemPrompt: systemPrompt,
                userPrompt: userPrompt
            )
        }
    }

    /// M9 fix: Strict HTTPS endpoint validation rejecting userinfo, fragments, and link-local/internal metadata hosts.
    private func validateCustomHTTPSURL(_ raw: String) throws -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              let host = components.host?.lowercased(), !host.isEmpty,
              components.user == nil, components.password == nil,
              components.fragment == nil,
              let url = components.url else {
            throw NSError(domain: "TesselfoldAPI", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid custom HTTPS endpoint URL."])
        }

        let blockedHosts = ["169.254.169.254", "metadata.google.internal", "localhost", "127.0.0.1", "::1"]
        if blockedHosts.contains(host) || host.hasSuffix(".internal") || host.hasSuffix(".local") {
            throw NSError(domain: "TesselfoldAPI", code: 400, userInfo: [NSLocalizedDescriptionKey: "Custom endpoint host is not permitted."])
        }
        return url
    }

    /// M9 fix: Allow-list Gemini model names so path segments cannot be injected.
    private func validateGeminiModelName(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._")
        guard !trimmed.isEmpty,
              trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }),
              !trimmed.contains("..") else {
            throw NSError(domain: "TesselfoldAPI", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid Gemini model name."])
        }
        return trimmed
    }

    private func callGemini(model: String, apiKey: String, systemPrompt: String, userPrompt: String) async throws -> String {
        let safeModel = try validateGeminiModelName(model)
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(safeModel):generateContent") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")

        let payload: [String: Any] = [
            "system_instruction": ["parts": [["text": systemPrompt]]],
            "contents": [["role": "user", "parts": [["text": userPrompt]]]]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let data = try await executeBoundedRequest(request)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let text = parts.compactMap({ $0["text"] as? String }).first else {
            throw NSError(domain: "TesselfoldAPI", code: 500, userInfo: [NSLocalizedDescriptionKey: "Unexpected Gemini response format"])
        }
        return text
    }

    private func callOpenAICompatible(
        endpoint: String,
        model: String,
        apiKey: String,
        systemPrompt: String,
        userPrompt: String
    ) async throws -> String {
        guard let url = URL(string: endpoint) else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let payload: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userPrompt]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let data = try await executeBoundedRequest(request)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let text = message["content"] as? String else {
            throw NSError(domain: "TesselfoldAPI", code: 500, userInfo: [NSLocalizedDescriptionKey: "Unexpected OpenAI-compatible response format"])
        }
        return text
    }

    private func callAnthropic(model: String, apiKey: String, systemPrompt: String, userPrompt: String) async throws -> String {
        guard let url = URL(string: "https://api.anthropic.com/v1/messages") else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

        let payload: [String: Any] = [
            "model": model,
            "max_tokens": 4096,
            "system": systemPrompt,
            "messages": [["role": "user", "content": userPrompt]]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let data = try await executeBoundedRequest(request)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = json["content"] as? [[String: Any]],
              let textBlock = content.first(where: { ($0["type"] as? String) == "text" }),
              let text = textBlock["text"] as? String else {
            throw NSError(domain: "TesselfoldAPI", code: 500, userInfo: [NSLocalizedDescriptionKey: "Unexpected Anthropic response format"])
        }
        return text
    }

    private func executeBoundedRequest(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await secureSession.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        guard (200...299).contains(http.statusCode) else {
            throw NSError(
                domain: "TesselfoldAPI",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"]
            )
        }
        guard data.count <= Self.maxResponseBytes else {
            throw WaterfallError.responseTooLarge
        }
        return data
    }

    private func persistMetadata() {
        if let data = try? JSONEncoder().encode(slots) {
            defaults.set(data, forKey: Keys.slotsMetadata)
        }
    }
}
