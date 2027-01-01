<p align="center"><img src="Assets/Dayframe-Dark.png" width="140" alt="Dayframe app icon"></p>

# Dayframe

**Your memories, on your Mac.**

A native macOS photo widget for selected Google Photos and local photographs, built with Swift, SwiftUI and WidgetKit. Supports macOS 14 or newer.

![Platform](https://img.shields.io/badge/platform-macOS%2014%2B-black)
![Version](https://img.shields.io/badge/version-1.3-blue)
![License](https://img.shields.io/badge/license-MIT-green)

## See Dayframe in action

### Native widgets

![Dayframe in the macOS widget gallery with small, medium and large sizes](docs/images/widget-gallery.webp)

### Light and dark appearance

| Light | Dark |
| --- | --- |
| ![Dayframe app in light mode](docs/images/app-light.webp) | ![Dayframe app in dark mode](docs/images/app-dark.webp) |

## Problem

People who keep their personal photographs in Google Photos do not have a direct native macOS widget integration for displaying those memories. Viewing them often requires opening a browser or maintaining a separate local collection.

## Solution

Dayframe imports explicitly selected photographs into a local collection and displays them in native macOS widgets, without requiring a dedicated backend server or a browser to remain open.

## Features

- Native small, medium and large WidgetKit widgets and an optional movable desktop frame.
- Google Photos Picker integration with OAuth 2.0 and PKCE, plus local image import.
- Shuffle, sequential and On This Day anniversary rotation.
- Resized JPEG previews, duplicate detection, EXIF capture dates and persistent local metadata.
- Native SwiftUI controls, About panel and light/dark application artwork.

## Architecture

```mermaid
flowchart TD
    A[Google Photos] --> B[OAuth and Picker API]
    B --> D[Image processing]
    C[Local images] --> D
    D --> E[Local photo storage]
    E --> F[Rotation engine]
    F --> G[WidgetKit timeline]
    F --> H[Desktop frame]
```

| Component | Responsibility |
| --- | --- |
| `Sources/App.swift` | SwiftUI interface, AppKit desktop frame and application lifecycle |
| `Sources/Google.swift` | OAuth, Picker sessions, pagination and image downloads |
| `Sources/Library.swift` | Image processing, photo metadata, storage and rotation |
| `Sources/Widget.swift` | WidgetKit timeline provider and widget rendering |
| `Tests/Check.swift` | Automated assertion-based checks with synthetic images and mock networking |

## Tech stack

Swift, SwiftUI, AppKit, WidgetKit, Foundation, ImageIO, CryptoKit, Network, Google Photos Picker API, OAuth 2.0 with PKCE, Icon Composer and Bash. Local storage uses a JSON manifest and JPEG previews, not a database server.

## Setup and usage

Clone the repository:

```sh
git clone https://github.com/safarhashim007/google-photos-widget-macos.git
cd google-photos-widget-macos
```

Run the build commands below, or use a locally built archive.

### Start here

1. Extract Dayframe-Mac.zip. Move Dayframe.app to Applications and open it once. The personal build is locally signed and has no Apple notarization. If macOS blocks the downloaded app, use the source build below.
2. Click **From Mac** to try a few local images, or **Google Photos** to connect your own Google Cloud desktop client.
3. Right-click the desktop, choose **Edit Widgets**, search for **Dayframe**, and pick a size. macOS decides when WidgetKit refreshes the display. A locally signed extension may be unavailable in the gallery.
4. **Show frame** gives you a separate desktop panel without requiring gallery registration. Leave Dayframe running. Drag to move, double-click to open the preview, or right-click for more options. Frame size controls the panel and the preview. Choose the WidgetKit size in the widget gallery.

## Google Photos

For a quick start without developer credentials, download selected images at [Google Photos](https://photos.google.com/), unzip any archive in Finder, then select the photos with **From Mac**.

For direct import, set up your own Google Cloud project once.

1. Enable the [Google Photos Picker API](https://console.cloud.google.com/apis/library/photospicker.googleapis.com).
2. Set up the [OAuth consent screen](https://console.cloud.google.com/auth/overview) for your personal app. For an external app in testing, add your Google account under Audience → Test users. Under Data Access, use only the scope `https://www.googleapis.com/auth/photospicker.mediaitems.readonly`.
3. Open [Clients](https://console.cloud.google.com/auth/clients), create an OAuth client of type **Desktop app**, and download the JSON. Keep this file private and outside the source folder.
4. In Dayframe, choose **Google Photos → Continue with Google**. Select the JSON, sign in through your browser and choose up to 250 items. Click **Done** and wait for the import count. Dayframe skips videos and duplicate previews. If an import stops early, previews already processed are retained.
5. Repeat the selection to add new photos. Dayframe asks for the JSON again after a restart. It cannot read your entire Google library or follow live changes to albums.

## Controls and privacy

- Shuffle plays one shuffled cycle before repeating. In order follows the import list. On This Day uses the same month and day in earlier years, with shuffle on days without a match. A photo without a capture date has no date label. Selecting an image outside today's memories switches to In order.
- Select a thumbnail to display it now. Right-click one to remove it. **Clear** removes the collection. Removal does not change your originals. Cached widget snapshots may remain visible until macOS refreshes.
- Resized JPEGs up to 1600 pixels and an album manifest with dates and display choices stay on your Mac. The personal build uses `~/Library/Application Support/dev.safar.dayframe/`. The widget is sandboxed and has read-only access to this folder. The personal host is a standard unsandboxed Mac app. No backend, analytics, account password storage or refresh tokens. Google sign-in uses PKCE and a temporary loopback listener on 127.0.0.1. Only Google receives sign-in and Picker requests. Anyone who sees your screen can see the photos.
- To remove access, visit [Google account connections](https://myaccount.google.com/connections). Clear the local collection separately. Dayframe is designed to follow the [Google API Services User Data Policy](https://developers.google.com/terms/api-services-user-data-policy), including Limited Use requirements.

## Build and test

Install Apple's Command Line Tools with Swift 5.10 or newer and a macOS 14+ SDK. In Terminal, change to this source folder and run the following commands.

```sh
bash test.command
bash build.command
```

Extract the resulting `build/Dayframe-Mac.zip` into Applications. Building on an Intel Mac targets Intel. The script compiles the native app, WidgetKit extension and icon without dependencies. Tests use synthetic images and a mock URL protocol. They don't log into Google or require personal photos.

For a developer-signed local build, use your real certificate name and team ID as environment variables.

```sh
TEAM_ID="YOURTEAMID" SIGN_IDENTITY="Apple Development: Your Name (ID)" bash build.command
```

This mode sandboxes both targets and uses a team-prefixed macOS App Group. It starts with a separate collection. Public distribution requires your own signing, notarization, privacy disclosures and Google verification as applicable.

## Widget registration troubleshooting

Rebuilt the widget extension using the Foundation extension entry point and kept the Swift widget declaration linked. The local photo storage path and app/widget bundle identifiers are unchanged. Quit the old Dayframe, replace it in Applications, open it once, then check Edit Widgets. If needed, register the new extension with:

```sh
pluginkit -a /Applications/Dayframe.app/Contents/PlugIns/DayframeWidget.appex
pluginkit -e use -i dev.safar.dayframe.widget
pluginkit -m -v -i dev.safar.dayframe.widget
killall chronod
killall NotificationCenter
```

Confirm that the registered extension is the version included in your installed build. The widget binary signature and entry point have been verified; locally signed extensions may still depend on macOS registration behavior.

## Version 1.3 appearance and interface

- System-native unified title bar, toolbar, photo library and grouped settings.
- About Dayframe is available in the app menu and the settings pane. Credits: Muhammed Safar H.
- Light and dark icon artwork automatically follows effective system appearance inside the app and on the running Dock icon.
- The default build includes a light static ICNS fallback and uses the running-app appearance switching. The optional Xcode build compiles a system-managed adaptive icon catalog.
- To compile the included Icon Composer package with Xcode 26 or newer, run:

```sh
DEVELOPER_DIR="$HOME/Downloads/Xcode.app/Contents/Developer" COMPILE_ADAPTIVE_ICON=1 bash build.command
```

Adjust the Xcode location if necessary. The optional catalog has been compiled and inspected on the developer’s Mac. Actual icon styling follows the separate macOS **Icon & widget style** setting under System Settings → Appearance. The default build requires only the Command Line Tools.

## Results

**Status:** Working personal application, version 1.3. The automated test runner passed all three check groups on the developer’s Mac:

| Test group | Result |
| --- | --- |
| Rotation, wraparound, anniversaries, scheduling, shuffle and persistence | Passed |
| Preview resizing, EXIF dates, duplicate detection and invalid files | Passed |
| OAuth callback validation, polling timing, host validation, mock pagination and video exclusion | Passed |

These checks do not establish live Google account authentication, production-scale performance or external user adoption. No formal performance benchmarks or external user feedback are reported.

## Limitations

- Google Photos access is restricted to explicitly selected items rather than automatic whole-library or live album synchronization.
- Native widget refresh is controlled by macOS.
- Google import requires a personal desktop OAuth client configuration.
- The default personal build is locally signed and not notarized.
- Automated Google network checks use mock responses, not a live account.

## Proposed roadmap

- [ ] Individual photo collections per widget
- [ ] Additional widget layouts
- [ ] Improved onboarding
- [ ] Automated macOS build and test workflows
- [ ] Broader integration and compatibility tests
- [ ] Signed and notarized public releases

## Developer and license

Developed by [Muhammed Safar H](https://github.com/safarhashim007) as a personal software engineering project.

Licensed under the [MIT License](LICENSE). Dayframe is independent and is not affiliated with Apple or Google.
