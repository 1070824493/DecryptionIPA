import Foundation

public enum OutputName {
    public static func availableName(appName: String, version: String, existingNames: Set<String>) -> String {
        let app = sanitize(appName)
        let versionPart = sanitize(version)
        let stem = [app, versionPart, "Decrypted"].filter { !$0.isEmpty }.joined(separator: " ")

        var candidate = "\(stem).ipa"
        var suffix = 2
        while existingNames.contains(candidate) {
            candidate = "\(stem) (\(suffix)).ipa"
            suffix += 1
        }
        return candidate
    }

    public static func publish(
        stagedIPA: URL,
        to directory: URL,
        appName: String,
        version: String,
        fileManager: FileManager = .default
    ) throws -> URL {
        var existingNames = Set(try fileManager.contentsOfDirectory(atPath: directory.path))

        while true {
            let name = availableName(appName: appName, version: version, existingNames: existingNames)
            let destination = directory.appendingPathComponent(name)
            do {
                try fileManager.moveItem(at: stagedIPA, to: destination)
                return destination
            } catch {
                guard fileManager.fileExists(atPath: destination.path) else { throw error }
                existingNames.insert(name)
            }
        }
    }

    private static func sanitize(_ value: String) -> String {
        let normalized = value.precomposedStringWithCanonicalMapping
            .replacingOccurrences(of: "+", with: " ")
            .replacingOccurrences(of: "&", with: " ")
        let allowed = normalized.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0) || $0 == " " || $0 == "-" || $0 == "_" || $0 == "."
        }
        return String(String.UnicodeScalarView(allowed))
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}
