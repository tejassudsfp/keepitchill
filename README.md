<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Keep It Chill icon">
</p>

<h1 align="center">Keep It Chill</h1>

<p align="center">
  A lightweight menu bar app that keeps an eye on your Mac's health,<br>
  explains what's slowing it down, and helps you get disk space back.
</p>

<p align="center">
  <a href="https://github.com/tejassudsfp/keepitchill/releases/latest/download/KeepItChill.dmg"><img src="https://img.shields.io/badge/Download_for_macOS-0A7AE0?style=for-the-badge&logo=apple&logoColor=white" alt="Download for macOS"></a>
</p>

<p align="center">
  <a href="https://github.com/tejassudsfp/keepitchill/releases/latest"><img src="https://img.shields.io/github/v/release/tejassudsfp/keepitchill?style=flat-square&label=version&color=556074" alt="Latest version"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-556074?style=flat-square" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Apple_silicon_%2B_Intel-556074?style=flat-square" alt="Apple silicon and Intel">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-556074?style=flat-square" alt="MIT License"></a>
</p>

<br>

<p align="center">
  <img src="docs/hero.png" alt="Keep It Chill's Apps, Overview and Storage screens" width="100%">
</p>

## Why

Activity Monitor tells you everything and explains nothing. Keep It Chill turns the same numbers into a single health score, a short list of what needs attention, and a button to fix it. It lives in the menu bar, uses almost no CPU, and never deletes anything without asking.

## Features

<table>
  <tr>
    <td width="50%" valign="top">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/overview-dark.png">
        <img src="docs/overview-light.png" alt="Overview">
      </picture>
      <h3>Overview</h3>
      <p>A health score out of 100, live CPU, memory, disk and network trends, and battery and thermal status. Issues are listed in plain language, such as an app that has been maxing out the CPU for several minutes, each with a suggested fix. Click the score, any tile or any app to drill into the details.</p>
    </td>
    <td width="50%" valign="top">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/storage-dark.png">
        <img src="docs/storage-light.png" alt="Storage">
      </picture>
      <h3>Storage</h3>
      <p>Where your disk space went, the largest files and folders, and space you can reclaim: app caches, Xcode and Rust build output, old installers, <code>node_modules</code>, Docker's disk image and stale downloads.</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/apps-dark.png">
        <img src="docs/apps-light.png" alt="Apps">
      </picture>
      <h3>Apps</h3>
      <p>Every running app with its helper processes grouped together, ranked by CPU, memory, GPU, energy use in watts, or network traffic. Click one to see its processes and everything it is using, or quit it when it misbehaves.</p>
    </td>
    <td width="50%" valign="top">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/settings-dark.png">
        <img src="docs/settings-light.png" alt="Settings">
      </picture>
      <h3>Settings</h3>
      <p>Choose what the menu bar shows (an icon, live CPU, CPU and memory, or the score), how often it refreshes, when storage is rescanned, history, Apple Intelligence, update checks, notifications, and whether it opens at login.</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/history-dark.png">
        <img src="docs/history-light.png" alt="History">
      </picture>
      <h3>History</h3>
      <p>A week of your Mac's health, saved once a minute: the score, CPU, memory and GPU over time, the rough patches with what caused them, and which apps used the most CPU time, GPU time and memory.</p>
    </td>
    <td width="50%" valign="top">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/ask-dark.png">
        <img src="docs/ask-light.png" alt="Ask your Mac">
      </picture>
      <h3>Ask your Mac</h3>
      <p>Ask in plain English why your Mac is slow, what's draining the battery or what was busiest today. Apple Intelligence answers on your Mac from the numbers Keep It Chill measures. It can also explain any app or process.</p>
    </td>
  </tr>
</table>

<p align="center"><sub>Screenshots use sample data.</sub></p>

## Installation

