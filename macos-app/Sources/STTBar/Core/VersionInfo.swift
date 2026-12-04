import Foundation

struct VersionInfo {
    let appVersion: String
    let appBuild: String
    let appCommit: String

    static func load() -> VersionInfo {
        let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? "unknown"
        let appBuild = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
            ?? "unknown"
        let appCommit = Bundle.main.object(forInfoDictionaryKey: "STTGitCommit") as? String
            ?? readBundleResource("version.txt")["commit"]
            ?? "unknown"
        return VersionInfo(appVersion: appVersion, appBuild: appBuild, appCommit: appCommit)
    }

    private static func readBundleResource(_ name: String) -> [String: String] {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent(name) else { return [:] }
        return readKeyValueFile(url)
    }

    private static func readKeyValueFile(_ url: URL) -> [String: String] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        var result: [String: String] = [:]
        for line in text.split(separator: "\n") {
            guard let eq = line.firstIndex(of: "=") else { continue }
            result[String(line[..<eq])] = String(line[line.index(after: eq)...])
        }
        return result
    }
}
