<h1 align="center">
  <br>
  <img src="Amys_FaceID/Assets.xcassets/appicon.imageset/appicon.png" alt="Amys_FaceID" width="150">
  <br>
  Amys_FaceID
  <br>
</h1>

<h3 align="center">Face unlock for your Mac</h3>

<p align="center">By <b>Amys James</b></p>

**Amys_FaceID is a free, open-source macOS app that unlocks your Mac with your face using your webcam, like Face ID on iPhone.** It runs entirely on-device and needs macOS 15+ on an Apple Silicon or Intel Mac.

Unlock your Mac with a glance — no typing, no reaching for the Touch ID key. Face recognition uses Apple's Vision and Core ML frameworks, so your face data and your Mac password never touch the internet. The UI lives in your MacBook's notch, with fluid Dynamic Island–style animations.

---

> [!WARNING]
>
> ## Read before downloading
>
> ## Amys_FaceID is not as secure as Apple's Face ID or Touch ID
>
> MacBooks don't come equipped with the depth sensors that make iPhone Face ID trustworthy and secure. An
> iPhone builds a 3D map of your face; a MacBook webcam sees a flat 2D image. That means:
>
> - Amys_FaceID defeats, with reasonable confidence, a printed photo and a photo on a phone screen (heavy liveness detection must be turned on)
> - Amys_FaceID does not reliably defeat a video of you
> - macOS has no API that lets a third-party app authorize a login, so Amys_FaceID unlocks by typing
> your stored password on the lock screen
>
> Amys_FaceID is a convenience feature, not a security upgrade. Only continue if you accept the tradeoff.

## Installation

**Requirements:**

- macOS 15 Sequoia or later
- Apple Silicon or Intel Mac

