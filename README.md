<img src="Branding/CamMyMac.png" alt="" width="104" align="right">

# CamMyMac

Use a photo or a looping video as your webcam background across meeting apps. Pick a scene in the Mac menu bar, then select **CamMyMac** as your camera in Zoom, Microsoft Teams or another app that accepts virtual cameras.

**Apple Silicon · macOS 15 or later · 1080p at up to 30 fps · [GPLv3](LICENSE)**

[Video Demo](#video-demo) · [Install](#install) · [Background formats](#background-formats) · [Limitations](#limitations) · [Build from source](#build-with-xcode) · [Uninstall](#uninstall)

## Why CamMyMac?

We built CamMyMac at **Moroz Inc.** to use the same animated backdrop in meetings across different apps. Each app has its own background library and rules about which videos it accepts. With CamMyMac, the meeting app gets a finished camera feed. You can change the scene once, even while two apps are using the camera.

- **Bring your own loop.** A short MP4 works even when the meeting app's background picker accepts only still images.
- **Keep lettering readable.** Mirror your camera image while leaving logos and text in the background facing the right way.
- **Skip the production setup.** For a single camera and backdrop, you can work entirely from the menu bar. A full video mixer is a better fit for multiple layers, transitions or audio routing.
- **Work locally.** CamMyMac uses Apple's Vision, Metal and Core Image frameworks. It has no network access, account, analytics, microphone input or recording feature. The receiving app can still transmit or record the result.

## Video Demo

[![Watch the CamMyMac demo on YouTube](https://i.ytimg.com/vi/PRzdodjVFYc/maxresdefault.jpg)](https://www.youtube.com/watch?v=PRzdodjVFYc)

[I Built a Free Virtual Camera for Zoom and Teams on Mac](https://www.youtube.com/watch?v=PRzdodjVFYc) · ShiftHackZ on YouTube

## Screenshots

<p>
  <img src="docs/preview.png" width="47%" alt="CamMyMac preview with Horizon selected and the plus button beside Backgrounds">
  <img src="docs/add-background.png" width="47%" alt="Dark mode with the panel highlighted as a drop target for another image or video">
</p>

These panel screenshots use a fictional, AI-generated model composited over [Horizon](Branding/Horizon.mp4), the only bundled background. They illustrate the controls. Live edge quality depends on your camera and lighting.

## Install

1. Download `CamMyMac-…-arm64.dmg` from the [latest GitHub release](https://github.com/ShiftHackZ/CamMyMac/releases/latest). Open the disk image, drag **CamMyMac** to **Applications**, eject the disk image and open the app from `/Applications`. You can also [build it yourself](#build-with-xcode).
2. Click the CamMyMac icon in the menu bar. Choose **Install Extension**. If prompted, open **System Settings → General → Login Items & Extensions**. Under **Extensions**, select **By Category** if available. Open **Camera Extensions** and turn on **CamMyMac Camera**. Follow any prompt to reopen the app or restart your Mac.
3. Click **Allow Camera Access**, approve the macOS prompt and choose your physical camera. The picker lists available built-in, external and Continuity cameras.
4. Check the preview. In the meeting app's video settings, select **CamMyMac** and disable other background effects in that app and the macOS video menu. Check the meeting app's preview before joining.

Leave CamMyMac running. Closing the panel keeps an active call going. When the panel and all camera clients close, capture and background processing stop. Enable **Open at Login** if you want CamMyMac to start when you sign in.

## Change the background

Start with Horizon, a 16-second loop. Click **+** beside **Backgrounds**, drop files onto the open panel or use **Open With → CamMyMac** in Finder. Click a thumbnail to switch scenes. The checkmark shows which one is active.

CamMyMac copies imports into its sandbox and remembers your camera, library, selected background and mirror settings. Right-click a thumbnail and choose **Remove Background** to delete that copy. Your original stays where it was. Horizon is always available.

### Background formats

| Input        | Common examples                       | Playback                                                                |
| ------------ | ------------------------------------- | ----------------------------------------------------------------------- |
| Still images | JPEG, PNG, HEIC, TIFF                 | macOS Image I/O decodes the first frame, including for animated images. |
| Video        | MP4 or MOV with H.264 or HEVC (H.265) | AVFoundation loops the first video track. Audio is ignored.             |

Support depends on the decoders installed on your Mac. Files must be local, readable and unprotected. A filename extension alone doesn't guarantee playback. For the closest fit, use a 16:9 image or a 1920 × 1080 clip whose last frame leads into its first. Other aspect ratios are cropped to fill the frame.

## Limitations

- **Background replacement can reveal part of your room.** Hair and fast movement can flicker, especially in low light. An object you hold up may disappear. Check the preview before sharing anything sensitive.
- **One output format:** 1920 × 1080 at a target of 30 fps. Hardware load can cause dropped frames. The receiving app decides what resolution and frame rate other people see. Some apps or managed Macs restrict virtual cameras.
- **Camera availability:** If your chosen camera disconnects, CamMyMac keeps the selection and stops sending new frames. A client may hold its last frame. Select another camera or reconnect the original.
- **Mirroring:** **Mirror myself** and **Mirror background** independently flip your camera image and the selected photo or video in the outgoing stream. Meeting apps can also flip their entire self-preview without changing what others see.

## Troubleshooting

- **The preview looks right but Zoom shows a different room:** Set Zoom's background to **None**. macOS also has a per-app **Background** effect. If the green video menu doesn't show that control for Zoom, temporarily select the physical camera in Zoom's local settings preview, turn off **Background** for Zoom in the menu bar, then select **CamMyMac** again. Do this outside a call so you don't show the room to participants. CamMyMac has a separate macOS effects setting.
- **Teams still shows the physical camera:** After selecting CamMyMac, switch away from **Settings → Devices** and reopen it. Verify the background in the preview before joining a call.
- **CamMyMac is missing from a camera picker:** Check that the app is in `/Applications` and the camera extension is enabled. Reopen CamMyMac and the meeting app. Some macOS versions can report an enabled extension before its camera service is available after an upgrade. Restart the Mac if the camera is still missing.
- **Black or frozen picture:** Check the CamMyMac preview, camera choice, selected background and **System Settings → Privacy & Security → Camera** for both apps. Reconnect the selected camera or choose another. A development build also needs valid signing and provisioning.

## Build with Xcode

Use a recent Xcode with the macOS 15 SDK or newer, an Apple Development signing identity and a developer team able to provision the System Extension installation capability. Sign in to Xcode and register the development Mac with that team. Ad-hoc and self-signed builds cannot install this camera extension on a normally secured Mac. Leave SIP enabled.

Create a local, ignored `Config/Local.xcconfig` before opening `CamMyMac.xcodeproj`:

```xcconfig
DEVELOPMENT_TEAM = YOUR_TEAM_ID
MACCAM_IDENTIFIER = com.example.CamMyMac
```

Replace the example identifier with a unique one your team controls. Set it in the configuration file so Xcode also resolves the embedded extension's filename correctly. Both targets use automatic signing, the same team and a team-prefixed app group. The extension identifier is the app identifier plus `.Camera`. If maintaining a fork alongside another installation, also assign unique device and stream UUIDs in `Shared/CameraFormat.swift` to avoid collisions.

Build the **CamMyMac** scheme for **My Mac** in Xcode or run:

```sh
xcodebuild -project CamMyMac.xcodeproj -scheme CamMyMac -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build \
  -allowProvisioningUpdates build
```

Quit any running copy, then use Finder to copy `build/Build/Products/Debug/CamMyMac.app` to `/Applications`. Launch the installed copy. Running directly from Derived Data won't install the extension. Increase `CURRENT_PROJECT_VERSION` in `Config/CamMyMac.xcconfig` when changing extension code. Once setup has succeeded, the app requests replacement on a newer build.

For upgrades from MacCam, keep the signing team, bundle identifiers and camera UUIDs unchanged. The internal `MACCAM_IDENTIFIER` setting and storage path retain the old name for compatibility.

## How it works

- `App/` owns the SwiftUI panel, permissions, camera selection, background files and login item. It keeps managed copies in `Library/Application Support/MacCam/Backgrounds` inside its sandbox container. The camera extension has no camera or user-file entitlement.
- `App/Pipeline/` captures with AVFoundation and either decodes an image once or plays a video-only composition with `AVPlayerLooper`.
- A stateful Vision request produces a person mask. A Metal kernel suppresses isolated specks and smooths confidence across frames, responding faster where brightness changes. Core Image refines edges at half resolution. Mirroring transforms the camera image and its mask together before blending with the full-resolution background. The preview and camera output share the result.
- `Camera/` provides the [Core Media I/O camera extension](https://developer.apple.com/documentation/coremediaio/creating-a-camera-extension-with-core-media-i-o). Its source reports demand with a read-only property. The host listens for changes, so writing to the sink cannot keep capture alive. The sink uses the CMIO client's PID to check the running producer's code signature, team and app identifier with Security.framework. One producer serves all consumers.
- `Shared/CameraFormat.swift` defines the stream IDs, timing, BGRA format and demand property. The renderer limits its IOSurface-backed pool to six buffers. The host skips late input and skips enqueueing when a frame is already waiting. Slow consumers can see dropped frames.

## Hardware checks

**Release 1.0.0 (7):** After removing the development installation and resetting permissions, we installed the Developer ID–signed, notarized DMG on the same Mac. The app requested camera access and extension approval again. Only Horizon was present. Zoom's local preview showed the live composite with the panel closed. We also checked HEIC and HEVC/MOV imports, removal of managed copies and capture stopping when Zoom's preview closed.

### Performance measurements

Development build 1.0 (6), MacBook Pro with M4 Max and 128 GB memory, macOS 27.2.1, Xcode 27.3. The built-in camera and Horizon (1080p H.264, 24 fps) were used with the CamMyMac panel open and the local settings previews of Zoom 7.1.9 and Microsoft Teams 26304.1206.5384.1209. No meeting was joined.

| Preview             | Relay fps | Capture to relay | Host processing | Host CPU | Host memory | Host GPU time |
| ------------------- | --------: | ---------------: | --------------: | -------: | ----------: | ------------: |
| Zoom                |      29.9 |           110 ms |         29.9 ms |      69% |  570–580 MB |      281 ms/s |
| Zoom and Teams      |      29.8 |           108 ms |         29.4 ms |      68% |  570–589 MB |      287 ms/s |
| All previews closed |         — |                — |               — |     0.3% |      103 MB |        0 ms/s |

Frame and latency values average twelve five-second intervals after startup. Capture to relay runs from the camera timestamp to the extension sending the frame. It excludes client display, encoding and network delay. Host processing starts at the capture callback.

`top` supplied 15 active samples per configuration and five idle samples, with 100% equal to one CPU core. The extension used about 2–3% CPU active, 0.0% idle and about 5 MB. GPU time is the change in the host's Metal `accumulatedGPUTime` counters from `AGXDeviceUserClient` per elapsed second. This measures scheduled work. Total GPU utilization also depends on other processes. These short samples vary with system load.

Both clients displayed the composite, and the two-client sample queued all 1,794 rendered frames across several loops. Streaming continued after Teams disconnected. Closing Zoom's preview and the CamMyMac panel stopped capture.

Zoom showed the foreground flip while Horizon's wordmark stayed readable. HEIC stills and HEVC/MOV playback were checked via **Open With**. After **Quit** and relaunch, the camera, selected image, mirror setting and disabled login item matched the previous session. Removing both test imports left their original files unchanged.

These measurements cover local previews on one Mac. Remote call quality, frame-perfect loop boundaries, low-light and held-object segmentation, macOS 15 hardware, external and Continuity cameras, unplug/replug, sleep/wake, login startup and drag-and-drop remain unverified.

For a local check, open a meeting app's video settings, select CamMyMac, and close the menu-bar panel. Open a second app's preview, then close the previews one at a time. Debug builds log demand, loop count, frame timings and relay counts locally:

```sh
systemextensionsctl list
system_profiler SPCameraDataType
log stream --style compact --predicate 'subsystem == "CamMyMac"'
```

## Build a signed DMG

For maintainers: complete the Xcode setup above. You also need a **Developer ID Application** certificate with its private key in Keychain, distribution provisioning, Python 3 and access to [Apple's notary service](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution). Run these commands from the project root. The credential setup is interactive and only needed once per profile.

```sh
python3 -m venv build/dmg-venv
source build/dmg-venv/bin/activate
python -m pip install 'dmgbuild==1.6.7'
xcrun notarytool store-credentials "CamMyMac"
DEVELOPMENT_TEAM=YOUR_TEAM_ID NOTARY_PROFILE=CamMyMac ./scripts/release.sh
```

[`release.sh`](scripts/release.sh) archives the arm64 Release scheme, exports the app and extension with Developer ID signing, checks their signatures and bundled resources, and submits the app to Apple. It staples the accepted ticket, builds the drag-to-Applications installer, signs and notarizes the DMG, then validates both Gatekeeper assessments. The final image goes in `dist/` and the script prints its SHA-256 digest.

Keep credentials in Keychain and local overrides in `Config/Local.xcconfig`. The [Git allowlist](.gitignore) excludes build outputs, personal media, local signing files and unlisted assets. Review `git status --short` and the staged diff before publishing. Update the allowlist when adding public resources. Publish the exact corresponding source for each distributed binary alongside the release.

## Uninstall

Close camera clients and choose **Quit** in CamMyMac. To remove the app and reset the current user's setup, run the following from this source tree while the app is still in `/Applications`:

```sh
./scripts/purge.sh
```

Run as the signed-in user, without `sudo`. Confirm **Remove CamMyMac** and approve any macOS request to remove the extension. **This deletes all imported copies and preferences.** The script also unregisters Open at Login, resets CamMyMac's privacy permissions and removes the installed app. Original media and other apps' permissions stay intact.

The script targets the official bundle identifier and requires build 7 or later. On an older installation, update the app, open it and finish the camera extension upgrade first. macOS requires the embedded and active extension versions to match for removal. It can retain protected container directories and system records. If `systemextensionsctl list` shows **waiting to uninstall on reboot**, restart to finish removal. Other users' personal settings are outside the script's scope.

## License and attribution

CamMyMac, its icon and the Horizon background were created by **Moroz Inc.** Copyright © 2026 Moroz Inc.

CamMyMac is free software under the [GNU General Public License, version 3 only](LICENSE) (`GPL-3.0-only`). The GPL permits commercial use. If you need different terms, for example to distribute CamMyMac as part of a proprietary product, contact Moroz Inc. through the repository owner to ask about a separate license. Moroz Inc. may grant one for specific uses.
