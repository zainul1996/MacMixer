# Listening checklist

Start at a low system level on built-in speakers. Quit other audio mixers for the baseline. Use distinct, non-sensitive sources. Record the OS, hardware class, browser version, output, expected result and actual result in a local test report. Leave tab titles and URLs out of reports.

1. **Native playback.** Start a browser and a second audio app. Lower each in turn to 50%, 10% and zero. Mute and restore repeatedly. Reset to 100%. Listen for leakage, duplicate playback, clicks or changes to the other source.
2. **Tabs.** Play two pages on the same site and a separate Mac app. Bring a fourth app forward. Lower one background tab, mute and restore the other, then focus the first. Repeat with two YouTube videos, a normal media page and a live call. Verify the other player’s level by ear as well as in its own controls.
3. **Lifecycle.** Change volume on the page, replace the player, navigate, close the tab, restart Chrome and quit the mixer. Check that only owned changes are restored. Revoke site access, restart the worker and verify that a stale command cannot affect another page.
4. **Failures.** Deny or revoke system audio access. Confirm a failed channel shows its actual status. While playing at a safe level, relaunch the source, force-quit the mixer and check that normal playback returns. Watch for brief full-volume starts.
5. **Devices.** Use the output picker to switch between the built-in speakers, AirPods and a Bluetooth speaker. Check selection, icons and separate hardware levels. Disconnect the target mid-switch, change the default externally, change sample rate, sleep and wake, then disconnect headphones during a call. Confirm the actual destination after each step. Check fixed-volume HDMI output separately.
6. **Priority.** Give two apps priority. Start a new source during overlap, override its level, use Undo and end both sessions. Verify the two-second delay, five-second release, saved levels and absence of compounded attenuation.
7. **Usability.** Test keyboard-only use, VoiceOver, Reduce Motion, larger text, a long list, multiple displays, the optional shortcut and login. Check device changes during a drag.
8. **Performance.** Compare CPU, resident memory, thermal impact and audio underruns while idle, with one adjusted app and with several. Repeat after repeated device and process changes.
