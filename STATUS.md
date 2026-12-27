# MacMixer 0.2.0 development preview

The playback-only build is ready for a supervised listening test. **Audible playback independence has not yet been verified.** Start with low device volume. Run one mixer at a time.

## Changes in 0.2.0

- A shared fader icon identifies the app and Chrome extension. The menu bar uses a monochrome template.
- The output picker lists connected, visible, default-capable devices with transport labels and product icons. Selection is confirmed by reading back the macOS default UID. The picker offers Bluetooth Settings for pairing.
- Transient process and device read failures trigger a retry. Stale controls are disabled while the route is uncertain. The mixer rechecks device identity before creating taps and writing hardware levels.
- Exact percentage editing, double-click app and tab reset, solo, context menus and input peak indicators on controlled channels.
- Chrome’s popup supports tab mute, compatible player volume, reset, temporary access from the toolbar, per-site grants and opt-in all-sites access. Enable volume opens Chrome at the selected tab. Older versions can use a separate extension window.
- Local Release installer, cask generation checks, contribution guidance and automated macOS checks.

## Changes in 0.1.1

- A persistent setup window checks for the helper, stages the extension outside the app bundle, and shows a draggable folder, Finder and copy-path options. Connection status comes from the running extension.
- Removed apps are pruned from recent and pinned activity. Saved preferences remain separate.
- Tab rows display local 32-pixel icons with a globe fallback. Revoking one site's access preserves gains on other sites. A paused tab can reset its level, including when a page edit is pending.
- Priority labels wait for a running channel. A running callback alone cannot prove audible silence.

## Implemented

- Native menu bar panel, device volume and mute with capability checks, app rows, recent sources, saved levels, optional shortcut and login setting.
- Per-app Core Audio taps with private aggregates, smoothed gain, direct playback at full volume, process and device listeners, callback monitoring, error states and cleanup.
- Optional Chrome MV3 extension and native host. Per-document volume on compatible playing elements, mute, focus, site access, disconnect restoration and stale-command checks.
- Priority rules with a two-second activation delay, five-second release, 20% attenuation or silence, overlap handling, manual override and Undo.
- Xcode project, Swift package, local build, helper registration and removal, automated tests and release ZIP generation.

## Evidence

Local test environment included an Apple Silicon MacBook Pro, macOS 27.0.1, built-in output at 48 kHz, Xcode 27.2. Browser integration used a disposable Chrome for Testing profile. No permissions were granted in the installed Chrome 159 profile by the test suite.

| Check | Result |
| --- | --- |
| Debug and Release builds | Passed. Local signature, usage description, bundled host and extension checked. Release app and helper contain arm64 and x86_64. |
| Swift tests | 18 passed. Output discovery, transition timeout, transport icons, failed reads, independent render states and mono downmix. Extension staging, removed apps, icon bounds, gain ramp, mute, priority, expiry, helper association, missing output, message validation, rejected peer, authenticated socket round trip, isolated install and removal. |
| Node tests | 4 passed. Popup targeting and temporary access using stubbed browser APIs. Site-specific revocation, extension identity, permissions, private and restricted tabs, stale document and session checks. |
| Browser startup | One early CI run timed out opening the popup. Subsequent runs passed. The test now waits for the native socket and reports unexpected popup states. |
| Chrome media tests | Passed for two same-origin documents, multiple elements, replacement, external volume edits and disconnect restoration. |
| Isolated browser integration | Passed on two local video pages, including popup slider, reset, mute without permission and closed-tab recovery. Earlier 0.1.1 checks also covered public MDN video pages. The local fixture also passed favicon retrieval and conversion. Tested connection, paused-player fallback, volume properties, second-tab isolation, stale command, unmute, focus and app termination. The harness grants the test origin in a disposable copy and invokes the worker command handler. |
| Native panel | Opened on the test Mac. Rendered both appearances against real system state. The README includes light and dark captures without tab titles. |
| Local installation | Passed in a temporary directory. Duplicate install refused. Login item removal verified with the app’s --disable-login option. The cask generator rejected the ad-hoc archive without producing a cask. |
| Output picker | Built-in and HDMI devices discovered. Default matched the selection in both appearances. Read-only test. |
| 0.1.1 idle Release sample | Four process samples over 12 seconds showed 0.1–0.3% CPU and about 55 MiB resident memory with mixing disabled. This is a short baseline. |

## Known limits

- App gain requires macOS system audio access. A failed or stopped mixer can let original audio resume immediately. Do not depend on software mute for privacy or safe listening levels.
- The initial renderer accepts a single interleaved Float32 stereo input and one mono or stereo output at the device rate. Additional streams, unusual layouts, ambiguous app ownership and non-default routes may be unavailable.
- An open stream can be silent. Priority uses stream activity. It cannot detect meetings. A low signal or a failed tap cannot always be distinguished from silence.
- Tab volume depends on the player. Web Audio, protected players, inaccessible frames, shared site preferences and live calls can limit control. Chrome’s native tab mute is independent of page volume. Advanced tab capture is outside this preview.
- Site grants cover the scheme and hostname across ports. Temporary access ends when the document or connection ends. Player changes are per page. Browser restarts may need a reconnect interval or a click on the extension. Another mixer can interfere with Core Audio taps.
- Microphone controls, app-specific routing and other browser integrations are deferred.
- The picker controls the default output only. It cannot pair disconnected hardware. Renamed Bluetooth devices may get generic icons.

## Outstanding verification

- [ ] Fresh Chrome onboarding, toolbar gesture, permission dialogs, revocation and display of real tab icons. Previous build had user-confirmed tab volume and mute.
- [ ] Stress-test transient process and device discovery failures with live audio. Check for premature release and recovery of active taps.
- [ ] System permission prompt, denial, revocation, master volume and real output control on the target Mac.
- [ ] Independent native apps, two background YouTube tabs, a live call and a fourth foreground app. Listen for artifacts and full-volume starts.
- [ ] Sleep, wake, force-quit, app and browser restarts, multiple windows, helper reconnection and real site permission changes.
- [ ] AirPods, Bluetooth call transitions, HDMI, sample-rate changes, active CPU, latency and long-run memory.
- [ ] VoiceOver, keyboard and shortcut interactions, login, long lists, larger text and Reduce Motion.
- [ ] Intel hardware and deployment floor. Developer ID signing, notarization, clean-machine install and Homebrew cask.

See [Listening checklist](Docs/Listening.md) for procedures. No binary distribution has been published.
