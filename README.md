# MacronX for iOS & iPadOS

**Your MacronX inbox, anywhere.** Read briefs, filter by tag, inspect attachments, and listen to audio summaries in a fast, native app built for both iPhone and iPad.

![iOS](https://img.shields.io/badge/iOS-SwiftUI-000000?logo=apple&logoColor=white)
![iPadOS](https://img.shields.io/badge/iPadOS-Split_View-0A84FF?logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-Native-F05138?logo=swift&logoColor=white)
![Ecosystem](https://img.shields.io/badge/MacronX-Ecosystem-6E56CF)

**Ecosystem:** [macronx](https://github.com/macron1-automations/macronx) · [macronx-tui](https://github.com/macron1-automations/macronx-tui)

---

## Why MacronX on iPhone & iPad

MacronX keeps your incoming items organized so you can process what matters without living in a browser tab.

- **Triage fast** — Switch cleanly between **Processed** and **Archived** views and archive or unarchive items with a tap.
- **Find what you need** — Filter dynamically by tags that match your current view, or search locally across titles, summaries, sources, tags, and bodies.
- **Read comfortably** — Clean Markdown block rendering built for focused reading on mobile and tablet screens.
- **Listen on the go** — Built-in audio playback with a compact mini-player so you can catch up hands-free.
- **Inspect attachments** — View item attachments directly from the detail view in a dedicated inspector sheet.
- **Secure by default** — Connect to your own MacronX endpoint with a Bearer API token stored securely in the Apple Keychain.

---

## Designed for iPhone & iPad

| Platform | Experience |
| --- | --- |
| **iPadOS** | A balanced 3-column `NavigationSplitView` (**Sidebar** → **Inbox List** → **Detail View**) that lets you browse tags, scan items, and read briefs side by side. |
| **iOS** | Focused compact navigation tuned for one-handed triage, quick search, and effortless audio playback on the move. |

---

## The MacronX Ecosystem

Use the client that fits your moment — they all share the same MacronX workflows and API:

| Project | Role |
| --- | --- |
| [macron1-automations/macronx](https://github.com/macron1-automations/macronx) | The core MacronX platform and REST API powering your inbox, tags, and items. |
| [macron1-automations/macronx-tui](https://github.com/macron1-automations/macronx-tui) | The keyboard-driven terminal companion client. This app mirrors its **Processed** / **Archived** views and dynamic tag-filtering model. |
| **macronx-ios** *(this repo)* | The native SwiftUI client for iPhone and iPad. |

---

## Getting Started

1. Launch **MacronX** on your iPhone or iPad.
2. Open **Settings**.
3. Enter your **MacronX Server URL** (from your [macronx](https://github.com/macron1-automations/macronx) instance) and your **Bearer API Token**.
4. Tap **Test Connection** to verify your inbox and tag counts.
5. Save — your token is stored securely in the device Keychain, and your inbox syncs immediately.

---

## For Developers

### Tech Stack

- **UI**: SwiftUI with adaptive `NavigationSplitView` (`RootSplitView`)
- **State**: `@Observable` store (`MacronXStore`)
- **Networking**: Actor-based `MacronXAPIClient` talking to `/api/v1/inboxes` and `/api/v1/tags`
- **Security**: Keychain-backed `TokenStore` for Bearer tokens
- **Media & Content**: `AudioPlaybackManager` + `AudioMiniPlayerView`, custom `MarkdownBlockParser`

### Project Layout

```text
macronx/
├── macronx/
│   ├── Models/       # Data models (Inbox, Tag) & navigation/filtering logic
│   ├── Services/     # API client, Keychain token store, endpoint config, audio & Markdown
│   ├── State/        # MacronXStore (@Observable app state)
│   └── Views/        # SwiftUI screens (split view, sidebar, list, detail, mini-player, settings)
├── macronxTests/     # Unit tests
└── macronx.xcodeproj
```

### Build & Run

1. Clone the repository:
   ```bash
   git clone https://github.com/macron1-automations/macronx-ios.git
   ```
2. Open `macronx/macronx.xcodeproj` in Xcode.
3. Select an **iPhone** or **iPad** simulator (or your device) and press **Run** (`⌘R`).
4. Run unit tests with **Test** (`⌘U`).
