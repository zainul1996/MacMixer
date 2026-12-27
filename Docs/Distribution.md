# Distribution

Local builds use ad-hoc signing and hardened runtime. There is no published Homebrew cask or binary release yet. Use `Scripts/install` for a build from a trusted checkout.

## Preparing a release

1. Test the release commit with `Scripts/test --browser` and [the listening checklist](Listening.md). Confirm the bundle IDs, Chrome extension identity, both architectures and minimum OS.
2. Build with `Scripts/package`. This creates a local development ZIP. Copy the Release app into a private staging directory. Sign the embedded MacMixerHost first and MacMixer.app second using Developer ID Application, hardened runtime and secure timestamps. Keep signing credentials out of git.
3. Verify the nested signatures with `codesign --verify --deep --strict`. Zip with `ditto -c -k --keepParent`, submit with `xcrun notarytool submit` using a Keychain profile and wait for acceptance. Staple the ticket to the app and recreate the final, versioned ZIP. Test a quarantined download on a clean Mac.
4. Run `Scripts/cask path/to/MacMixer-0.2.0.zip > build/macmixer.rb` with the actual final filename. The script checks identity, version, Developer ID signatures, stapling and Gatekeeper before printing a cask. Verify the checksum against the uploaded artifact. Never replace a released archive in place.
5. Publish the verified archive under the corresponding GitHub release tag, for example `v0.2.0`. Review the generated cask in `Casks/macmixer.rb` of the separate `homebrew-tap` repository. Run Homebrew style and audit checks. Verify installation, upgrade, helper registration, Chrome reload, quit on uninstall and optional cleanup from a disposable account before announcing availability.

Chrome installation and permission decisions stay with the user. Remove the extension through Chrome before deleting its unpacked folder. Preferences and helper data are only included in the optional zap step.

[Apple notarization](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) · [Homebrew taps](https://docs.brew.sh/How-to-Create-and-Maintain-a-Tap) · [Cask cookbook](https://docs.brew.sh/Cask-Cookbook)
