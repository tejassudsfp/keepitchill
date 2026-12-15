<p align="center">
  <img src="docs/hero.png" alt="Keep It Chill: a vibe check for your Mac, right in the menu bar" width="100%">
</p>

<h1 align="center">Keep It Chill ❄️</h1>

<p align="center">
  <b>A vibe check for your Mac, right in the menu bar.</b><br>
  Live vitals, plain-English fixes, and a storage scan that finds the gigabytes hiding in plain sight.
</p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-0A7AE0?logo=apple&logoColor=white">
  <img alt="100% Swift" src="https://img.shields.io/badge/100%25-Swift-F05138?logo=swift&logoColor=white">
  <img alt="Zero dependencies" src="https://img.shields.io/badge/dependencies-zero-0B9E76">
  <img alt="No tracking" src="https://img.shields.io/badge/tracking-none-7357F6">
  <img alt="MIT License" src="https://img.shields.io/badge/license-MIT-556074">
</p>

---

Fans roaring? Pointer stuttering? Disk mysteriously full? Activity Monitor gives you a wall of numbers. **Keep It Chill tells you what's going on, who's to blame, and hands you a button to fix it.**

It's a tiny native app that lives in your menu bar, sips resources, and never deletes anything without asking.

## ✨ What's inside

<table>
  <tr>
    <td width="50%" valign="top">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/overview-dark.png">
        <img src="docs/overview-light.png" alt="Overview: chill score, live vitals and what needs attention">
      </picture>
      <h3>🌡️ Overview</h3>
      A <b>chill score</b> out of 100, then CPU, memory, disk and network with live trends. Below that, a short <b>Needs attention</b> list in plain English (“node is working hard: 132% CPU for 7 min”), each with a one-click fix.
    </td>
    <td width="50%" valign="top">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/storage-dark.png">
        <img src="docs/storage-light.png" alt="Storage: free space, what can be freed and quick wins">
      </picture>
      <h3>🧹 Storage</h3>
      Where your space actually went, how much you can <b>free</b>, and <b>quick wins</b>: caches, Xcode build data, old installers, <code>node_modules</code>, Rust <code>target/</code> folders, Docker's disk image, stale downloads, plus your biggest files.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/apps-dark.png">
        <img src="docs/apps-light.png" alt="Apps: every running app ranked by CPU, memory, energy or network">
      </picture>
      <h3>📊 Apps</h3>
      Everything that's running, with helpers rolled into their app (Safari's 14 processes show as one <b>Safari ×14</b>). Rank by CPU, memory, <b>energy in watts</b> or <b>network per app</b>. Hover to quit.
    </td>
    <td width="50%" valign="top">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/settings-dark.png">
        <img src="docs/settings-light.png" alt="Settings">
      </picture>
      <h3>⚙️ Settings</h3>
      Choose what the menu bar shows (icon, live CPU, CPU + RAM or the score), how often it refreshes, automatic rescans, notifications and open at login. It even shows its own CPU and memory use.
    </td>
  </tr>
</table>

<sub>Screenshots use made-up demo data. Your Mac's numbers will be its own.</sub>

## 🧊 The chill score

One number for how your Mac is doing. It drops when the CPU is pinned, memory is under pressure, swap piles up, too much work is queued, the disk is nearly full or macOS starts managing heat.

| Score | Mood | What it means |
| :---: | --- | --- |
| 85–100 | ❄️ **Chill** | All good. Carry on. |
| 65–84 | 🙂 **Warm** | Busy, but coping fine. |
| 40–64 | 🥵 **Toasty** | Working hard. Check *Needs attention*. |
| 0–39 | 🔥 **On fire** | Something is hogging your Mac. Time to act. |

The menu bar icon changes with the score, so you can tell at a glance without opening anything.

### Things it notices for you

