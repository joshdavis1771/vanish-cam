# Vanish Cam

Vanish Cam gives your webcam an anime-style teleport effect. Capture your empty room, then press **Control–Shift–V** to vanish into horizontal speed lines during a call. Press it again to reappear.

## Open the desktop app

Download the archive for your OS and processor from [GitHub Releases](https://github.com/joshdavis1771/vanish-cam/releases/latest). Extract it and keep the app files together.

| Platform | What to open |
| --- | --- |
| macOS 13 or later | **Vanish Cam.app**. The universal build contains both Apple Silicon and Intel versions. |
| Windows 10 or later | **vanish-cam.exe**. Use x64 for Intel or AMD, or ARM64 for Windows on ARM. |

The macOS download is ad hoc signed and has no Apple notarization. The Windows builds are unsigned. If you build the original native Mac app, it is available at `build/Vanish Cam.app` on macOS 14 or later. If you switch between the two Mac apps, quit the one you were using first so the new app can take over the feed and keyboard shortcut.

## Use it in Discord

1. Open Vanish Cam and click **Start camera**. Allow camera access if prompted. Click **Try demo room** if you want to test with a sample first.
2. In [OBS Studio](https://obsproject.com/download), add a **Browser** source. Leave **Local file** unchecked and paste `http://127.0.0.1:48731/obs`. Set the source to **960 × 540** and choose **Transform → Fit to Screen** on a 16:9 OBS canvas.
3. In OBS, click **Start Virtual Camera**. On macOS, approve the OBS camera extension if needed, then start the virtual camera. On Windows, use the OBS installer’s virtual-camera component. [OBS platform setup](https://obsproject.com/kb/virtual-camera-troubleshooting)
4. In Discord, open **User Settings → Voice & Video → Camera**. Select **OBS Virtual Camera**. Use **Test Video** to check the feed. Keep your usual microphone selected. [Discord camera guide](https://support.discord.com/hc/en-us/articles/360041721052-Video-Calls)
5. In Vanish Cam, click **Capture empty room** and step out of frame during the four-second countdown. Step back once it finishes. For the Instant Transmission pose, put two fingers to your forehead just before pressing **Control–Shift–V**.

Keep Vanish Cam and OBS open during the call. The saved room is a still image held in memory and cleared when you stop the camera. Keep the webcam steady so the still image lines up with the live video. If you opened OBS before Vanish Cam or switched Mac builds, refresh the OBS Browser source.

To customize the hotkey, click the current shortcut under **Teleport**, choose the modifiers and key, then click **Save shortcut**. It applies to both Vanish and Reappear and is saved when you quit. **Use default** fills in Control–Shift–V. If your system has already assigned a combination, choose a different shortcut.

## Build the desktop app

From the project root, with Node.js 22.12 or later:

```sh
npm --prefix desktop ci
npm --prefix desktop start
```

To package, run the following on the corresponding OS or on a compatible build host. Build the universal Mac bundle on macOS.

```sh
npm --prefix desktop run package -- darwin universal
npm --prefix desktop run package -- win32 x64
```

Replace `x64` with `arm64` for the Windows ARM build. Packages go into `release/`. To build the original native Mac app, run `./build.sh` with the Xcode Command Line Tools installed.
