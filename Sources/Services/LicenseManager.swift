import AppKit
import CryptoKit
import Foundation
import IOKit
import Observation

enum LicenseProvider: String, Codable, CaseIterable, Identifiable, Sendable {
    case polar = "polar"
    case gumroad = "gumroad"
    case yfAppsDirect = "yfAppsDirect"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .polar: return "Polar.sh"
        case .gumroad: return "Gumroad"
        case .yfAppsDirect: return "YF Apps Direct"
        }
    }
}

enum LicenseStatus: Equatable {
    case trial(daysRemaining: Int)
    case licensed(planName: String, maskedKey: String, provider: LicenseProvider)
    case trialExpired

    var isUnlocked: Bool {
        switch self {
        case .trial, .licensed: return true
        case .trialExpired: return false
        }
    }

    var badgeText: String {
        switch self {
        case .trial(let days):
            return days == 1 ? "Trial · 1 day left" : "Trial · \(days) days left"
        case .licensed(let plan, _, _):
            return "\(plan) Licensed"
        case .trialExpired:
            return "Trial Ended · Activate"
        }
    }
}

struct StoredLicenseState: Codable {
    var firstLaunchDate: Date
    var licenseKey: String?
    var provider: LicenseProvider?
    var instanceID: String?
    var planName: String?
    var customerEmail: String?
    var activatedAt: Date?
    var lastValidatedAt: Date?
}

struct LicenseStorefrontConfig {
    /// Polar.sh is the default Merchant of Record & automated license key provider.
    /// Paste your Polar Organization UUID and Checkout Link URLs below once created at https://polar.sh.
    static let defaultProvider: LicenseProvider = .polar
    static let polarOrganizationID: String = "c37c6887-262a-4e57-9610-9107b15d7554"
    static let gumroadProductID: String = ""
    static let pricingPageURL = URL(string: "https://prismdock-yf.netlify.app/#pricing")!
    static let soloCheckoutURL = URL(string: "https://buy.polar.sh/polar_cl_5ryDiyyIMJvCtjELaA1JHfo4NzHo6zv3gQ72B4btwbd")!
    static let proCheckoutURL = URL(string: "https://buy.polar.sh/polar_cl_fbB6j2mCCKUvUujMolU4FjRQOPcWSAstcLLKA0Q7FwJ")!
    static let trialDurationDays: Int = 7
}

@MainActor
@Observable
final class LicenseManager {
    static let shared = LicenseManager()

    var status: LicenseStatus = .trial(daysRemaining: LicenseStorefrontConfig.trialDurationDays)
    var isProcessing: Bool = false
    var statusMessage: String?
    var lastError: String?
    var customerEmail: String?
    var activeKeyMasked: String?
    var activeProvider: LicenseProvider?

    private var stored: StoredLicenseState
    private let stateURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("PrismDock", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("license.json")
    }()

    private init() {
        if let data = try? Data(contentsOf: stateURL),
           let decoded = try? JSONDecoder().decode(StoredLicenseState.self, from: data) {
            self.stored = decoded
        } else {
            self.stored = StoredLicenseState(firstLaunchDate: Date())
            persist()
        }
        recomputeStatus()

        // Silently re-validate active Polar licenses in the background once per day (offline-tolerant)
        Task {
            await revalidateIfNeeded()
        }
    }

    var machineDisplayName: String {
        Host.current().localizedName ?? "My Mac"
    }

    var hardwareUUID: String {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        defer { if service != 0 { IOObjectRelease(service) } }
        guard service != 0,
              let prop = IORegistryEntryCreateCFProperty(service, kIOPlatformUUIDKey as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String else {
            return "mac-unknown-\(machineDisplayName)"
        }
        return prop
    }

    private func persist() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(stored) {
            try? data.write(to: stateURL, options: [.atomic])
        }
    }

    func recomputeStatus() {
        if let key = stored.licenseKey, !key.isEmpty {
            let masked = Self.maskKey(key)
            let provider = stored.provider ?? .yfAppsDirect
            let plan = stored.planName ?? "PrismDock Pro"
            self.activeKeyMasked = masked
            self.activeProvider = provider
            self.customerEmail = stored.customerEmail
            self.status = .licensed(planName: plan, maskedKey: masked, provider: provider)
            return
        }

        self.activeKeyMasked = nil
        self.activeProvider = nil
        self.customerEmail = nil

        let elapsed = Date().timeIntervalSince(stored.firstLaunchDate)
        let daysElapsed = Int(elapsed / 86400)
        let remaining = max(0, LicenseStorefrontConfig.trialDurationDays - daysElapsed)
        if remaining > 0 {
            self.status = .trial(daysRemaining: remaining)
        } else {
            self.status = .trialExpired
        }
    }

    func activate(rawKey: String, preferredProvider: LicenseProvider? = nil) async {
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            lastError = "Enter a license key to activate."
            return
        }

        isProcessing = true
        lastError = nil
        statusMessage = nil
        defer { isProcessing = false }

