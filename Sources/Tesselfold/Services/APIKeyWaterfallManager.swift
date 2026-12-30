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

    public var defaultModel: String {
        switch self {
        case .gemini: return "gemini-2.5-flash"
        case .groq: return "llama-3.3-70b-versatile"
        case .openRouter: return "google/gemma-3-27b-it:free"
        case .openAI: return "gpt-4o-mini"
        case .anthropic: return "claude-3-5-haiku-latest"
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
    case allKeysFailed([String])

    public var errorDescription: String? {
        switch self {
        case .consentNotGranted:
            return "Explicit opt-in consent is required before sending document text to a third-party AI API."
        case .noConfiguredKeys:
            return "No API keys are configured yet. Add at least one API key in Settings → API Keys."
        case .allKeysFailed(let log):
            return "All configured API keys in the top-down waterfall failed:\n" + log.joined(separator: "\n")
        }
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

    public var slots: [APIKeySlot] {
        didSet { persistMetadata() }
    }

    public var hasGrantedThirdPartyAIConsent: Bool {
        didSet { defaults.set(hasGrantedThirdPartyAIConsent, forKey: Keys.aiConsentGranted) }
    }

    /// In-memory cache mirrored to macOS Keychain (never written to UserDefaults or JSON files).
    private var secretCache: [UUID: String] = [:]
    private let defaults = UserDefaults.standard

    public private(set) var lastWaterfallStatus: String = "Top-down waterfall ready. Row #1 is tried first, automatically falling back to Row #2, #3, etc."

    private init() {
        self.hasGrantedThirdPartyAIConsent = defaults.bool(forKey: Keys.aiConsentGranted)

        if let data = defaults.data(forKey: Keys.slotsMetadata),
           let decoded = try? JSONDecoder().decode([APIKeySlot].self, from: data),
           !decoded.isEmpty {
            self.slots = decoded
        } else {
            self.slots = [APIKeySlot(label: "", provider: .gemini)]
        }

        for slot in self.slots {
            secretCache[slot.id] = KeychainStore.readSecret(forAccount: slot.id.uuidString)
        }
    }

    public func secret(for slotID: UUID) -> String {
        secretCache[slotID] ?? ""
    }

    public func setSecret(_ newValue: String, for slotID: UUID) {
        secretCache[slotID] = newValue
        KeychainStore.saveSecret(newValue, forAccount: slotID.uuidString)
    }

    /// Triggered by clicking the "+" plus symbol button on the right of an API key textbox.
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
        KeychainStore.deleteSecret(forAccount: id.uuidString)
        secretCache.removeValue(forKey: id)
        if slots.count <= 1 {
            // Keep one clean empty row ready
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

    /// Executes a prompt strictly top-down through configured API keys, automatically falling back on errors/rate limits.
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
            } catch {
                // Sanitized log using only user's natural-language label (never raw key)
                attemptsLog.append("#\(rank) \(slot.effectiveLabel): fallback triggered (\(error.localizedDescription))")
            }
        }

        lastWaterfallStatus = "All \(activeSlots.count) API key(s) in the waterfall failed."
        throw WaterfallError.allKeysFailed(attemptsLog)
    }

    // MARK: - Provider HTTP Clients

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
            let urlStr = slot.customEndpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
            guard urlStr.hasPrefix("https://") else {
                throw NSError(domain: "TesselfoldAPI", code: 400, userInfo: [NSLocalizedDescriptionKey: "Custom endpoint must start with https://"])
            }
            return try await callOpenAICompatible(
                endpoint: urlStr,
                model: slot.effectiveModel,
                apiKey: apiKey,
                systemPrompt: systemPrompt,
                userPrompt: userPrompt
            )
        }
    }

    private func callGemini(model: String, apiKey: String, systemPrompt: String, userPrompt: String) async throws -> String {
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url, timeoutInterval: 35)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")

        let payload: [String: Any] = [
            "system_instruction": ["parts": [["text": systemPrompt]]],
            "contents": [["role": "user", "parts": [["text": userPrompt]]]],
            "generationConfig": ["temperature": 0.2]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validateHTTP(response)

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let text = parts.first?["text"] as? String else {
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
        var request = URLRequest(url: url, timeoutInterval: 35)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let payload: [String: Any] = [
            "model": model,
            "temperature": 0.2,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userPrompt]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validateHTTP(response)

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
        var request = URLRequest(url: url, timeoutInterval: 35)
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

        let (data, response) = try await URLSession.shared.data(for: request)
        try validateHTTP(response)

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = json["content"] as? [[String: Any]],
              let text = content.first?["text"] as? String else {
            throw NSError(domain: "TesselfoldAPI", code: 500, userInfo: [NSLocalizedDescriptionKey: "Unexpected Anthropic response format"])
        }
        return text
    }

    private func validateHTTP(_ response: URLResponse) throws {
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
    }

    private func persistMetadata() {
        if let data = try? JSONEncoder().encode(slots) {
            defaults.set(data, forKey: Keys.slotsMetadata)
        }
    }
}
