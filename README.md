<p align="center">
  <img src="Assets/Snapuccino.png" width="120" alt="Callie the calico cat peeking over a cappuccino">
</p>

# Snapuccino ☕🐈

**Capture. Annotate. Sip.**

A local-first screenshot, annotation and screen recording utility for macOS by [The Geekly Gal](https://projects.thegeeklygal.com/). Callie, my calico cat, is the unofficial quality assurance manager.

**macOS edition | v0.1.4 | Source preview**

## Why did I make this?

Built this because I did not wanna pay for 3rd party apps like Zight or whatever.

Apparently the solution to having too many subscriptions is to make another coffee-themed app. No monthly fees, just caffeine and questionable amounts of free time.

## What it does

- Capture an area, window or entire display.
- Annotate screenshots with arrows, highlights, text and more.
- Record your screen with optional microphone and system audio.
- Customize keyboard shortcuts and access captures from the menu bar.
- Keep your screenshots and recordings on your Mac.

## Choose your platform

| Platform | Branch | Status |
| --- | --- | --- |
| macOS 15+ | [main](https://github.com/allanajyan/snapuccino/tree/main) | Original Swift app |
| Windows 10/11 (64-bit) | [windows](https://github.com/allanajyan/snapuccino/tree/windows) | Experimental Windows Forms port |
| Linux | Not available | No Linux build |

You're currently viewing the macOS branch. Windows installation instructions are in the [Windows README](https://github.com/allanajyan/snapuccino/blob/windows/README.md).

## Installation (macOS)
Requires macOS 15 or newer and Xcode 16 or newer (including command-line developer tools). This is an early source preview. It has been tried on the creator’s Mac, but the full validation checklist below is still pending.

1. Download and extract the ZIP from GitHub (Code > Download ZIP), or clone the repository:

   ```bash
   git clone https://github.com/allanajyan/snapuccino.git
   cd snapuccino
   ```
2. Install Xcode and select its command line tools (Xcode > Settings > Locations).
3. Open Terminal in the extracted Snapuccino folder.
4. Run:

   ```bash
   chmod +x build.sh
   ./build.sh
   open dist
   ```

5. Drag the built app from `dist/` into Applications, replacing the old version if necessary. Launch it from Applications.
6. If macOS requests screen capture permission, allow Snapuccino in System Settings > Privacy & Security > Screen & System Audio Recording. Relaunch if needed. Enable Microphone permission only when you need to record narration.
7. Optionally run `./build.sh --dmg` to create a local DMG. The build uses ad-hoc signing and is not notarized or ready for public distribution.

### Permission troubleshooting

If the Screen & System Audio Recording toggle is already enabled but Snapuccino keeps asking for permission, quit Snapuccino completely and run:

```bash
tccutil reset ScreenCapture com.thegeeklygal.snapuccino
open /Applications/Snapuccino.app
```

Try taking a screenshot, grant the permission again, then quit and relaunch the app. Ad-hoc signing can cause macOS to request permissions again after rebuilds.

## Use
The cat icon in your menu bar keeps capture commands available when the main window is closed. Use the main window's Settings tab to change your save folder, image format, theme, audio and shortcuts. Recent captures are available from History. All media is local; there is no backend, subscription, telemetry or upload.

| Action | Default |
| --- | --- |
| Capture area and annotate | Control + Option + 1 |
| Quick area screenshot | Control + Option + 2 |
| Full screen screenshot | Control + Option + 3 |
| Window screenshot | Control + Option + 4 |
| Record selected region | Control + Option + 5 |
| Record entire display | Control + Option + 6 |
| Stop recording | Control + Option + 7 |

Defaults avoid the macOS Command + Shift screenshot shortcuts. Select a shortcut in Settings and press the desired combination. Escape cancels assignment. Duplicate or unavailable hotkeys are rejected.

## New in 0.1.1: unified capture picker
Every screenshot or recording shortcut opens a transparent picker on all connected displays. Click the Area, Window or Screen tab or press 1, 2 or 3; Space cycles modes. Escape cancels. The selected region has an orange outline and pixel dimensions, and only the outside is dimmed. Drag directly across any one display and release to capture. In Window mode hover over visible windows, click to select, or use Tab / Shift-Tab to cycle available windows and Return to confirm. In Screen mode click the desired display. The same options work for recordings, including individual windows. The picker closes before capture begins.

This builds on the original single-screen recording implementation. Multiple displays are eligible individually; simultaneous composite captures spanning displays are not implemented. Protected, minimized and unavailable windows are subject to macOS ScreenCaptureKit permissions and visibility restrictions.

## Annotation (new in v0.1.2)
- Choose Text, click the screenshot, enter your own words and press Apply. No placeholder stickers are added.
- Select any annotation by clicking it. Drag it to move it, use the corner handle for shape resizing, or use the color and size controls. Text and number labels can be edited with **Edit text**.
- Delete a selected object with the red trash icon or Delete key. Undo/redo includes additions, edits, movement and deletion.
- **Redact** now uses blur; **Solid** is an opaque black privacy mask. Blur is only visual masking and may be insufficient for sensitive material.
- **Save screenshot…** opens a native save dialog to choose a filename and destination. Quick captures keep their automatic filenames.
- Copy or export the flattened image as PNG or JPEG, without selection outlines. Screenshots are held in memory until saving.

## Recording
Select a display region, entire display, or individual window. Optional microphone and system audio, MP4/H.264, up to 1440p at 30 fps. The menu icon turns into a recording indicator; stop with the menu or shortcut. Initial implementation does not have pause/resume, video editing, webcam, cross-display recording, or GIF conversion.

## First-run validation checklist
- Build and start; verify app icon and menu.
- Grant screen permissions; capture region, screen and window; cancel via Escape.
- Test a second monitor placed to the left and above the main screen, as well as different Retina scale factors; verify outline, dimensions and selected pixels.
- Start from each shortcut and switch Area / Window / Screen using buttons or keys. Check window hover, Tab cycling, Escape from every display, overlay disappearance, and window recording.
- Confirm the desktop remains visible before dragging and that only the outside of a selection dims.
- Draw each annotation, undo/redo, save and copy; verify pixels and selected folder.
- Assign, disable and reset hotkeys; try duplicate and OS-reserved keys.
- Record 10 seconds, then stop; play saved MP4 and confirm region and audio.
- Test mic denied, unwritable save folder, and external display disconnection.
- Restart and verify preferences persist.

## Source structure
- Model.swift: capture, storage, global shortcuts and preferences
- Recording.swift: ScreenCaptureKit recording
- Selection.swift: unified transparent selector and capture configuration
- Editor.swift: annotation editor and flattened export
- SnapuccinoApp.swift: cozy SwiftUI app and menu bar
- Assets: user-selected calico icon and application metadata

## Support the project

Enjoying Snapuccino? [Buy The Geekly Gal a coffee ☕](https://buymeacoffee.com/thegeeklygal). The app remains free; support is entirely optional.

## Feedback

Found a bug? Open a GitHub issue with your macOS version, steps to reproduce, and any relevant error messages. Callie accepts treats but unfortunately cannot debug Swift.
