# Contributing to MacMixer

Run `Scripts/test` for native and protocol changes. Run `Scripts/test --browser` for extension and helper changes. Include OS and browser versions for playback fixes. Keep test media synthetic or freely licensed. Keep browsing information and recordings out of issues and logs.

## Where changes belong

| Area | Responsibility |
| --- | --- |
| App | SwiftUI views, AppKit menu bar lifecycle, preferences and user actions |
| MixerKit / Hardware | Core Audio properties, output device and process discovery |
| MixerKit / AudioEngine | Serial control queue, one private tap and aggregate per adjusted app |
| Render | Real-time PCM processing and atomic gain, heartbeat and peak exchange |
| MixerKit / Levels | Volume, mute, activity expiry, priority and override semantics |
| MixerKit / Bridge and LocalPeer | Bounded messages, user-only Unix socket and peer verification |
| Host | Chrome launch contract and per-user registration |
| Extensions/Chrome | Browser events, document identity, optional permissions and per-frame media ownership |

## Invariants

The UI owns user intent. The serial control queue owns Core Audio resources. Keep allocation, locks, logging, filesystem access and Swift object lifetimes out of the render callback. Validate sample formats before activating a channel. Never route an unidentified input to the output.

Persist app levels by bundle identity. Match a helper to its enclosing application on disk. A stream may be silent even if it is running. Treat peaks as evidence only where they can be measured. When a channel fails, remove the tap and show the loss of control.

Apply saved volume, mute, temporary priority and tab gain once each. For example, 50% Chrome volume and 40% tab gain yield 20% linear amplitude before hardware volume. User changes take precedence over the active priority session.

A browser connection publishes complete snapshots with increasing revisions. Validate session, tab and document identity before each action. Keep native host stdout exclusively for length-prefixed JSON. A new browser integration should implement the same capability model and have its own explicit origin and registration. Avoid granting all-site access to work around unsupported players.

Keep optional integrations local. No network dependencies in the application, no tracking and no stored audio.
