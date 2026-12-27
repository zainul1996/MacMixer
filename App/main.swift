import AppKit
import ServiceManagement

// Removal must work even when the menu bar item is hidden or audio setup failed.
if CommandLine.arguments.dropFirst().first == "--disable-login" {
    let service = SMAppService.mainApp
    if service.status == .enabled || service.status == .requiresApproval {
        do {
            try service.unregister()
        } catch {
            fputs("Could not disable launch at login. Check Login Items in System Settings.\n", stderr)
            exit(EXIT_FAILURE)
        }
    }
    exit(EXIT_SUCCESS)
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.run()
