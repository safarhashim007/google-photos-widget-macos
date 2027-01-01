<p align="center">
  <img src="Assets/Dayframe-Dark.png" width="140" alt="Dayframe icon">
</p>

<h1 align="center">Dayframe</h1>
<p align="center"><strong>Your memories, right on your Mac.</strong><br>
A native macOS photo widget for your Google Photos and local pictures.</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-black" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Swift-SwiftUI-orange" alt="Swift and SwiftUI">
  <img src="https://img.shields.io/badge/license-MIT-green" alt="MIT license">
</p>

![Dayframe widgets in the macOS widget gallery](docs/images/widget-gallery.webp)

Dayframe brings selected photos to your desktop in small, medium, and large native widgets. Prefer a movable frame? There's one of those, too.

## Made for your memories

- **Pick your photos** from Google Photos or your Mac.
- **Make it yours** with shuffle, in-order, or On This Day rotation.
- **Fit your desktop** with three widget sizes or an optional movable frame.
- **Keep a local collection** of resized previews, with duplicate detection and photo dates.
- **Feel at home on macOS** with a native interface and light and dark appearances.

| Light | Dark |
| --- | --- |
| ![Dayframe in light mode](docs/images/app-light.webp) | ![Dayframe in dark mode](docs/images/app-dark.webp) |

## Get started

You'll need macOS 14 or later, Apple's Command Line Tools, Swift 5.10 or newer, and a macOS 14+ SDK.

```sh
git clone https://github.com/safarhashim007/google-photos-widget-macos.git
cd google-photos-widget-macos
bash test.command
bash build.command
```

Unzip `build/Dayframe-Mac.zip`, move Dayframe to Applications, and open it. Import photos using **From Mac**, then right-click your desktop → **Edit Widgets** → search for **Dayframe**.

For direct Google Photos imports:

1. Enable the [Google Photos Picker API](https://console.cloud.google.com/apis/library/photospicker.googleapis.com) in a Google Cloud project.
2. Configure the OAuth consent screen and add your account as a test user if the app is in external testing.
3. Create a **Desktop app** OAuth client and download its JSON file. Keep it private and outside the repository.
4. In Dayframe, choose **Google Photos**, select the JSON file, sign in, and pick your photos.

Dayframe imports selected items, not your entire library, and does not automatically sync album changes. macOS controls widget refresh timing. Locally signed builds are not notarized, and widget registration may vary.

<details>
<summary>Adaptive icon and widget troubleshooting</summary>

To build the system-managed adaptive icon with Xcode 26 or newer, point `DEVELOPER_DIR` to your Xcode installation:

```sh
DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer" COMPILE_ADAPTIVE_ICON=1 bash build.command
```

Icon appearance also depends on **System Settings → Appearance → Icon & widget style**. If the widget doesn't appear, open Dayframe once, then check the widget gallery again. Locally signed extensions may require registration.

</details>

## How it works

Dayframe uses **Swift, SwiftUI, AppKit and WidgetKit**. Google Photos imports use the **Picker API and OAuth with PKCE**. The app stores resized JPEG previews and a JSON manifest locally; no dedicated backend is required. The optional desktop frame runs while the app is open.

## Tested

The included checks cover photo rotation, persistence, image processing, OAuth callback validation and mocked Google API responses. All three test groups passed on the developer's Mac. Live Google authentication and performance benchmarks are not covered by those tests.

## Built by

[**Muhammed Safar H**](https://github.com/safarhashim007) · Personal project · [MIT License](LICENSE)

Dayframe is independent and is not affiliated with Apple or Google.