- 🔥 An app pinning the CPU for minutes, not just a two-second blip
- 🚦 **Overload**: far more work queued than your cores can run (that's what makes the pointer stutter)
- 🧠 Memory pressure and swap, naming the apps responsible
- 🌡️ Heat: when macOS starts throttling to cool down
- 🔋 Low battery, fast battery drain, and battery health
- 💾 Low disk space, and easy space to win back
- 📤 Something quietly uploading a lot

Important ones can also send a notification, at most once an hour per issue.

## 🚀 Install

You need macOS 14 or later and the Xcode Command Line Tools (`xcode-select --install`). Full Xcode isn't required.

```bash
git clone https://github.com/tejassudsfp/keepitchill.git
cd keepitchill
./scripts/build.sh --install
```

That builds the app, signs it locally, copies it to `~/Applications` and launches it. Look for the ❄️ in your menu bar, then turn on **Settings › Open at login** to keep it around.

Prefer the terminal? `~/Applications/KeepItChill.app/Contents/MacOS/KeepItChill --report` prints a one-off health check (add `--scan` to include storage).

## 🛟 Safety first

- **Nothing is deleted without asking.** Every cleanup shows a confirmation, and files go to the **Trash**, so you can put them back. Only *Empty Trash* is permanent, and it asks too.
- **“Safe”** items (caches, logs, build data) are things apps recreate on their own. macOS's own `com.apple.*` caches are never touched.
- Quitting an app is a normal quit, so it can ask you to save. Force quit hides in the right-click menu, behind a red confirmation. System processes can't be quit from here.
- **Everything stays on your Mac.** No network calls, no analytics, no accounts.

## 🪶 Featherweight

A monitor that slows your Mac down would defeat the point.

- Cheap kernel counters every 2 s, or every 3 s+ while the window is closed. Timers have tolerance so macOS can batch wake-ups.
- The full process list refreshes every 10 s in the background and every ~2 s only while you're looking.
- Per-app network use is measured **only while the window is open**.
- Storage scans run when you click **Scan now**. After that they rerun on a schedule (daily by default) at background priority, and **only** when your Mac is idle, cool and not low on battery.
- Sizes are **physical**: hard links and data shared between APFS clones count once, so the numbers add up to what's really on disk.

## 🔐 Permissions you might see

| Prompt | Why |
| --- | --- |
| Desktop / Documents / Downloads | The storage scan looks for big files there. Say no and those folders are skipped. |
| Notifications | Heads-ups for real problems. Turn them off in Settings anytime. |
| “Control Finder” | Only when you click *Empty Trash*. |

The scan skips privacy-protected data (Mail, Messages, Safari, app containers, cloud folders, Photos library), so it won't set off a string of surprise prompts.

> Built locally, the app is ad-hoc signed, so macOS may ask for folder access again after a rebuild. That's normal.

## 🛠️ How it works

```
Sources/KeepItChill/
  App/        Menu bar app, state and sampling loop, diagnostics and demo mode
  Metrics/    CPU (host_processor_info), memory (host_statistics64, swap, memorystatus),
              disk (volume capacity + IOBlockStorageDriver), network (NET_RT_IFLIST2),
              GPU (IOAccelerator), power (IOPowerSources + AppleSmartBattery),
              processes (ps + proc_pid_rusage: footprint and energy), nettop
  Storage/    Single-pass home folder scanner with hard-link and APFS-clone aware sizing
  Insights/   Rule engine (sustained conditions, not spikes), chill score, notifications
  UI/         SwiftUI views built from one design system (UI/DesignSystem.swift)
```

Pure Swift and SwiftUI on Apple frameworks only, with no third-party dependencies. The storage report is cached at `~/Library/Application Support/KeepItChill/storage-report.json`.

## 🤝 Contributing

Issues and pull requests are welcome!

```bash
swift build                                  # debug build
.build/debug/KeepItChill --report            # one-off health check in the terminal
.build/debug/KeepItChill --snapshot DIR      # render every screen with live data (light + dark)
.build/debug/KeepItChill --demo-shots DIR    # regenerate the README artwork from demo data
./scripts/build.sh --install                 # build the app bundle and install it
```

A few house rules: keep it light (it runs all day), route every cleanup through a confirmation and the Trash, and build UI from the tokens and components in `UI/DesignSystem.swift`.

## 📄 License

[MIT](LICENSE) © 2026 [Tejas Parthasarathi Sudarshan](https://tejassuds.com)

<p align="center"><sub>Made with ❄️ for Macs that deserve to stay cool.</sub></p>
