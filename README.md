# MacMixer

Adjust individual apps and Chrome tabs from the macOS menu bar. Switch between connected speakers, headphones and displays, or give a call priority while music plays. Your preferences live on your Mac. There are no accounts, analytics, ads, subscriptions or backend services.

**Development preview** · macOS 14.2 or later · Optional Chrome 120+ extension

This preview is ready for listening tests. Start at a low system volume. When the mixer quits, loses a device or loses access, normal playback can resume at the app’s original level. See [test results and limitations](STATUS.md).

## Install from source

Use Xcode 15.3 or newer with the macOS SDK. The checked-in project includes a shared MacMixer scheme. There are no external runtime packages.

```sh
git clone https://github.com/zainul1996/MacMixer.git
cd MacMixer
Scripts/install
```

The script builds a locally signed Release app, installs it under `~/Applications` and opens it. If a copy already exists there, quit it and move it to Trash first. For development, `Scripts/run` launches a Debug build in the checkout. Set `DEVELOPER_DIR` to use a different Xcode installation. Building does not change the system toolchain or grant permissions.

Click the sliders in the menu bar. Choose **Enable app volume**, start playback, then lower an app. macOS may request system audio recording access because MacMixer processes that app’s output in memory. It never saves audio or requests microphone access. If access is denied, use **Settings → Audio privacy settings**, reopen the app if prompted, and retry.

- Click a speaker to mute or restore a level. Drag the slider, scroll with a mouse wheel or use the arrow keys when focused.
- Click a percentage to enter an exact level. Double-click an app or tab slider to reset to 100%.
- Click the output name to choose a connected device. The checkmark follows the macOS default. Devices retain their own levels. Use Bluetooth Settings to connect a missing device.
- Click a name to bring an app or tab forward. Option-click an app’s speaker or right-click the app and choose **Solo** to quiet other controllable apps temporarily. End solo to return to the mix. The small meter shows the signal before gain on adjusted streams.
- Choose **Give priority** from an app’s menu to lower other apps to one fifth of their existing levels. Choose **Silence** in Settings to reduce them to zero. Playback continues. Undo suppresses the current triggers.
- In Settings, enable launch at login or the optional Control–Option–Command–M shortcut.

## Chrome

1. Choose **Set up Chrome** in the menu bar. If prompted, click **Prepare extension**. MacMixer registers its helper and prepares a folder outside the app bundle. The setup window stays visible while you use Chrome.
2. In Chrome, open **Extensions → Manage Extensions** and turn on **Developer mode**. Drag **MacMixer for Chrome** from the setup window onto that page. Wait for **Chrome is connected**.
3. Start playback. Expand Chrome in the mixer. Select **Enable volume** under a tab, then **Allow on this site** in Chrome. Mute and focus work on normal HTTP(S) tabs without that extra permission.
4. For one document, open MacMixer from Chrome’s toolbar and choose **Just this tab**. For automatic access, choose **Manage access → Allow all sites**. Chrome will ask for broad read and change permission across HTTP and HTTPS websites. You can remove access in the same menu.
5. If a page has no compatible playing media, the player overrides changes or access is restricted, the slider is unavailable. A tab setting belongs to the current page. Site access persists until revoked.

If dragging is unavailable, click **Copy folder path**, choose **Load unpacked** on Chrome’s Extensions page, press Shift–Command–G, paste and press Return. Choose Select. The folder is `~/Library/Application Support/MacMixer/MacMixer for Chrome`. Keep that folder in place. After an update, click the reload arrow for MacMixer on Chrome’s Extensions page. If you move the app, reopen setup to update the helper. Developers may load `Extensions/Chrome` from their checkout instead.

The extension uses its public manifest key to keep the unpacked ID stable, `cabgahpdldodelonopbfkmjdnmijjecg`. Chrome launches a separate native host. The local socket carries tab status, temporary identifiers, titles, capabilities and small icons from Chrome’s favicon cache. No external icon service is used. No URLs or titles are logged. Incognito tabs are excluded. Chrome master volume uses the native engine even when the extension is absent.

To remove integration, remove the extension in Chrome and choose **Settings → Remove Chrome helper** in MacMixer. Removing registration prevents new connections. Close an existing connection by quitting MacMixer. Terminal equivalents are `Scripts/install-host` and `Scripts/uninstall-host`, each optionally accepting an absolute app bundle path.

To uninstall, disable launch at login if enabled, remove the Chrome integration, quit MacMixer and move the app to Trash. The unpacked folder can then be removed. macOS manages system audio permissions separately. If the menu bar item is inaccessible, run `~/Applications/MacMixer.app/Contents/MacOS/MacMixer --disable-login` before removing the app.

## Development

```sh
Scripts/build
Scripts/test
npm ci --ignore-scripts
npx playwright-core install chromium
Scripts/test --browser
Scripts/package
```

Use Node 22 or newer for tests. Quit any running copy of MacMixer before the integration suite. The browser tests use an isolated Chrome for Testing profile. Set `CHROME_BIN` to reuse an installed Chrome for Testing executable. To exercise a public HTML video instead of the local fixture, run `MACMIXER_MDN=1 node Tests/integration.mjs` after a debug build. This last check requires network access.

The project is generated from `project.yml`. After changing targets or adding files to the app or host, run `xcodegen generate` and include the updated project. Swift packages discover their sources directly.

See [architecture and contributions](CONTRIBUTING.md), [hardware verification](Docs/Listening.md) and [release preparation](Docs/Distribution.md).

## License

MIT. See [LICENSE](LICENSE).