        // 1. Offline YF Apps signed key check (PRISM-SOLO/PRO/TEAM-PAYLOAD-CHECK4)
        if Self.verifyOfflineYFAppsKey(key) {
            let upper = key.uppercased()
            let plan = upper.hasPrefix("PRISM-PRO-") ? "Pro Multi-Mac"
                : (upper.hasPrefix("PRISM-TEAM-") ? "Team" : "Solo Mac")
            saveActivatedLicense(
                key: upper,
                provider: .yfAppsDirect,
                instanceID: hardwareUUID,
                planName: plan,
                email: nil
            )
            statusMessage = "Activated on \(machineDisplayName)."
            return
        }

        // 2. Online provider verification (Polar.sh default, or Gumroad)
        let provider = preferredProvider ?? inferProvider(for: key)
        do {
            switch provider {
            case .polar:
                let result = try await activateWithPolar(key: key)
                saveActivatedLicense(
                    key: key,
                    provider: .polar,
                    instanceID: result.instanceID,
                    planName: result.planName,
                    email: result.email
                )
                statusMessage = "Activated via Polar.sh on \(machineDisplayName)."

            case .gumroad:
                let result = try await activateWithGumroad(key: key)
                saveActivatedLicense(
                    key: key,
                    provider: .gumroad,
                    instanceID: hardwareUUID,
                    planName: result.planName,
                    email: result.email
                )
                statusMessage = "Activated via Gumroad on \(machineDisplayName)."

            case .yfAppsDirect:
                lastError = "Invalid YF Apps key format. Expected PRISM-SOLO-XXXX-XXXX or PRISM-PRO-XXXX-XXXX."
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func deactivateCurrentMac() async {
        guard let key = stored.licenseKey, !key.isEmpty else { return }
        isProcessing = true
        lastError = nil
        statusMessage = nil
        defer { isProcessing = false }

        let provider = stored.provider ?? .yfAppsDirect
        let instanceID = stored.instanceID

        do {
            if provider == .polar, let instanceID {
                try await deactivatePolar(key: key, instanceID: instanceID)
            }
        } catch {
            statusMessage = "Removed license locally (remote slot sync: \(error.localizedDescription))."
        }

        stored.licenseKey = nil
        stored.provider = nil
        stored.instanceID = nil
        stored.planName = nil
        stored.customerEmail = nil
        stored.activatedAt = nil
        persist()
        recomputeStatus()
        if statusMessage == nil {
            statusMessage = "License deactivated on \(machineDisplayName). You can now activate it on another Mac."
        }
    }

    func openCheckout(url: URL = LicenseStorefrontConfig.pricingPageURL) {
        NSWorkspace.shared.open(url)
    }

    // MARK: - Background Revalidation (Offline-Tolerant)

    private func revalidateIfNeeded() async {
        guard stored.provider == .polar,
              let key = stored.licenseKey,
              !LicenseStorefrontConfig.polarOrganizationID.isEmpty else {
            return
        }
        if let last = stored.lastValidatedAt, Date().timeIntervalSince(last) < 86400 {
            return
        }
        do {
            let isStillValid = try await validatePolar(key: key, activationID: stored.instanceID)
            if isStillValid {
                stored.lastValidatedAt = Date()
                persist()
            } else {
                // Revoked or refunded on Polar
                stored.licenseKey = nil
                stored.provider = nil
                stored.instanceID = nil
                persist()
                recomputeStatus()
            }
        } catch {
            // Network offline or transient error: keep local activation intact
        }
    }

    // MARK: - Provider Integrations

    private struct ActivationResult {
        let instanceID: String?
        let planName: String
        let email: String?
    }

    private func inferProvider(for key: String) -> LicenseProvider {
        if !LicenseStorefrontConfig.polarOrganizationID.isEmpty {
            return .polar
        }
        if !LicenseStorefrontConfig.gumroadProductID.isEmpty {
            return .gumroad
        }
        return LicenseStorefrontConfig.defaultProvider
    }

    /// Polar.sh Public Customer Portal Activation API (no secret token shipped in app).
    private func activateWithPolar(key: String) async throws -> ActivationResult {
        guard !LicenseStorefrontConfig.polarOrganizationID.isEmpty else {
            throw NSError(domain: "PrismDockLicense", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "Set your Polar Organization ID in LicenseStorefrontConfig to enable live Polar.sh verification."
            ])
        }
        var req = URLRequest(url: URL(string: "https://api.polar.sh/v1/customer-portal/license-keys/activate")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "key": key,
            "organization_id": LicenseStorefrontConfig.polarOrganizationID,
            "label": "\(machineDisplayName) (\(hardwareUUID.prefix(8)))",
            "meta": [
                "platform": "macOS",
                "hardware_uuid_prefix": String(hardwareUUID.prefix(12))
            ]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: req)
        let httpStatus = (response as? HTTPURLResponse)?.statusCode ?? 500
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        if (200..<300).contains(httpStatus), let activationID = json["id"] as? String {
            let licenseObj = json["license_key"] as? [String: Any]
            let limitActivations = (licenseObj?["limit_activations"] as? Int) ?? 1
            let plan = limitActivations > 1 ? "Pro Multi-Mac" : "Solo Mac"
            return ActivationResult(instanceID: activationID, planName: plan, email: nil)
        }
        let detail = (json["detail"] as? String) ?? "Polar license activation failed. Check your key or activation limit."
        throw NSError(domain: "PrismDockLicense", code: httpStatus, userInfo: [NSLocalizedDescriptionKey: detail])
    }

    private func validatePolar(key: String, activationID: String?) async throws -> Bool {
        var req = URLRequest(url: URL(string: "https://api.polar.sh/v1/customer-portal/license-keys/validate")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = [
            "key": key,
            "organization_id": LicenseStorefrontConfig.polarOrganizationID
        ]
        if let activationID {
            body["activation_id"] = activationID
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: req)
        let httpStatus = (response as? HTTPURLResponse)?.statusCode ?? 500
        if httpStatus == 404 || httpStatus == 403 {
            return false
        }
        guard (200..<300).contains(httpStatus) else {
            throw NSError(domain: "PrismDockLicense", code: httpStatus, userInfo: nil)
        }
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let status = (json["status"] as? String)?.lowercased() ?? "granted"
        return status == "granted"
    }

    private func deactivatePolar(key: String, instanceID: String) async throws {
        guard !LicenseStorefrontConfig.polarOrganizationID.isEmpty else { return }
        var req = URLRequest(url: URL(string: "https://api.polar.sh/v1/customer-portal/license-keys/deactivate")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "key": key,
            "organization_id": LicenseStorefrontConfig.polarOrganizationID,
            "activation_id": instanceID
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        _ = try await URLSession.shared.data(for: req)
    }

    /// Gumroad Automatic License Verification API (auto-generates & auto-emails keys per order).
    private func activateWithGumroad(key: String) async throws -> ActivationResult {
        guard !LicenseStorefrontConfig.gumroadProductID.isEmpty else {
            throw NSError(domain: "PrismDockLicense", code: 3, userInfo: [
                NSLocalizedDescriptionKey: "Set your Gumroad Product ID in LicenseStorefrontConfig to enable Gumroad verification."
            ])
        }
        var req = URLRequest(url: URL(string: "https://api.gumroad.com/v2/licenses/verify")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let encodedProd = LicenseStorefrontConfig.gumroadProductID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let encodedKey = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? key
        req.httpBody = "product_id=\(encodedProd)&license_key=\(encodedKey)&increment_uses_count=true".data(using: .utf8)

        let (data, _) = try await URLSession.shared.data(for: req)
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        if (json["success"] as? Bool) == true {
            let purchase = json["purchase"] as? [String: Any]
            let refunded = (purchase?["refunded"] as? Bool) ?? false
            let chargebacked = (purchase?["chargebacked"] as? Bool) ?? false
            if refunded || chargebacked {
                throw NSError(domain: "PrismDockLicense", code: 4, userInfo: [NSLocalizedDescriptionKey: "This license was refunded."])
            }
            let variant = (purchase?["variants"] as? String) ?? "PrismDock Pro"
            let email = purchase?["email"] as? String
            return ActivationResult(instanceID: hardwareUUID, planName: variant, email: email)
        }
        let message = (json["message"] as? String) ?? "Gumroad could not verify this license key."
        throw NSError(domain: "PrismDockLicense", code: 5, userInfo: [NSLocalizedDescriptionKey: message])
    }

    private func saveActivatedLicense(
        key: String,
        provider: LicenseProvider,
        instanceID: String?,
        planName: String,
        email: String?
    ) {
        stored.licenseKey = key
        stored.provider = provider
        stored.instanceID = instanceID
        stored.planName = planName
        stored.customerEmail = email
        stored.activatedAt = Date()
        stored.lastValidatedAt = Date()
        persist()
        recomputeStatus()
    }

    /// Deterministic offline key verifier for YF Apps direct / founder / reviewer keys.
    /// Format: PRISM-<TIER>-<PAYLOAD>-<CHECK4> where CHECK4 = first 4 uppercase hex chars of SHA256("YFAPPS-PRISMDOCK-V1:" + tier + ":" + payload).
    static func verifyOfflineYFAppsKey(_ raw: String) -> Bool {
        let parts = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().split(separator: "-")
        guard parts.count == 4, parts[0] == "PRISM" else { return false }
        let tier = String(parts[1])
        guard tier == "SOLO" || tier == "PRO" || tier == "TEAM" else { return false }
        let payload = String(parts[2])
        let providedCheck = String(parts[3])
        guard payload.count >= 4, providedCheck.count == 4 else { return false }

        let digest = SHA256.hash(data: Data("YFAPPS-PRISMDOCK-V1:\(tier):\(payload)".utf8))
        let expected = digest.compactMap { String(format: "%02X", $0) }.joined().prefix(4)
        return providedCheck == expected
    }

    static func maskKey(_ key: String) -> String {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 8 else { return trimmed }
        let prefix = trimmed.prefix(6)
        let suffix = trimmed.suffix(4)
        return "\(prefix)••••\(suffix)"
    }
}
