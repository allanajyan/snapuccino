<p align="center">
  <img src="Windows/Callie.png" width="120" alt="Callie the calico cat">
</p>

# Snapuccino ☕🐈

**Capture. Annotate. Sip.**

A local-first screenshot, annotation and screen recording utility by [The Geekly Gal](https://projects.thegeeklygal.com/). Callie remains our unofficial quality assurance manager.

**Windows edition | v0.1.2 | Experimental source preview**

Built this because I did not wanna pay for 3rd party apps like Zight or whatever.

Apparently the solution to too many subscriptions is another coffee-themed app. Now with extra espresso for Windows users.

## Choose your platform

| Platform | Branch | Status |
| --- | --- | --- |
| Windows 10/11 (64-bit) | [windows](https://github.com/allanajyan/snapuccino/tree/windows) | Experimental .NET Windows Forms port |
| macOS 15+ | [main](https://github.com/allanajyan/snapuccino/tree/main) | Original Swift application |
| Linux | Not available | No Linux build |

## Windows features

- Capture a custom area across monitors, the monitor under the cursor, or the visible bounds of a selected window.
- Preview and annotate screenshots: pen, arrow, rectangle, ellipse, highlighter, text, numbered markers, blur redaction and solid masks. Select, move, resize, recolor, edit text or delete annotations with the red trash icon; undo/redo includes object changes. Copy or save with a custom filename as PNG or JPEG.
- Quick area screenshot saves immediately, with an optional clipboard copy.
- Record a region, monitor or selected window's fixed screen area as H.264 MP4 using FFmpeg.
- Use one optional DirectShow audio input (microphone or available system-audio capture device).
- Tray menu, recent images/videos in the selected save folder, save folder preferences and default global hotkeys.
- Local files only; no subscription, account, backend or upload.

## Installation (Windows)

### Download a prebuilt Windows x64 app

Open the latest successful [Windows build](https://github.com/allanajyan/snapuccino/actions/workflows/windows-build.yml). Sign in to GitHub, open the run and download **Snapuccino-Windows-x64** under Artifacts. Unzip the entire folder and run `Snapuccino.exe`. The packaged app includes the .NET runtime, so the SDK is not required for this download. FFmpeg is still a separate dependency for recording. The app is unsigned, and GitHub build artifacts are temporary. See [Actions](https://github.com/allanajyan/snapuccino/actions/workflows/windows-build.yml) for new builds.

### Build from source

### Requirements

- Windows 10/11 (64-bit).
- [.NET 8 SDK](https://dotnet.microsoft.com/download/dotnet/8.0) for building.
- A Windows build of [FFmpeg](https://ffmpeg.org/download.html) with gdigrab, DirectShow and libx264 if you want screen recording. Screenshots and annotations do not require FFmpeg.

Open PowerShell after installing the SDK. Clone or download the **windows** branch:

```powershell
git clone -b windows https://github.com/allanajyan/snapuccino.git
cd snapuccino
dotnet run --project Windows/Snapuccino.csproj
```

### Build a standalone Windows app

```powershell
dotnet publish Windows/Snapuccino.csproj -c Release -r win-x64 --self-contained true -o Windows/dist/win-x64
```

Open `Windows\dist\win-x64\Snapuccino.exe`. Keep the other files in that folder alongside it. For Windows on ARM, replace `win-x64` with `win-arm64`. The build is unsigned and not an installer.

### Recording setup

1. Install FFmpeg and put its executables on PATH, or enter the absolute path to ffmpeg.exe in Snapuccino Settings.
2. Leave the audio field blank for silent recording. To identify an optional audio capture input, run:

   ```powershell
   ffmpeg -list_devices true -f dshow -i dummy
   ```

3. Copy the exact audio device name into Settings, then save. A microphone is optional. System audio depends on a compatible device being available (for example, Stereo Mix or an installed loopback capture device). Mixing two audio devices is not implemented.
4. Record a short test and stop via Ctrl+Alt+7 or the system tray.

## Annotation editor

Select a drawing tool and draw on the screenshot. Text opens an entry dialog; click Apply to insert it. Use Select to click annotations, then drag them or resize shapes using the corner handle. Use Edit text for text and numbers, the red trash icon (or Delete) to remove them, and the color/size controls to edit styling. Redact is a cosmetic blur; use Solid for sensitive details. Save screenshot opens the standard Windows save dialog to name the file and choose its destination. Quick capture keeps an automatic filename.

## Shortcuts

| Action | Default |
| --- | --- |
| Capture area and annotate | Ctrl + Alt + 1 |
| Quick area screenshot | Ctrl + Alt + 2 |
| Capture current monitor and annotate | Ctrl + Alt + 3 |
| Select window and annotate | Ctrl + Alt + 4 |
| Record region | Ctrl + Alt + 5 |
| Record monitor | Ctrl + Alt + 6 |
| Stop recording | Ctrl + Alt + 7 |

If another program registers a shortcut first, use the buttons or tray menu. To close the running app completely, choose **Quit** from the tray.

## Known limitations and testing

This is an initial Windows port, not a feature-for-feature replacement for macOS. Window captures and recordings use visible screen pixels, so overlapping windows, movement and protected content can affect them. There is no isolated window stream, automatic WASAPI loopback, mixed audio, global shortcut editor, pause/resume or video editor yet. Region selection spans the virtual desktop; test mixed DPI and monitors with negative coordinates. 

The source was prepared without a Windows runtime. A successful build is not evidence that capture or recording has been verified on a real Windows machine. Before distributing:
- Build and launch on Windows 10/11.
- Verify capture regions in mixed-DPI and multi-monitor configurations, including windows on the left of the primary screen.
- Exercise all annotations, undo/redo, save and copy.
- Test keyboard shortcuts while other programs are active and verify tray quit.
- Test screen and region MP4 recording with FFmpeg and optional audio.
- Verify start failures, unwritable folders, and recording finalization.
- Restart to check saved preferences and recent capture history.

The original macOS source is retained in this branch for reference; the Windows project lives in `Windows/`.

## Support the project

Enjoying Snapuccino? [Buy The Geekly Gal a coffee ☕](https://buymeacoffee.com/thegeeklygal). The app remains free; support is entirely optional.

## Feedback

Open a [GitHub issue](https://github.com/allanajyan/snapuccino/issues) with the Windows version, app version and steps to reproduce. Callie accepts treats, but hasn't learned C# yet.
