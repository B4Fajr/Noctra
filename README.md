# Noctra

Keep your MacBook awake on a timer, even with the lid closed. Control it from the menu bar or a paired iPhone.

[Download for Mac](https://github.com/B4Fajr/Noctra/releases/latest/download/Noctra.dmg) · [27-second demo (MP4)](https://github.com/B4Fajr/Noctra/releases/download/v1.0.0/Noctra-demo.mp4)

<p align="center">
  <img src="media/mac.jpg" width="24%" alt="MacBook and iPhone widget">
  <img src="media/timer.jpg" width="24%" alt="Adjust the timer">
  <img src="media/hotspot.jpg" width="24%" alt="Switch to Personal Hotspot">
  <img src="media/power.jpg" width="24%" alt="Enable Low Power Mode">
</p>

## Features

- Start, extend or stop a timer. Optionally start when you plug in.
- Dim the built-in display and keyboard, mute supported audio devices on lid close and restore them on open.
- Stop at 10% battery or serious thermal pressure.
- From a paired iPhone, adjust time, check battery, toggle Low Power Mode, switch networks or quit apps. Choose which apps stay open in **Cleanup Settings**.

## Install

Requires an Apple silicon Mac running macOS 26 or later.

1. Open **Noctra.dmg** and drag **Noctra** to **Applications**.
2. Open Noctra. The app is ad-hoc signed and unnotarized. If blocked, review **System Settings → Privacy & Security → Open Anyway**.
3. Click the eye in the menu bar, enter a duration such as `1h 30m` and press Return. Right-click for settings.

Wait for the ⚠︎ beside the timer to disappear before closing the lid. If it stays visible, right-click Noctra and choose **Authorize power access** if offered.

Keep your Mac ventilated. The timer can leave your desktop accessible.

## Permissions

| Access | Used for |
| --- | --- |
| Administrator approval | Change sleep and Low Power Mode settings until you quit. Skip for open-lid timers. |
| Accessibility or System & App Protection Override | Optional hotspot switching through the Wi-Fi menu. This grants broad control of your Mac. Keep Wi-Fi visible and use English menus. |
| Internet | Optional GitHub update checks and iPhone commands through your own relay. Mac timers work offline. |

## iPhone widget

The widget requires [Scriptable](https://apps.apple.com/app/id1405459188) and a [private relay](Source/Pairing.md). Your Mac must already be awake, online and running Noctra.

After pairing, run [Noctra.js](Noctra.js) once in Scriptable. Add a small Scriptable widget, select **Noctra** and set **When Interacting → Run Script**.
