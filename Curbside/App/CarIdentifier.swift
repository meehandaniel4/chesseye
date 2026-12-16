import Foundation
import Security
import UIKit

/// Identifies the vehicle in a photo with Claude (Messages API, vision + structured output).
enum CarIdentifier {
    enum Failure: LocalizedError {
        case noKey, badKey, rateLimited, network(String), server(Int, String), refused, unreadable, notVehicle(String)

        var errorDescription: String? {
            switch self {
            case .noKey: "Add your Anthropic API key in Settings to start spotting."
            case .badKey: "Your API key was rejected. Check it in Settings."
            case .rateLimited: "Too many scans at once. Wait a moment and hold again."
            case .network(let m): "Check your connection and try again. (\(m))"
            case .server(let code, let m): "Recognition unavailable (\(code)). \(m)"
            case .refused: "That photo couldn't be checked. Try another angle."
            case .unreadable: "Couldn't read the result. Hold again."
            case .notVehicle(let why): why.isEmpty ? "No vehicle detected. Frame the whole vehicle." : why
            }
        }
    }

    static let defaultModel = "claude-opus-5-5"
    static let models: [(id: String, label: String)] = [
        ("claude-opus-5-5", "Claude Opus 5.5 (best)"),
        ("claude-sonnet-5-5", "Claude Sonnet 5.5 (faster)"),
        ("claude-haiku-5-5", "Claude Haiku 5.5 (cheapest)"),
    ]

    static var model: String {
        UserDefaults.standard.string(forKey: "model") ?? defaultModel
    }

    private static let instructions = """
    You are the recognition engine of Curbside, a car-spotting game. The player photographed a vehicle \
    on the street. Identify the single most prominent road vehicle (car, truck, van, SUV, motorcycle, bus, RV \
    or work vehicle). Be as specific as the photo allows: make, model, and trim or generation if visible.

    Set is_vehicle to false, with a short friendly rejection_reason, when there is no real road vehicle \
    (for example a toy, a picture on a screen or poster, a boat, a plane, a person, or a blurry/dark frame). \
    In that case fill the other fields with empty strings and zeros.

    years: the model year or generation range, e.g. "2019" or "2015-2021".
    body_type: one of sedan, coupe, convertible, hatchback, wagon, suv, pickup, van, sports, supercar, \
    motorcycle, commercial, other. Use sports for sports cars under about $250k and supercar above.
    color: the main paint colour in plain words, e.g. "red", "dark blue", "silver".
    value_low_usd / value_high_usd: realistic current US market value range in whole US dollars for this \
    vehicle in typical condition (used-market price for older cars; collector price for classics and exotics).
    screen_icon: true only if this model is widely famous from a film, TV series or video game; \
    screen_icon_note names it in a few words, otherwise empty.
    fun_fact: one short, true, interesting sentence about this model.
    """

    private static let schema: [String: Any] = [
        "type": "object",
        "properties": [
            "is_vehicle": ["type": "boolean"],
            "rejection_reason": ["type": "string"],
            "make": ["type": "string"],
            "model": ["type": "string"],
            "years": ["type": "string"],
            "body_type": ["type": "string", "enum": BodyType.allCases.map(\.rawValue)],
            "color": ["type": "string"],
            "value_low_usd": ["type": "integer"],
            "value_high_usd": ["type": "integer"],
            "screen_icon": ["type": "boolean"],
            "screen_icon_note": ["type": "string"],
            "fun_fact": ["type": "string"],
        ],
        "required": ["is_vehicle", "rejection_reason", "make", "model", "years", "body_type", "color",
                     "value_low_usd", "value_high_usd", "screen_icon", "screen_icon_note", "fun_fact"],
        "additionalProperties": false,
    ]

    static func identify(_ image: UIImage) async throws -> Identification {
        guard let key = Keychain.apiKey, !key.isEmpty else { throw Failure.noKey }
        guard let jpeg = image.downscaled(maxSide: 1280).jpegData(compressionQuality: 0.8) else { throw Failure.unreadable }

        var body: [String: Any] = [
            "model": model,
            "max_tokens": 4000,
            "system": instructions,
            "output_config": [
                "effort": "low",
                "format": ["type": "json_schema", "schema": schema],
            ],
            "messages": [[
                "role": "user",
                "content": [
                    ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg",
                                                 "data": jpeg.base64EncodedString()]],
                    ["type": "text", "text": "Identify this vehicle."],
                ],
            ]],
        ]

        // Server-side refusal fallbacks exist for Opus and Sonnet, not Haiku.
        let useFallbacks = !model.contains("haiku")
        if useFallbacks { body["fallbacks"] = "default" }

        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 90
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        if useFallbacks { req.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta") }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch is CancellationError {
            throw CancellationError()
        } catch let e as URLError where e.code == .cancelled {
            throw CancellationError()
        } catch {
            throw Failure.network(error.localizedDescription)
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        switch status {
        case 200: break
        case 401, 403: throw Failure.badKey
        case 429: throw Failure.rateLimited
        default:
            let message = (json?["error"] as? [String: Any])?["message"] as? String ?? ""
            throw Failure.server(status, message)
        }

        if json?["stop_reason"] as? String == "refusal" { throw Failure.refused }
        let blocks = json?["content"] as? [[String: Any]] ?? []
        let text = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
        guard let textData = text.data(using: .utf8),
              let id = try? JSONDecoder().decode(Identification.self, from: textData) else { throw Failure.unreadable }
        guard id.is_vehicle, !id.make.isEmpty else { throw Failure.notVehicle(id.rejection_reason) }
        return id
    }
}

// MARK: - Keychain

enum Keychain {
    private static let service = "com.danny.curbside"
    private static let account = "anthropic-api-key"

    static var apiKey: String? {
        get {
            let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: account,
                                    kSecReturnData as String: true]
            var out: AnyObject?
            guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
            return String(data: d, encoding: .utf8)
        }
        set {
            let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: account]
            SecItemDelete(q as CFDictionary)
            guard let v = newValue?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty else { return }
            var add = q
            add[kSecValueData as String] = Data(v.utf8)
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(add as CFDictionary, nil)
        }
    }
}

extension UIImage {
    func downscaled(maxSide: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxSide else { return self }
        let scale = maxSide / longest
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
