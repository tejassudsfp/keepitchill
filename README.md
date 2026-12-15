# Keep It Chill

A native macOS menu bar app that monitors your Mac's health, explains problems in plain language, and helps you reclaim disk space.

![Keep It Chill](docs/hero.png)

## Features

- **Overview.** A health score from 0 to 100, live CPU, memory, disk and network usage, battery and thermal state, and a short list of issues that need attention, each with a suggested fix.
- **Apps.** Running apps with their helper processes grouped together, ranked by CPU, memory, energy (watts) or network usage.
- **Storage.** Disk usage by category, the largest files and folders, and reclaimable space such as caches, build artifacts, old installers, `node_modules` and Docker's disk image.
- **Alerts.** Notifications for sustained high CPU use, system overload, memory pressure, thermal throttling, low battery and low disk space.

| Overview | Apps | Storage | Settings |
| --- | --- | --- | --- |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/overview-dark.png"><img src="docs/overview-light.png" alt="Overview"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/apps-dark.png"><img src="docs/apps-light.png" alt="Apps"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/storage-dark.png"><img src="docs/storage-light.png" alt="Storage"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/settings-dark.png"><img src="docs/settings-light.png" alt="Settings"></picture> |

Screenshots use sample data.

## Installation

Requires macOS 14 or later, on Apple silicon or Intel.

1. Download `KeepItChill-<version>.dmg` from the [latest release](https://github.com/tejassudsfp/keepitchill/releases/latest).
2. Open it and drag **Keep It Chill** to Applications.
3. Launch it. The icon appears in the menu bar.

The app is signed with a Developer ID and notarized by Apple. To start it automatically, enable **Open at login** in Settings.

To run a one-off health check from the terminal:

```bash
"/Applications/Keep It Chill.app/Contents/MacOS/KeepItChill" --report
```

Add `--scan` to include a storage scan.

### Building from source

Requires the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/tejassudsfp/keepitchill.git
cd keepitchill
./scripts/build.sh --install
```

This builds the app, signs it locally and installs it to `~/Applications/KeepItChill.app`.

## Health score

The score starts at 100 and drops with sustained CPU load, a long run queue, memory pressure, swap use, low free disk space and thermal throttling.

| Score | Status |
| --- | --- |
| 85–100 | Chill |
| 65–84 | Warm |
| 40–64 | Toasty |
| 0–39 | On fire |

The menu bar icon reflects the current status. It can also show live CPU, CPU and memory, or the score.

## Safety

- Every cleanup asks for confirmation and moves files to the Trash, so they can be restored. Emptying the Trash also asks first.
- Items marked **Safe** are caches and build data that apps regenerate. macOS system caches (`com.apple.*`) are never touched.
- Quitting an app is a normal quit. Force quit is available from the context menu and asks for confirmation. System processes cannot be quit.
- The app makes no network requests and collects no data.

## Resource usage

- System counters are sampled every 2 seconds, or every 3 seconds or more while the window is closed.
- The process list refreshes every 10 seconds in the background and about every 2 seconds while the window is open.
- Per-app network usage is measured only while the window is open.
- Scheduled storage scans run at background priority, only when the Mac is idle, cool and not low on battery.
- Sizes are physical: hard links and data shared between APFS clones are counted once.

## Permissions

| Permission | Used for |
| --- | --- |
| Desktop, Documents and Downloads | Finding large files during a storage scan. If denied, these folders are skipped. |
| Notifications | Alerts about issues. Can be turned off in Settings. |
| Control Finder | Emptying the Trash. |

The storage scan skips privacy-protected locations such as Mail, Messages, Safari, app containers, cloud storage folders and the Photos library.

Because the app is ad-hoc signed when built locally, macOS may ask for folder access again after a rebuild.

## Development

```bash
swift build                                  # debug build
.build/debug/KeepItChill --report            # print a health report
.build/debug/KeepItChill --snapshot DIR      # render every screen with live data
.build/debug/KeepItChill --demo-shots DIR    # render the README images from sample data
./scripts/release.sh                         # build a signed, notarized DMG (needs a Developer ID)
```

Project layout:

```
Sources/KeepItChill/
  App/        App entry point, state, sampling loop, diagnostics
  Metrics/    CPU, memory, disk, network, GPU, power and process sampling
  Storage/    Home folder scanner and storage report
  Insights/   Health score, alert rules and notifications
  UI/         SwiftUI views and the design system (UI/DesignSystem.swift)
```

The app uses only Apple frameworks and has no third-party dependencies.

Contributions are welcome. Please open an issue or pull request.

## License

MIT. See [LICENSE](LICENSE).
