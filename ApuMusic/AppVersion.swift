import Foundation

enum AppVersion {
    static var displayString: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return displayString(shortVersion: short, build: build)
    }

    static func displayString(shortVersion: String, build: String) -> String {
        let trimmedShort = shortVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBuild = build.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedBuild.isEmpty { return "版本 \(trimmedShort)" }
        return "版本 \(trimmedShort) (build \(trimmedBuild))"
    }
}