There is no prebuilt download yet — see [Building from source](#building-from-source).

## Permissions

| Permission | Why |
|---|---|
| **Camera** | To see your face. Frames are processed in memory and never written to disk, unless you turn on photos of failed attempts. |
| **Accessibility** | To type your password into the lock screen. |
| **Touch ID** | Gates the key that encrypts your face data and password. |
| **Location** | Optional. Only used by Trusted places to check where you are and which Wi-Fi you're on. |

## How it works

1. Launch the app and follow the onboarding to enroll your face. Amys_FaceID guides you through capturing your face, with one slow roll of your head — no need to stop and hold each direction. It also tries to recognise you in glasses or a face mask from that one scan; if it often misses, scan again with them on, during setup or later from Settings → Face. With a mask there is nothing to roll: just look at the camera for a few seconds. Each frame becomes a 512-number *embedding* — a mathematical fingerprint — and the image is thrown away.
2. Enter your Mac password once, encrypted behind Touch ID.
3. When your Mac locks or wakes from sleep, the animation appears in the notch and starts searching for a face.
4. If it's you — and the liveness checks agree you're a real person — Amys_FaceID types the password and you're in.

## Features

| Feature | Description |
|---|---|
| **Face unlock** | Triggers on wake, on lock, or on pressing space at the lock screen. Pick any combination. |
| **Trusted places** | Only use Amys_FaceID at locations or on Wi-Fi networks you trust. Everywhere else it stays paused. |
| **Multiple identities** | Enroll several people, or several versions of yourself — with glasses, a beard, different lighting. Toggle any of them off without deleting. |
| **Lock when you leave** | Optional, off by default. After 1–10 minutes without mouse or keyboard use, takes a short look through the camera and locks the Mac if you're not there. The camera light turns on for each look. |
| **Visitors** | Notes when a face couldn't unlock your Mac. Photos are optional and off by default. Encrypted on this Mac and deleted after 30 days. |
| **Vietnamese and English** | Pick on the first screen, switch any time in Settings → General. |
| **Liveness checks** | Watches for the motion and reflections that separate a real face from a photo. *Light* or *Heavy* strictness, or off. |
| **System password dialogs** | Optional. Adds a “Use Face” button under macOS's own password dialogs. Nothing is scanned until you click it, and liveness checks are always on. Does not cover websites, other apps' logins or `sudo` in Terminal. |
| **Notch UI** | A closed pill that expands into a little mochi: it looks at you while scanning, puts on glasses or a mask when you do, smiles when you're in and shakes its head at strangers. Hover to retry — or turn animations off entirely and Amys_FaceID stays invisible. |
| **Camera & display** | Choose which camera to use, including external webcams, or different cameras for the built-in display vs. an external monitor. |
| **Auto-locking sessions** | The Touch ID session re-locks itself after an idle period you choose, so an unattended Mac doesn't stay authorized forever. |
| **Trackpad haptics** | Hovering over the notch will trigger haptics |
| **Edge light** | Lights up the edges of your screen when it's too dark for the camera to see your face. |
| **Notchless Mac support** | On Macs without a notch, Amys_FaceID shows a pill-shaped, Dynamic Island–style design instead. |
| **Your data, your call** | Edit or delete your enrollment or stored password at any time, or clear all Amys_FaceID data at once. The encrypted files are removed immediately. |

---

# Privacy and Security

Amys_FaceID is designed to keep biometric data and credentials on-device.

### Face data

Amys_FaceID never stores camera images, with one exception you have to turn on yourself: small photos of failed unlock attempts (Settings → Visitors), encrypted like everything else and deleted after 30 days. During enrollment, each captured face is converted into a **512-dimensional embedding** using an ArcFace-based Core ML model. The original frame is then discarded.

Embeddings are stored locally and encrypted with **AES-GCM**.

### Credentials

Your Mac password is stored as encrypted data and is never written to disk in plaintext. The encryption key is a **256-bit AES key stored in the macOS Keychain**, protected by `userPresence` — requiring Touch ID or your device password.

The key is only held in memory while an authorized Amys_FaceID session is active.

### Unlock pipeline

Amys_FaceID won't type your password simply because a face matches. An unlock requires all of the following:

1. A valid Amys_FaceID session is authorized.
2. The Mac is actually at the lock screen.
3. An enabled identity matches above the configured similarity threshold.
4. Liveness checks accept the detected face.
5. Accessibility permission is available to enter the password.

Face recognition and liveness detection run independently and must both succeed before the password is entered. 

### Local by design

Face recognition, face enrollment, and liveness detection run entirely on-device using Vision and Core ML. Amys_FaceID does not send face data, camera frames, or credentials to a server.

### How it tells a face from a photo

Five independent cues over a rolling ~2s window, in two roles:

- **Deny cues** are evidence of a spoof — screen glare, or a device-shaped rectangle framing the
face. Either one fails the scan outright and overrides anything else.
- **Confirm cues** are evidence of a real face — flat-vs-3D landmark geometry, nose parallax
across head turns, blinks. Any one is enough, and their absence is never a failure, since a
live person can sit still and not blink.

Light detection only includes deny cues. Heavy detection includes both deny and confirm cues.

### Face Lab

Face Lab is a hidden debug console to test face recognition and liveness detection with real values.

**To open it:** Settings → About, then click the app icon 5 times. A
debug section should appear in the sidebar.

---

## FAQ

**Can I unlock my Mac with my face?**
Yes. Amys_FaceID uses your Mac's built-in or external webcam to recognize your face at the lock screen and unlock it, similar to Face ID on iPhone. Macs don't support Face ID natively.

**Is Amys_FaceID free?**
Yes. Amys_FaceID is free and open source under the MIT License.

**Does Amys_FaceID work on Intel Macs and Macs without a notch?**
Yes. It runs on Apple Silicon and Intel Macs with macOS 15 Sequoia or later. On Macs without a notch, the UI appears as a Dynamic Island–style pill.

**Is Amys_FaceID as secure as Face ID?**
No. Mac webcams can't capture depth, so Amys_FaceID can't match Face ID's security. It blocks printed photos and photos on a phone screen with reasonable confidence, but not reliably a video of you. Treat it as a convenience feature.

**Does Amys_FaceID upload my face or password?**
No. Face recognition runs on-device with Vision and Core ML. Camera images are never stored, face embeddings are encrypted with AES-GCM, and your password is encrypted with a key kept in the macOS Keychain behind Touch ID.

---

## Building from source

### Prerequisites

- macOS 15+
- Xcode 26+

### Installation

1. Clone repository:
   ```bash
     git clone https://github.com/Amys040207/Amys_FaceID.git
     cd Amys_FaceID
   ```
2. Open in Xcode:
   ```bash
     open Amys_FaceID.xcodeproj
   ```
3. Run the project:
   - Click `run` or press `Cmd + R`.

## Contributing

Feedback and bug reports go to [Issues](https://github.com/Amys040207/Amys_FaceID/issues).

## Acknowledgements

- **[The Boring Notch](https://github.com/TheBoredTeam/boring.notch)** — for the notch window
physics.
- **[InsightFace](https://github.com/deepinsight/insightface)** — the ArcFace model doing the
recognition.
- **[Alcove](https://tryalcove.com)** — big design inspiration.

## License

[MIT](LICENSE) © Amys James. Full copyright notices are in [LICENSE](LICENSE).
