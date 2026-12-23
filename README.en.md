<p align="center">
  <img src="docs/images/en-hero.webp" alt="Amys_FaceID" width="100%">
</p>

<p align="center">
  <img alt="macOS 15+" src="https://img.shields.io/badge/macOS-15%2B-1d2050?style=flat-square&logo=apple&logoColor=white">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-SwiftUI-f0703c?style=flat-square&logo=swift&logoColor=white">
  <img alt="MIT" src="https://img.shields.io/badge/license-MIT-8a5cf0?style=flat-square">
</p>

<p align="center"><a href="README.md">Tiếng Việt</a> · <b>English</b></p>

Unlock your Mac with its webcam: look at it, the mochi in the notch recognises you, and you're in. Your face data and password are encrypted and stay on your Mac.

> [!WARNING]
> **A convenience, not as secure as Apple's Face ID or Touch ID.** A webcam only sees a flat picture, so a video of you may get through. [Details](#security)

## 🌱 Meet the mochi

<table>
<tr>
<td width="25%" align="center" valign="top"><img src="docs/images/mochi-scan.webp" alt="Looking" width="150"><br><b>Looking</b><br>Its eyes follow you</td>
<td width="25%" align="center" valign="top"><img src="docs/images/mochi-ok.webp" alt="It's you!" width="150"><br><b>It's you!</b><br>Unlocks your Mac</td>
<td width="25%" align="center" valign="top"><img src="docs/images/mochi-no.webp" alt="Who's this?" width="150"><br><b>Who's this?</b><br>Shakes its head at strangers</td>
<td width="25%" align="center" valign="top"><img src="docs/images/mochi-wear.webp" alt="Still you" width="150"><br><b>Still you</b><br>Wears your glasses and mask</td>
</tr>
</table>

## 🚀 Getting started

<table>
<tr>
<td width="50%" valign="top"><img src="docs/images/en-step1.webp" alt="Pick a language"><br><b>1. Pick a language</b><br>Open the app and choose English or Tiếng Việt.</td>
<td width="50%" valign="top"><img src="docs/images/en-step2.webp" alt="Allow two permissions"><br><b>2. Allow two permissions</b><br>Camera to see you, Accessibility to type your password.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/images/en-step3.webp" alt="Scan your face"><br><b>3. Scan your face</b><br>Look at the camera and roll your head slowly once. Then enter your Mac password one time.</td>
<td width="50%" valign="top"><img src="docs/images/en-step4.webp" alt="Glasses or a mask"><br><b>4. Glasses or a mask</b><br>Scan again if you often wear them, or press Skip.</td>
</tr>
</table>

**Done!** Lock your Mac, look at it, and it opens. If it misses, hover over the notch to try again.

> [!TIP]
> If the menu bar mochi is **asleep**, the app is off. Click it and turn it on with Touch ID.

## ✨ What's inside

<p align="center"><img src="docs/images/en-settings.webp" alt="Settings" width="100%"></p>

<table>
<tr>
<td width="50%" valign="top"><img src="docs/images/en-faces.webp" alt="Several faces"><br><b>Several faces</b><br>Add your family, or scan again in glasses or a mask.</td>
<td width="50%" valign="top"><img src="docs/images/en-visitors.webp" alt="Visitors"><br><b>Visitors</b><br>Notes failed unlocks. Photos and email alerts are optional.</td>
</tr>
</table>

Turn these on or off in Settings:

| | |
|---|---|
| 🚶 **Locks when you leave** | Can't see you any more? It locks the Mac |
| 🔑 **macOS password dialogs** | Adds a button to use your face instead of typing |
| 🌙 **Dark rooms** | The screen's edges light up so the camera sees you |
| 📍 **Trusted places** | Only works at the places or Wi-Fi you choose |

No notch? It still works: the mochi shows up in a small pill.

## 📦 Install

<p align="center"><a href="https://github.com/Amys040207/Amys_FaceID/releases/latest"><img alt="Download Amys_FaceID" src="docs/images/en-download.webp" width="407"></a></p>

