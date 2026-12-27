import Foundation
import MixerKit

let executable = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
switch CommandLine.arguments.dropFirst().first {
case "--install":
    try ChromeHost.install(executable: executable.path)
case "--uninstall":
    try ChromeHost.uninstall()
case ChromeHost.origin:
    ChromeHost.relay(appPath: executable.deletingLastPathComponent().appendingPathComponent("MacMixer").path)
default:
    exit(64)
}