1. Download the DMG from the [latest release](https://github.com/tejassudsfp/keepitchill/releases/latest).
2. Open it and drag **Keep It Chill** to Applications.
3. Launch it. The icon appears in the menu bar.

Or install it with [Homebrew](https://brew.sh):

```bash
brew tap tejassudsfp/tap
brew trust tejassudsfp/tap     # Homebrew 7 and later ask you to trust third-party taps
brew install --cask keepitchill
```

Requires macOS 14 or later, on Apple silicon or Intel. The app is signed with a Developer ID and notarized by Apple. To start it automatically, turn on **Open at login** in Settings.

## Details on tap

Every number on the Overview opens a page that explains it:

- **Health score:** each factor the score looks at and how many points it costs right now.
- **CPU and GPU:** usage history, every core, load averages in plain language, the busiest apps, and which apps are using the GPU.
- **Memory:** what the memory is made of, swap, pressure, and the apps using the most.
- **Disk:** free space, read and write activity, and which apps are doing the reading and writing.
- **Network:** live traffic, totals since startup, and the apps behind it.
- **Battery:** charge, power draw, health, cycles, heat, the apps using the most energy, and what is keeping your Mac awake (a forgotten `caffeinate`, an app holding the screen on), with a button to stop leftover ones.
- **Any app:** its CPU, memory, GPU, energy, network and disk use, and the last 24 hours. Every process it runs, with its command line and how long it has been running. Which app started it, so `node` shows up as started from your terminal or editor. The ports it listens on, and for Docker, each running container's CPU and memory with a button to stop it.

Command-line tools are credited to the app that started them. A terminal's page lists the servers and builds running from it, with their combined CPU and memory.

## Apple Intelligence

On Macs with Apple Intelligence (macOS 26 or later), Keep It Chill uses Apple's on-device model to:

- answer questions about your Mac from the Ask page (the Apple Intelligence button in the header)
- explain what an app or process is, and whether its usage looks normal
- sum up the last 24 hours or 7 days on the History page

The model only sees the numbers Keep It Chill has measured, and it is told to answer from them, not from guesses. It runs entirely on your Mac and nothing is sent anywhere. Answers are labelled, because a small model can still get things wrong, and it can't quit, stop or delete anything. It can be turned off in Settings. On older Macs and older versions of macOS, everything else works the same.

## Health score

The score starts at 100 and drops with sustained CPU load, a long queue of waiting work, memory pressure, swap use, low disk space and thermal throttling. The menu bar icon reflects it at a glance.

| Score | Status | Meaning |
| --- | --- | --- |
| 85–100 | Chill | Plenty of headroom. |
| 65–84 | Warm | Busy, but coping. |
| 40–64 | Toasty | Under strain. Check what needs attention. |
| 0–39 | On fire | Something is hogging the Mac. |

It also watches for:

- An app keeping the CPU busy for minutes rather than seconds
- More work queued than the CPU cores can run, which makes the pointer and typing stutter
- Memory pressure and swap, and which apps are responsible
- Thermal throttling
- Low battery, fast battery drain and battery health
- Low disk space
- Unusually heavy uploads
- Something keeping your Mac from sleeping for over an hour

Important issues can also send a notification, at most once an hour per issue.

## Privacy and safety

- **Nothing about you leaves your Mac.** No analytics or accounts. The only network request is the optional update check. It is off until you turn it on in Settings, and it asks GitHub for the newest release without sending anything about you or your Mac.
- **History stays local.** A summary per minute is kept in `~/Library/Application Support/KeepItChill/History` for 7 days, then deleted. It can be turned off or cleared in Settings.
- **Apple Intelligence stays on device.** Questions and the data used to answer them never leave your Mac. Command lines shown to the model or on screen have values that look like passwords or tokens masked.
- **Nothing is deleted without asking.** Every cleanup asks for confirmation and moves files to the Trash, where they can be restored. Emptying the Trash asks too.
- **Safe items are safe.** Items marked Safe are caches and build output that apps recreate on their own. macOS's own `com.apple.*` caches are never touched.
- **Quitting is gentle.** Apps get a normal quit, so they can ask you to save. Force quit is in the context menu behind a confirmation, and system processes can't be quit. Stopping a container or a sleep blocker asks first, and only your own command-line tools can be stopped.

<details>
<summary><b>Resource usage</b></summary>
<br>

- System counters are sampled every 2 seconds, or every 3 seconds or more while the window is closed. Timers allow macOS to batch wake-ups.
- The process list refreshes every 10 seconds in the background, and about every 2 seconds while the window is open.
- Per-app network usage, listening ports and Docker containers are checked only while the window is open.
- History adds about 1 KB to a file each minute, so a week takes under 10 MB.
- Apple Intelligence runs only when you ask a question, tap Explain, or open History.
- Scheduled storage scans run at background priority, and only when the Mac is idle, cool and not low on battery.
- Sizes are physical: hard links and data shared between APFS clones are counted once.

</details>

<details>
<summary><b>Permissions</b></summary>
<br>

| Permission | Used for |
| --- | --- |
| Desktop, Documents and Downloads | Finding large files during a storage scan. If denied, these folders are skipped. |
| Notifications | Alerts about issues. Can be turned off in Settings. |
| Control Finder | Emptying the Trash. |

The storage scan skips privacy-protected locations such as Mail, Messages, Safari, app containers, cloud storage folders and the Photos library.

</details>

<details>
<summary><b>Command line</b></summary>
<br>

The app binary doubles as a command line health check:

```bash
"/Applications/Keep It Chill.app/Contents/MacOS/KeepItChill" --report          # system health, sleep blockers, ports, Docker
"/Applications/Keep It Chill.app/Contents/MacOS/KeepItChill" --report --scan   # plus a storage scan
```

</details>

## Building from source

Requires the Xcode Command Line Tools (`xcode-select --install`). Full Xcode isn't needed.

```bash
git clone https://github.com/tejassudsfp/keepitchill.git
cd keepitchill
./scripts/build.sh --install      # builds, signs locally and installs to ~/Applications
```

Useful while developing:

```bash
swift build                                  # debug build
.build/debug/KeepItChill --report            # print a health report
.build/debug/KeepItChill --snapshot DIR      # render every screen with live data
.build/debug/KeepItChill --demo-shots DIR    # render the README images from sample data
./scripts/release.sh                         # build a signed, notarized DMG (needs a Developer ID)
```

```
Sources/KeepItChill/
  App/           App entry point, state, sampling loop, diagnostics
  Metrics/       CPU, memory, disk, network, GPU, power, process, port, sleep and Docker sampling
  History/       Per-minute history on disk and the summaries built from it
  Intelligence/  Apple Intelligence: the facts it's given and its instructions
  Storage/       Home folder scanner and storage report
  Insights/      Health score, alert rules and notifications
  UI/            SwiftUI views and the design system (UI/DesignSystem.swift)
```

The app uses only Apple frameworks and has no third-party dependencies. FoundationModels is weak-linked, so the same build runs on macOS 14 and 15 without Apple Intelligence. Issues and pull requests are welcome. Please keep it light, route every cleanup through a confirmation and the Trash, and build UI from the components in `UI/DesignSystem.swift`.

## License

Released under the [MIT License](LICENSE). © 2026 Tejas Parthasarathi Sudarshan.