1. Get the `.dmg` from the [Releases page](https://github.com/Amys040207/Amys_FaceID/releases/latest), open it and drag **Amys_FaceID** to **Applications**.
2. Open the app. If macOS blocks it, go to **System Settings → Privacy & Security**, scroll down and press **Open Anyway**.
3. Follow the mochi 🌱

You need **macOS 15** or later, on Apple Silicon or an Intel Mac with a T2 chip.

<details>
<summary><b>Build it yourself</b></summary>
<br>

You need **Xcode 26** or later.

```bash
git clone https://github.com/Amys040207/Amys_FaceID.git
cd Amys_FaceID
open Amys_FaceID.xcodeproj
```

In Xcode, pick your team under **Signing & Capabilities**, then press **⌘R**.

</details>

macOS blocks the download at first because Apple hasn't notarized it (that takes a paid account). The app tells you when there's a new version, and one click on **Install Update** does the rest. From 1.5.1 or earlier, download it by hand one more time; macOS will ask for the Camera and Accessibility permissions again that once. Builds you make yourself don't update.

## Under the hood

<a id="security"></a>

<details>
<summary><b>🔒 How secure is it?</b></summary>
<br>

- Amys_FaceID defeats, with reasonable confidence, a printed photo and a photo on a phone screen (heavy liveness detection must be turned on)
- Amys_FaceID does not reliably defeat a video of you
- macOS has no API that lets a third-party app authorize a login, so Amys_FaceID unlocks by typing
your stored password on the lock screen

Amys_FaceID is a convenience feature, not a security upgrade. Only continue if you accept the tradeoff.

</details>

<details>
<summary><b>⚙️ How it works</b></summary>
<br>

1. Launch the app and follow the onboarding to enroll your face. Amys_FaceID guides you through capturing your face, with one slow roll of your head — no need to stop and hold each direction. It also tries to recognise you in glasses or a face mask from that one scan; if it often misses, scan again with them on, during setup or later from Settings → Face. With a mask there is nothing to roll: just look at the camera for a few seconds. Each frame becomes a 512-number *embedding* — a mathematical fingerprint — and the image is thrown away.
2. Enter your Mac password once, encrypted behind Touch ID.
3. When your Mac locks or wakes from sleep, the animation appears in the notch and starts searching for a face.
4. If it's you — and the liveness checks agree you're a real person — Amys_FaceID types the password and you're in.

</details>

<details>
<summary><b>📋 Every feature</b></summary>
<br>

| Feature | Description |
|---|---|
| **Face unlock** | Triggers on wake, on lock, or on pressing space at the lock screen. Pick any combination. |
| **Trusted places** | Only use Amys_FaceID at locations or on Wi-Fi networks you trust. Everywhere else it stays paused. |
| **Multiple identities** | Enroll several people, or several versions of yourself — with glasses, a beard, different lighting. Toggle any of them off without deleting. |
| **Lock when you leave** | Optional, off by default. After 1–10 minutes without mouse or keyboard use, takes a short look through the camera and locks the Mac if you're not there. The camera light turns on for each look. |
| **Visitors** | Notes when a face couldn't unlock your Mac. Photos are optional and off by default. Encrypted on this Mac and deleted after 30 days. Can also email each attempt from your own Gmail, iCloud or Yahoo mailbox to itself, with an app password; off until you set it up. |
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

</details>

<details>
<summary><b>🛡️ Privacy and technical details</b></summary>
<br>

### Face data

Amys_FaceID never stores camera images, with one exception you have to turn on yourself: small photos of failed unlock attempts (Settings → Visitors), encrypted like everything else and deleted after 30 days. Nothing is sent anywhere unless you set up email alerts there, which go from your own mailbox to itself. During enrollment, each captured face is converted into a **512-dimensional embedding** using an ArcFace-based Core ML model. The original frame is then discarded.

Embeddings are stored locally and encrypted with **AES-GCM**.

### Credentials

Your Mac password is stored as encrypted data and is never written to disk in plaintext. The encryption key is a **256-bit AES key stored in the macOS Keychain**, protected by `userPresence` — requiring Touch ID or your device password. The downloadable build has no Keychain entitlement, so there the key is sealed to a **Secure Enclave** key with the same requirement, in a file only your user can read.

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

</details>

---

**Feedback and bugs:** [Issues](https://github.com/Amys040207/Amys_FaceID/issues)<br>
**Thanks to:** [The Boring Notch](https://github.com/TheBoredTeam/boring.notch) (notch window physics) · [InsightFace](https://github.com/deepinsight/insightface) (the ArcFace model) · [Alcove](https://tryalcove.com) (design inspiration)<br>
**License:** [MIT](LICENSE) © Amys James, full copyright notices in [LICENSE](LICENSE)
