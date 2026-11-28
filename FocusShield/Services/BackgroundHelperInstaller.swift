import Combine
import Darwin
import Foundation

@MainActor
final class BackgroundHelperInstaller: ObservableObject {
    private static let launchAgentLabel = "com.example.FocusShield.agent"
    private static let hostsAgentLabel = "com.example.FocusShield.hosts-agent"

    @Published private(set) var isInstalled = false
    @Published var errorMessage: String?

    private var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(Self.launchAgentLabel).plist")
    }

    private var launchAgentExecutableURL: URL {
        FocusStateStore.applicationSupportDirectory
            .appendingPathComponent("Helpers", isDirectory: true)
            .appendingPathComponent("FocusShieldAgent")
    }

    private var hostsAgentExecutableURL: URL {
        URL(fileURLWithPath: "/Library/PrivilegedHelperTools/\(Self.hostsAgentLabel)")
    }

    private var hostsAgentPlistURL: URL {
        URL(fileURLWithPath: "/Library/LaunchDaemons/\(Self.hostsAgentLabel).plist")
    }

    init() {
        refreshStatus()
    }

    func install() {
        do {
            guard let helperURL = Bundle.main.url(forResource: "FocusShieldAgent", withExtension: nil) else {
                throw InstallerError.missingBundledHelper
            }

            try FileManager.default.createDirectory(
                at: FocusStateStore.applicationSupportDirectory,
                withIntermediateDirectories: true
            )

            try installLaunchAgent(helperURL: helperURL)
            try installHostsAgent(helperURL: helperURL)
            refreshStatus()
        } catch {
            errorMessage = error.localizedDescription
            refreshStatus()
        }
    }

    func refreshStatus() {
        isInstalled = FileManager.default.isExecutableFile(atPath: launchAgentExecutableURL.path)
            && FileManager.default.isExecutableFile(atPath: hostsAgentExecutableURL.path)
            && hasConfiguration(
                at: launchAgentURL,
                label: Self.launchAgentLabel,
                arguments: [launchAgentExecutableURL.path, "--agent"]
            )
            && hasConfiguration(
                at: hostsAgentPlistURL,
                label: Self.hostsAgentLabel,
                arguments: [
                    hostsAgentExecutableURL.path,
                    "--hosts-agent",
                    FocusStateStore.applicationSupportDirectory.path
                ]
            )
    }

    private func hasConfiguration(at url: URL, label: String, arguments: [String]) -> Bool {
        guard let data = try? Data(contentsOf: url),
              let propertyList = try? PropertyListSerialization.propertyList(
                from: data,
                options: [],
                format: nil
              ) as? [String: Any] else {
            return false
        }
        return propertyList["Label"] as? String == label
            && propertyList["ProgramArguments"] as? [String] == arguments
    }

    private func installLaunchAgent(helperURL: URL) throws {
        try installUserHelper(from: helperURL)
        try FileManager.default.createDirectory(
            at: launchAgentURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let propertyList: [String: Any] = [
            "Label": Self.launchAgentLabel,
            "ProgramArguments": [launchAgentExecutableURL.path, "--agent"],
            "RunAtLoad": true,
            "KeepAlive": true,
            "ProcessType": "Interactive"
        ]
        let data = try PropertyListSerialization.data(
            fromPropertyList: propertyList,
            format: .xml,
            options: 0
        )
        try data.write(to: launchAgentURL, options: .atomic)

        let domain = "gui/\(getuid())"
        _ = try? runLaunchctl(["bootout", domain, launchAgentURL.path], requireSuccess: false)
        try runLaunchctl(["bootstrap", domain, launchAgentURL.path], requireSuccess: true)
    }

    private func installUserHelper(from sourceURL: URL) throws {
        let fileManager = FileManager.default
        let directory = launchAgentExecutableURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let stagedURL = directory.appendingPathComponent(".FocusShieldAgent-\(UUID().uuidString)")
        defer { try? fileManager.removeItem(at: stagedURL) }

        try fileManager.copyItem(at: sourceURL, to: stagedURL)
        try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stagedURL.path)
        // Replace the executable atomically without depending on the app bundle's location.
        guard rename(stagedURL.path, launchAgentExecutableURL.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private func installHostsAgent(helperURL: URL) throws {
        let stagedPlistURL = FocusStateStore.applicationSupportDirectory
            .appendingPathComponent("\(Self.hostsAgentLabel).plist")
        let propertyList: [String: Any] = [
            "Label": Self.hostsAgentLabel,
            "ProgramArguments": [
                hostsAgentExecutableURL.path,
                "--hosts-agent",
                FocusStateStore.applicationSupportDirectory.path
            ],
            "RunAtLoad": true,
            "KeepAlive": true,
            "ProcessType": "Background"
        ]
        let data = try PropertyListSerialization.data(
            fromPropertyList: propertyList,
            format: .xml,
            options: 0
        )
        try data.write(to: stagedPlistURL, options: .atomic)

        let commands = [
            "/bin/launchctl bootout system/\(Self.hostsAgentLabel) >/dev/null 2>&1 || true",
            "/bin/mkdir -p /Library/PrivilegedHelperTools",
            "/bin/cp \(shellQuote(helperURL.path)) \(shellQuote(hostsAgentExecutableURL.path))",
            "/usr/sbin/chown root:wheel \(shellQuote(hostsAgentExecutableURL.path))",
            "/bin/chmod 755 \(shellQuote(hostsAgentExecutableURL.path))",
            "/bin/cp \(shellQuote(stagedPlistURL.path)) \(shellQuote(hostsAgentPlistURL.path))",
            "/usr/sbin/chown root:wheel \(shellQuote(hostsAgentPlistURL.path))",
            "/bin/chmod 644 \(shellQuote(hostsAgentPlistURL.path))",
            "/bin/launchctl bootstrap system \(shellQuote(hostsAgentPlistURL.path))"
        ].joined(separator: "; ")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = [
            "-e",
            "do shell script \"\(appleScriptString(commands))\" with administrator privileges"
        ]
        let errorPipe = Pipe()
        process.standardError = errorPipe
        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let detail = String(data: data, encoding: .utf8) ?? "Administrator approval was not granted."
            throw InstallerError.hostsAgentFailed(
                detail.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
    }

    private func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func appleScriptString(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    @discardableResult
    private func runLaunchctl(_ arguments: [String], requireSuccess: Bool) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        let errorPipe = Pipe()
        process.standardError = errorPipe
        try process.run()
        process.waitUntilExit()

        if requireSuccess, process.terminationStatus != 0 {
            let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let detail = String(data: data, encoding: .utf8) ?? "Unknown launchctl error"
            throw InstallerError.launchAgentFailed(detail.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return process.terminationStatus
    }

    private enum InstallerError: LocalizedError {
        case missingBundledHelper
        case launchAgentFailed(String)
        case hostsAgentFailed(String)

        var errorDescription: String? {
            switch self {
            case .missingBundledHelper:
                return "The background helper is missing. Build the complete FocusShield scheme and try again."
            case .launchAgentFailed(let detail):
                return "Couldn’t start the background helper. \(detail)"
            case .hostsAgentFailed(let detail):
                return "Couldn’t install system-wide website blocking. \(detail)"
            }
        }
    }
}
