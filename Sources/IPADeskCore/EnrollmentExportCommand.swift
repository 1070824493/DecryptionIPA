import Foundation

public enum EnrollmentExportCommand {
    public static func make(tool: URL, profile: AccountProfilePaths? = nil) -> String {
        let toolPath = shellQuoted(tool.path)
        if let profile {
            let profileDirectory = shellQuoted(profile.root.path)
            let snapshot = shellQuoted(profile.enrollmentSnapshot.path)
            return "mkdir -p \(profileDirectory) && chmod 700 \(profileDirectory) && sudo \(toolPath) export-enrollment --output \(snapshot) && sudo chown \"$(id -u):$(id -g)\" \(snapshot) && chmod 600 \(snapshot)"
        }

        let snapshot = "\"$HOME/Library/Application Support/IPA Desk/enrollment.snapshot\""
        return "sudo \(toolPath) export-enrollment --output \(snapshot) && sudo chown \"$(id -u):$(id -g)\" \(snapshot) && chmod 600 \(snapshot)"
    }

    private static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
