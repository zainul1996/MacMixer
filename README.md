<p align="center">
  <img src="Extensions/Chrome/icon128.png" alt="MacMixer" width="100">
</p>

# MacMixer · Mac volume control for individual apps and Chrome tabs

MacMixer is a free, open-source **volume mixer for macOS**. Turn down a video while keeping a call clear, mute one app, or switch from AirPods to your MacBook speakers from the menu bar. Everything runs locally. No accounts, analytics, ads or subscriptions.

[Install from source](#install-from-source) · [Chrome tab volume](#chrome-tab-volume) · [Test results](STATUS.md) · [Contribute](CONTRIBUTING.md)

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/Output-Dark.png">
    <img src="Docs/Images/Output-Light.png" width="348" alt="MacMixer showing per-app volume for Google Chrome and the Mac sound output picker with built-in speakers and an HDMI display">
  </picture>
</p>

**Development preview** · macOS 14.2 or later · Optional Chrome 120+ extension

| What you want to do | How it works |
| --- | --- |
| Change one app’s volume | Drag its slider, type a percentage or click its speaker to mute. |
| Adjust two tabs separately | Expand Chrome and set a level for each compatible player. |
| Switch audio output | Click the device name and choose a connected speaker, headset or display. |
| Hear a call over music | Give the call app priority to lower other apps while it has an active output stream. |

Start at a low system volume. Quitting MacMixer, disconnecting a device or losing access can restore an app’s original volume. [Review the listening checklist](Docs/Listening.md).

## Install from source

Use Xcode 15.3 or newer with the macOS SDK. The checked-in project includes a shared MacMixer scheme. There are no external runtime packages.

```sh
git clone https://github.com/zainul1996/MacMixer.git
cd MacMixer
Scripts/install
```

The script builds a locally signed Release app, installs it under `~/Applications` and opens it. If a copy already exists there, quit it and move it to Trash first. For development, `Scripts/run` launches a Debug build in the checkout. Set `DEVELOPER_DIR` to use a different Xcode installation. Building does not change the system toolchain or grant permissions.

## Per-app volume control on macOS

Click the sliders in the menu bar. Choose **Enable app volume**, start playback, then lower an app. macOS may request system audio recording access because MacMixer processes that app’s output in memory. It never saves audio or requests microphone access. If access is denied, use **Settings → Audio privacy settings**, reopen the app if prompted, and retry.

- Click a speaker to mute or restore a level. Drag the slider, scroll with a mouse wheel or use the arrow keys when focused.
- Click a percentage to enter an exact level. Double-click an app or tab slider to reset to 100%.
- Click the output name to choose a connected device. The checkmark follows the macOS default. Devices retain their own levels. Use Bluetooth Settings to connect a missing device.
- Click a name to bring an app or tab forward. Option-click an app’s speaker or right-click the app and choose **Solo** to quiet other controllable apps temporarily. End solo to return to the mix. The small meter shows the signal before gain on adjusted streams.
- Choose **Give priority** from an app’s menu to lower other apps to one fifth of their existing levels. Choose **Silence** in Settings to reduce them to zero. Playback continues. Undo suppresses the current triggers.
- In Settings, enable launch at login or the optional Control–Option–Command–M shortcut.

## Chrome tab volume

1. Choose **Set up Chrome** in the menu bar. If prompted, click **Prepare extension**. MacMixer registers its helper and prepares a folder outside the app bundle. The setup window stays visible while you use Chrome.
2. In Chrome, open **Extensions → Manage Extensions** and turn on **Developer mode**. Drag **MacMixer for Chrome** from the setup window onto that page. Wait for **Chrome is connected**.
3. Start playback. Expand Chrome in the mixer. Select **Enable volume** under a tab, then **Allow on this site** in Chrome. Mute and focus work on normal HTTP(S) tabs without that extra permission.
4. For one document, open MacMixer from Chrome’s toolbar and choose **Just this tab**. For automatic access, choose **Manage access → Allow all sites**. Chrome will ask for broad read and change permission across HTTP and HTTPS websites. You can remove access in the same menu.
5. If a page has no compatible playing media, the player overrides changes or access is restricted, the slider is unavailable. A tab setting belongs to the current page. Site access persists until revoked.

If dragging is unavailable, click **Copy folder path**, choose **Load unpacked** on Chrome’s Extensions page, press Shift–Command–G, paste and press Return. Choose Select. The folder is `~/Library/Application Support/MacMixer/MacMixer for Chrome`. Keep that folder in place. After an update, click the reload arrow for MacMixer on Chrome’s Extensions page. If you move the app, reopen setup to update the helper. Developers may load `Extensions/Chrome` from their checkout instead.

## Privacy and permissions

The extension uses its public manifest key to keep the unpacked ID stable, `cabgahpdldodelonopbfkmjdnmijjecg`. Chrome launches a separate native host. The local socket carries tab status, temporary identifiers, titles, capabilities and small icons from Chrome’s favicon cache. No external icon service is used. No URLs or titles are logged. Incognito tabs are excluded. Chrome master volume uses the native engine even when the extension is absent.

## Uninstall

To remove integration, remove the extension in Chrome and choose **Settings → Remove Chrome helper** in MacMixer. Removing registration prevents new connections. Close an existing connection by quitting MacMixer. Terminal equivalents are `Scripts/install-host` and `Scripts/uninstall-host`, each optionally accepting an absolute app bundle path.

To uninstall, disable launch at login if enabled, remove the Chrome integration, quit MacMixer and move the app to Trash. The unpacked folder can then be removed. macOS manages system audio permissions separately. If the menu bar item is inaccessible, run `~/Applications/MacMixer.app/Contents/MacOS/MacMixer --disable-login` before removing the app.

## Frequently asked questions

### Can I control Chrome volume without the extension?

Yes. The native mixer adjusts the entire browser. The extension adds individual tab controls. A tab set to 40% inside Chrome at 50% plays at 20% of its original linear level before device volume.

### Can I send different apps to different speakers?

The output picker changes the Mac’s default playback device. Per-app routing and microphone controls are outside this preview. A connected device may manage its own volume.

### Can I install MacMixer with Homebrew?

A public cask is planned. For now, use the source installer above. See [distribution](Docs/Distribution.md) for signing, notarization and release checks.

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

The project is generated from `project.yml`. After changing targets or adding files to the app or host, run `xcodegen generate` and include the updated project. Swift packages discover their sources directly. Run `Scripts/icons` to rebuild the macOS and Chrome icons from the transparent master in `Docs/Images`.

See [architecture and contributions](CONTRIBUTING.md), [hardware verification](Docs/Listening.md) and [release preparation](Docs/Distribution.md).

## License

MIT. See [LICENSE](LICENSE).
