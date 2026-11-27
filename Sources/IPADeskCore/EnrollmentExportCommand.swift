import Foundation

public enum EnrollmentExportCommand {
    public static func make(tool: URL) -> String {
        let toolPath = shellQuoted(tool.path)
        let snapshot = "\"$HOME/Library/Application Support/IPA Desk/enrollment.snapshot\""
        return "sudo \(toolPath) export-enrollment --output \(snapshot) && sudo chown \"$(id -u):$(id -g)\" \(snapshot) && chmod 600 \(snapshot)"
    }

    private static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
