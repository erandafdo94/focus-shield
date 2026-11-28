import AppKit
import SwiftUI

@main
struct FocusShieldApp: App {
    @NSApplicationDelegateAdaptor(InstallationLocationDelegate.self) private var installationDelegate
    @StateObject private var focusManager = FocusBlockManager()
    @StateObject private var helperInstaller = BackgroundHelperInstaller()

    var body: some Scene {
        WindowGroup {
            ContentView(
                focusManager: focusManager,
                helperInstaller: helperInstaller
            )
            .frame(minWidth: 640, minHeight: 680)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 720, height: 800)
    }
}

@MainActor
final class InstallationLocationDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        let bundleURL = Bundle.main.bundleURL.resolvingSymlinksInPath()
        let volume = try? bundleURL.resourceValues(forKeys: [
            .volumeIsReadOnlyKey,
            .volumeIsRemovableKey,
            .volumeIsEjectableKey
        ])
        let needsInstallation = bundleURL.path.hasPrefix("/Volumes/")
            || bundleURL.path.contains("/AppTranslocation/")
            || volume?.volumeIsReadOnly == true
            || volume?.volumeIsRemovable == true
            || volume?.volumeIsEjectable == true
        guard needsInstallation else { return }

        let alert = NSAlert()
        alert.messageText = "Install Focus Shield first"
        alert.informativeText = "Focus Shield is opening from a temporary or removable disk. "
            + "Copy FocusShield.app into Applications, eject the installer disk, "
            + "then open Focus Shield from Applications. "
            + "The Install Helper button only sets up background blocking; it does not install the app."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Open Applications")
        alert.addButton(withTitle: "Quit")
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications", isDirectory: true))
        }
        NSApplication.shared.terminate(nil)
    }
}
