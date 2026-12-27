# PrintTender

A local-first maintenance tracker for 3D printers. Runs as a **native macOS desktop
app**, a **Windows desktop app** and an **Android app** from a single Flutter
codebase. All data lives in a
SQLite database on the device — no account, no server, and it works fully offline.
The only network use is an optional update check and, if you connect a printer,
read-only requests to that printer on your own network. Both can be left alone.

## Download

[![Latest release](https://img.shields.io/github/v/release/frankt2012/PrintTender?label=latest%20release&sort=semver)](https://github.com/frankt2012/PrintTender/releases/latest)
[![Website](https://img.shields.io/badge/website-frankt2012.github.io%2FPrintTender-blue)](https://frankt2012.github.io/PrintTender/)

Installers are attached to the [latest release](https://github.com/frankt2012/PrintTender/releases/latest):

| Platform | File | Requirements |
|---|---|---|
| macOS | `PrintTender-<version>.dmg` | macOS 12 or later, Apple Silicon or Intel |
| Android | `PrintTender-<version>.apk` | Android 7.0 or later, arm64-v8a / armeabi-v7a / x86_64 |
| Windows | `PrintTender-<version>-setup.exe` | 64-bit Windows 10 or later |

On macOS, Homebrew can install it (and keep it in `/Applications` like any cask):

```bash
brew tap frankt2012/printtender
brew trust frankt2012/printtender    # third-party taps are untrusted by default
brew install --cask printtender
```

### macOS: the first launch needs one extra step

The app is not notarized — there is no Apple Developer ID behind it — so macOS
quarantines anything downloaded and refuses to open it the first time. Either:

1. Open the DMG, drag **PrintTender** onto **Applications**, then **right-click the
   app in Finder and choose Open**, and confirm with **Open**. Once is enough;
   after that it launches normally.
2. Or clear the quarantine flag from Terminal, then open it as usual:

```bash
xattr -dr com.apple.quarantine /Applications/PrintTender.app
```

Only a paid Apple Developer account, with Developer ID signing plus notarization,
makes the app install without that step.

### Android: allow the install

The APK is signed with its own release key rather than the public Android debug key,
so later versions install over it as updates. Android still asks you to allow
installing from unknown apps the first time, and Play Protect may flag an app it
does not recognise.

### Windows: SmartScreen warns once

The installer is not code-signed (there is no Windows code-signing certificate
behind it), so SmartScreen says **"Windows protected your PC"**: choose **More
info → Run anyway**. It installs per user under
`%LocalAppData%\Programs\PrintTender` without an administrator prompt, adds a
Start-menu shortcut and an optional desktop icon, and registers an uninstaller in
*Apps & features*. Your data in `%AppData%\Frank Triolo\PrintTender` is left alone
when you uninstall.

## What it does

- **Printer inventory** — name, manufacturer, model, serial number, purchase date,
  notes, a running total print-hours odometer, and the build plate it is set up
  with.
- **Per-nozzle tracking** — every printer holds one or more nozzles, each with its
  own label, type, size and print-hour odometer. On a multi-toolhead machine a
  schedule can belong to the whole printer or to one nozzle, and nozzle jobs wear
  against that nozzle's own hours.
- **Maintenance library** — 58 reusable task definitions (nozzle, belts, lead
  screws, linear rods, carbon rods, fans, PTFE tube, wiring, lubes, filters,
  resin-specific jobs, …) in nine categories, seeded on first run and fully
  editable — from the library, or straight from the assign sheet. The eight
  essentials are ticked as defaults.
- **Per-printer schedules** — assign any library task to a printer and give it a
  trigger of *every N print hours*, *every N months*, or both. Mark one done from
  its card menu, or several at once with **Select** on the schedule tab.
- **Printer sync (Moonraker)** — connect a Klipper printer on the same network and
  PrintTender reads its total print time and recent jobs: the odometer moves
  forward to match, and the last fifty prints are listed with their duration and
  filament. Syncs when the app opens and on demand; if tasks were marked done
  before the first sync found the real odometer, it offers to move their hour
  baselines up. A factory reset cannot overwrite older mirrored prints when
  Moonraker reuses job ids. See [Printer sync](#printer-sync).
- **Snooze** — push a single schedule back a day, three days, a week or a month
  without touching its interval. A snoozed job leaves the dashboard and the
  digest alone until the date passes.
- **Reminders** — every schedule is graded **OK → Due soon (85% consumed) →
  Overdue**, and the dashboard surfaces everything that needs attention across the
  whole workshop, most urgent first. A local notification summarises the same list
  at a time you choose (09:00 by default), and stays silent when nothing is due.
- **Maintenance log** — record what you did, when, at what print-hour reading, what
  parts you used, what it cost, and any notes — on the machine or on one of its
  nozzles. Completing a scheduled task resets its timer automatically.
- **History & costs** — per-printer history plus a running total of parts spend.
- **A spare-parts shelf** — nozzles, PTFE, filters and lubricant with a quantity, a
  reorder level, unit cost, supplier and location. Anything at or below its level is
  flagged on the shelf and summarised on the dashboard, and a part can be used or
  restocked from its menu.
- **Stock follows the work** — when you log a job you can take a part from the shelf
  and say how many; the entry records it and the count drops by that amount.
- **CSV exports** — the maintenance history and the inventory as spreadsheet-ready
  CSV, through the same save panel or share sheet as backups.
- **Backup** — export the whole database to a JSON file through the system share
  sheet (Save to Files, Drive, email, …) and restore it from a file picker.
- **A Mac app rather than a phone app stretched** — on macOS the dashboard is a
  source list of printers beside a content well, the menus are in the menu bar
  with keyboard shortcuts, the add/edit/picker flows are sheets, and the window
  has a unified title bar. See [The macOS app](#the-macos-app).
- **A tablet layout on Android** — from 600 dp on the shorter side the phone
  screens give way to a printer list beside the content: a printer opens in the
  pane instead of a new screen, and the year board fits. Settings can force the
  layout on or off for testing.
- **An Android home-screen widget** — pin PrintTender to the launcher for the
  workshop's overdue and due-soon counts and the most urgent tasks. It resizes
  from a compact summary to a taller list, follows the system light/dark
  appearance, and opens the app on tap. Its snapshot is refreshed whenever the
  app's data changes.
- **Year board** — a calendar grid of the year's maintenance, on the desktop
  targets and on Android tablets, showing what was logged when and what the
  schedules have coming.
- **Update checks** — Settings shows the installed version and can ask GitHub for
  a newer release, automatically (at most once a day) or on demand. On Android it
  downloads the APK and opens the system installer, which always asks for
  confirmation; on macOS it downloads the DMG and mounts it, ready to drag onto
  Applications.

## Screenshots

Taken in both appearances, with a demo workshop rather than real data. The desktop
build restyles Material to look like AppKit; on a phone it keeps the stock Material
look.

| Dark | Light |
|---|---|
| ![Dashboard in dark mode: four printers, five tasks overdue, $85.20 parts spend](docs/screenshots/macos-dashboard-dark.png) | ![The same dashboard in light mode](docs/screenshots/macos-dashboard-light.png) |
| ![The Voron 2.4 350's schedule pane in dark mode](docs/screenshots/macos-printer-dark.png) | ![The same schedule pane in light mode](docs/screenshots/macos-printer-light.png) |
| ![The maintenance library sheet in dark mode](docs/screenshots/macos-library-dark.png) | ![The maintenance library sheet in light mode](docs/screenshots/macos-library-light.png) |

History keeps what each job cost, per printer:

![Per-printer history listing parts used and cost per job](docs/screenshots/macos-history-dark.png)

Logging a job, from a printer's pane or straight off the dashboard:

![The log-entry sheet with a job title typed in](docs/screenshots/macos-log-entry-dark.png)

The year board, desktop only:

![The year board: a twelve-month strip above every schedule's due date](docs/screenshots/macos-year-board-dark.png)

The same workshop on a phone:

| Dark | Light |
|---|---|
| ![The Android dashboard in dark mode](docs/screenshots/android-dashboard-dark.png) | ![The Android dashboard in light mode](docs/screenshots/android-dashboard-light.png) |

## Requirements

Any recent Flutter 3.x will do; these are the versions this was built and
tested against, and the paths they live at here.

| Tool | Version | Location |
|---|---|---|
| Flutter | 3.47.7 | `/opt/homebrew/share/flutter` |
| Dart | 3.13.5 | bundled with Flutter |
| OpenJDK | 21.0.12.1 | `/opt/homebrew/opt/openjdk@21` |
| Android SDK | platform 36, build-tools 36.0.0 | `/opt/homebrew/share/android-commandlinetools` |
| CocoaPods | 1.17.0 | `/opt/homebrew/bin/pod` |
| Visual Studio | Build Tools 2022, C++ workload + ATL | C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools (Windows) |
| Inno Setup | 7.1.1 | C:\Program Files\Inno Setup 7 (Windows) |

`flutter doctor` reports the Android toolchain as fully green. The macOS desktop
target additionally needs **full Xcode** (the Command Line Tools alone are not
enough) — see below. The Windows target needs Visual Studio Build Tools with the
**Desktop development with C++** workload (and its **ATL** component, which
`flutter_local_notifications_windows` includes) plus Inno Setup to build the
installer.

## Running

The Android toolchain needs `JAVA_HOME` and the SDK path exported:

```bash
export JAVA_HOME=/opt/homebrew/opt/openjdk@21
export ANDROID_HOME=/opt/homebrew/share/android-commandlinetools
export ANDROID_SDK_ROOT=$ANDROID_HOME
export PATH="$JAVA_HOME/bin:$PATH"
```

### Android

```bash
flutter devices                 # find your phone / emulator id
flutter run -d <device-id>      # debug run on a connected device
flutter build apk --release     # build an installable APK
```

The APK lands at `build/app/outputs/flutter-apk/app-release.apk`. Copy it to the
phone and install (enable "install unknown apps" for the file manager).

#### Signing

Release APKs are signed with a private keystore that is deliberately kept out of
this repository. Gradle reads `android/key.properties` (git-ignored) for its path
and passwords, and falls back to the debug key when that file is missing, so a
fresh clone still builds. On a new machine:

```bash
keytool -genkeypair -v -keystore ~/keystores/printtender-release.jks \
  -storetype JKS -alias printtender -keyalg RSA -keysize 2048 -validity 10000 \
  -dname "CN=Your Name, O=PrintTender, C=US"
```

```properties
# android/key.properties — never committed
storePassword=…
keyPassword=…
keyAlias=printtender
storeFile=/Users/you/keystores/printtender-release.jks
```

Back the keystore up somewhere safe. Without it you cannot sign an update that
installs over copies already out there — Android refuses an upgrade whose signature
changed. That fallback is silent: `apksigner verify --print-certs` is worth running
on anything handed to a phone, especially a build from a fresh clone or a git
worktree, which does not carry `android/key.properties`.

Continuous integration reads the same values from the
`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and
`ANDROID_KEY_PASSWORD` repository secrets.

### macOS desktop

Requires full Xcode installed and selected:

```bash
sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
sudo xcodebuild -runFirstLaunch

flutter run -d macos
flutter build macos --release
```

The built app appears under `build/macos/Build/Products/Release/PrintTender.app`.

#### Universal builds, and a second Mac

Release builds are universal: `lipo -archs Contents/MacOS/PrintTender` reports
`x86_64 arm64`, and every Mach-O in the bundle carries both. The same `.app`
therefore runs on Apple Silicon and Intel Macs alike, requiring only macOS 12
(`LSMinimumSystemVersion` = 12.0).

Flutter controls this with `enable-macos-arm64-only`, false today but documented
as flipping to true in a future release before Intel support is discontinued. It
is pinned explicitly on this machine so an upgrade cannot silently drop it:

```bash
flutter config --no-enable-macos-arm64-only
```

Transferring the app to a second Mac trips Gatekeeper. There is no Developer ID
identity here — the only codesigning identity on this machine is a self-signed
certificate named `PrintTender Local Signer` — so AirDrop, Mail or a browser
download stamps on `com.apple.quarantine` and macOS refuses to open it. Locally
built it carries no quarantine and opens normally. To run it elsewhere:

```bash
# simplest: right-click the app in Finder and choose Open, once
xattr -dr com.apple.quarantine /Applications/PrintTender.app   # or strip it wholesale
```

#### Why the built app is re-signed

`flutter build macos --release` signs the bundle ad-hoc, and an ad-hoc signature
is regenerated on every build. macOS keys code-identity state to the signature —
the notification permission, and access to protected files inside the sandbox
container — so a rebuild would leave the app looking like a different app, back
at a fresh notification prompt. Builds here are therefore re-signed with the
self-signed identity, which does not change between builds: nested frameworks
first, then the app with its Release entitlements, and no injected
`get-task-allow`:

```bash
id="PrintTender Local Signer"
app=/Applications/PrintTender.app

for fw in "$app"/Contents/Frameworks/*.framework; do
  codesign --force --timestamp=none --sign "$id" "$fw"
done

codesign --force --timestamp=none --sign "$id" \
  --entitlements macos/Runner/Release.entitlements "$app"

codesign --verify --deep --strict "$app"   # -> valid on disk
```

To do the same on another Mac, create a self-signed certificate of type **Code
Signing** in Keychain Access → Certificate Assistant, then use its name. It only
grants a stable local identity; it is trusted nowhere else. Without an Apple
Developer membership there is no Developer ID signing and no notarization, which
is the expected state of a personal app.

### Windows desktop

The project is developed on Windows 11 (ARM64, x64 binaries running under Prism;
`flutter build windows` produces `build\windows\x64\runner\Release\PrintTender.exe`):

```powershell
flutter pub get
flutter build windows --release
```

SQLite needs no extra package: `sqlite3` 3.x bundles its native library through
Dart build hooks, so `sqlite3.dll` lands beside the executable. To build the
installer with Inno Setup:

```powershell
& "C:\Program Files\Inno Setup 7\ISCC.exe" /DMyAppVersion=1.8.0 windows\installer\printtender.iss
# -> dist\PrintTender-1.8.0-setup.exe
```

The daily digest uses `flutter_local_notifications`' Windows backend (initialised
in `lib/services/notifications.dart`); scheduled toasts for an unpackaged app are
best-effort. The update prompt on Windows opens the release page rather than
downloading anything, since the app cannot replace its own installation.

## Releases

Pushing a tag publishes installers. The [release workflow](.github/workflows/release.yml)
builds the signed APK on Linux and the DMG on a macOS runner, then attaches both to a
GitHub Release named after the tag. Each release's notes are written from
[`CHANGELOG.md`](CHANGELOG.md) — the entry for the version must exist before the tag is
pushed — together with the install steps and the SHA-256 checksums. Versions in the
file names come from `pubspec.yaml`, so bump `version:` before tagging:

```bash
git tag v1.0.1 && git push origin v1.0.1
```

Running the workflow by hand (Actions → Release → Run workflow) builds the same two
artifacts without publishing anything, which is a way to test the pipeline. The DMG it
produces is signed ad-hoc; the re-signing described above is a per-machine convenience.

To do it locally instead:

```bash
flutter build apk --release

mkdir -p /tmp/stage
ditto build/macos/Build/Products/Release/PrintTender.app /tmp/stage/PrintTender.app
ln -s /Applications /tmp/stage/Applications
hdiutil create -volname PrintTender -srcfolder /tmp/stage -ov -format UDZO \
  PrintTender-1.0.1.dmg

gh release create v1.0.1 --title "PrintTender 1.0.1" PrintTender-1.0.1.dmg \
  build/app/outputs/flutter-apk/app-release.apk
```

## Printer sync

PrintTender can read from a printer that runs Moonraker (Klipper), such as the
Creality K2 Plus, so the odometer and the recent job list look after themselves.

1. Open a printer → **Prints** → **Connect**, and type its address
   (`192.168.1.50`, or the Fluidd URL). Port 7125 is tried first, then 4408, where
   Fluidd's nginx proxies Moonraker. **Test connection** shows the hostname and
   Klipper version before anything is saved. If Moonraker asks for a login
   (`force_logins`, or this device is outside its `trusted_clients`), paste its
   API key into the optional field; it is sent as `X-Api-Key` and never put in the
   URL.
2. Once connected it syncs whenever the app opens and whenever you press
   **Sync now**. A printer that is off, asleep or on another network is skipped
   quietly; nothing waits on it.
3. The odometer follows Moonraker's `total_print_time`, but only upwards. That
   total is the sum of the jobs the printer still remembers — clearing its history
   would otherwise make the machine look younger than it is.
4. If hour-based tasks were marked done at a lower reading than the printer's own
   total (for example, before the first sync raised the app from 0 h to its real
   hours), the sync offers to move those tasks' last-done hours up to the current
   total so their timers start fresh. Dates and intervals stay as they are, and
   the offer is made once per printer.
5. The Prints tab lists the fifty most recent jobs with duration and filament, and
   keeps them across restarts. **Disconnect** removes the mirrored jobs and the
   link; maintenance history and the odometer stay.
6. Factory resetting the printer (or clearing Moonraker's history) restarts job
   ids at `000001`. When an incoming job reuses an id but its start/end time or
   filename shows it is a different print, the stored older row is moved to an
   archived id and the new print is added under its natural id, so neither print
   is lost. The odometer remains at its high-water mark.

Only read-only endpoints are used: `/server/info`, `/server/history/totals`,
`/server/history/list` and `/printer/info`. Nothing is sent to the printer.

A printer whose Moonraker is behind a login answers HTTP 401: PrintTender says
which of the two things is wrong — no key yet, or a key the printer refused —
rather than reporting a generic failure. The key is stored in the database like
any other setting, which means it also travels in an exported backup; keep that
file somewhere you would keep a password.

## Tests

```bash
flutter analyze     # static analysis, currently clean
flutter test        # 180 tests, all passing
```

Coverage:

- `test/due_status_test.dart` — the OK / due-soon / overdue decision logic, including
  calendar-vs-hour triggers, the months maths (end-of-month clamping, leap years,
  and month spans of 91–92 days), disabled tasks, never-performed tasks, tasks
  measured against a nozzle's own odometer, and snoozes that are still running or
  have passed.
- `test/database_test.dart` — runs the real SQLite schema end to end: library
  seeding, printer setup fields, months round-trips, joins, cascade deletes, cost
  totals, archive filtering, and clearing optional fields. Including the one that
  matters for nozzles: deleting one drops its schedules, keeps its logs, and
  leaves the log's nozzle link null.
- `test/migration_test.dart` — builds a version-1 database by hand and opens it with
  the current code, proving the upgrade renames the original seeds in place (keeping
  their schedules), tops the library up to the full set, and gives each printer the
  single nozzle its old columns described.
- `test/backup_test.dart` — snapshot / encode / decode / restore, including
  replacing a non-empty database, refusing foreign files, rejecting documents
  from a newer format version, nozzle round trips, a format-1 backup growing
  one nozzle per printer, print jobs surviving a round trip, and a format-2
  backup restoring without them.
- `test/moonraker_test.dart` — the address parser (bare host, explicit port,
  https, sub-path, nonsense) and the client against a loopback Moonraker:
  `server/info`, `printer/info`, totals as hours, epoch timestamps on history
  rows, an `X-Api-Key` being sent and a 401 explained as a missing or refused
  key, and HTTP / connection failures turning into readable exceptions.
- `test/printer_sync_test.dart` — a full sync against a fake printer: jobs stored,
  the odometer raised from 5 h to 13.9 h but never lowered from 500 h, a second
  sync updating instead of duplicating, the answering address and timestamp
  remembered, a stored API key sent on every request, a printer without an
  address refused before any request, a failed sync changing nothing, a key-less
  attempt against a protected printer reported as such, disconnect keeping
  the odometer while dropping the mirror and the key, the first-sync offer
  listing recently done hour tasks and moving their baseline when accepted, and
  reset-safe mirroring: cleared history keeps old prints, a reused job id for a
  different start time or filename archives the old row and adds the new print,
  and repeated syncs do not archive it again.
- `test/prints_tab_test.dart` — the Prints tab: an unconnected printer offers
  Moonraker, and a connected one shows its host, Sync now, and each job's name,
  duration and filament.
- `test/macos_flow_test.dart` — the Mac shell driven the way a user drives it: add
  a printer, open the Spare Parts sheet from the sidebar, add a part, use one, press
  Done and see the low-stock banner; and a log entry that takes stock off the shelf.
  It renders headless at a size the test fixes, so it does not depend on the
  machine's display or on the window staying put.
- `test/mark_done_test.dart` — Mark done now dates the job, resets the timer and
  writes a history entry; selection mode ticks cards, Select all/Clear, and marks
  only the ticked tasks done together.
- `test/home_widget_test.dart` — the Android widget snapshot: overdue and
  due-soon counts, nozzle labels, the item cap, the all-clear versus nothing-set-up
  distinction, and the JSON payload the platform layer parses.
- `test/parts_test.dart` — the shelf: low-stock and out-of-stock states, negative
  counts clamped, consuming stopping at zero, restocking, deleting a part while
  keeping the history that used it, the history join, CSV quoting of commas and
  quotes and newlines, and a format-4 backup round trip that still restores a
  format-3 one.
- `test/app_flow_test.dart` — drives the actual UI at phone dimensions through
  adding a printer, assigning a task, seeing it flagged, and logging maintenance
  from the dashboard to clear it. Also covers the nozzle/build-plate setup fields,
  starting a printer with the eight essentials already scheduled, hiding the
  print-hours field on calendar-scheduled tasks, the dashboard odometer action, the
  prefilled reading on an hour-scheduled task, a nozzle job moving only that
  nozzle's hours, and export writing a real backup.
- `test/reminder_test.dart` — the morning digest: no notification at all when
  nothing needs attention, how an overdue / due-soon / never-done schedule reads as
  a line of text, the cap that turns a long list into a count, and the equality
  that lets an unchanged list skip being rescheduled. Also when the next delivery
  falls — including the moment it comes due, midnight, a month end and a leap
  day — and how a missing or unreadable stored time falls back to 09:00.
- `test/macos_ui_test.dart` — the desktop-only shell: the theme is built around the
  system font and accent, `pushPage` lays a page out as a floating sheet rather than
  a full screen, the sheet button bar cancels, saves and refuses both while busy,
  and the sidebar highlights exactly one row.
- `test/macos_pane_test.dart` — the embedded printer pane: its header costs a
  fraction of the height of the screen it replaced (152px against 318px), the
  schedule and history panes switch, every reading fits on one bar, and nothing
  overflows at the narrowest window the app allows.
- `test/appearance_test.dart` — measures WCAG contrast against the built themes in
  both appearances. The status colours, the error colour, the untouched badge and
  the chip fills all stay legible in light mode, while dark mode keeps the exact
  values it was designed with.

The widget tests point the app at an in-memory database via two test hooks on
`AppDatabase` (`factoryOverride`, `pathOverride`). File-backed SQLite never
resolves under the fake async clock that widget tests run on, so an in-memory
database is the only way to exercise the real data layer inside a widget test.

### On-device tests

`integration_test/app_test.dart` runs the same journey against a genuinely
installed app, so it exercises the real `sqflite` and `path_provider` plugins
rather than test doubles:

```bash
flutter test integration_test/app_test.dart -d <device-id>
```

It covers the empty state, the full add → schedule → log → clear journey, the
prefilled odometer reading, and a backup snapshot round-tripping through the real
on-device database.

Note that the log-entry form is a lazy `ListView`. On a phone the on-screen
keyboard shrinks the viewport, so the save button scrolls below the cache extent
and is not built until it is scrolled into view — the test therefore calls
`scrollUntilVisible` before tapping it.

## Project layout

```
lib/
  main.dart                       app entry + theme
  data/
    models.dart                   Printer, MaintenanceTask, PrinterTask, LogEntry
    task_library.dart             the 58-entry starter library + presets
    database.dart                 SQLite schema + migrations, desktop FFI bootstrap
    repositories.dart             CRUD for printers, tasks, schedules, log
  services/
    due_status.dart               OK / due-soon / overdue evaluation
    backup.dart                   snapshot / encode / decode / restore
    backup_io.dart                save panel (export) and file picker (import)
    notifications.dart            the morning "needs attention" digest
    home_widget.dart              snapshot pushed to the Android home-screen widget
  ui/
    macos_theme.dart              AppKit-flavoured theme, platform helpers
    mac_sidebar.dart              the desktop source list of printers
    mac_controls.dart             segmented control, sheet button bar
    routes.dart                   pushPage: a sheet on desktop, a page elsewhere
    widgets.dart                  shared badges, progress bars, stat cards
    screens/
      dashboard_screen.dart       fleet overview, attention list, backup, digest
      printer_detail_screen.dart  per-printer schedule + history, embedded on desktop
      edit_printer_screen.dart    add / edit a printer
      add_log_entry_screen.dart   record maintenance
      task_definitions_screen.dart maintenance library CRUD
docs/
  index.html, styles.css, script.js   the GitHub Pages site
  icon-512.png, favicon.png       site artwork derived from the app icon
  screenshots/                    the images used in this README and the site
assets/
  icon/
    PrintTender Round.png    Android artwork as supplied, 1024×1024
    PrintTender Square.png   macOS artwork as supplied, 1024×1024
    printtender-round.png    Round with real alpha — what the generator reads
    printtender-square.png   Square with real alpha — what the generator reads
    printtender-icon.png     superseded first attempt, no longer referenced
    printtender-icon-source.jpg  that attempt's original artwork, kept as-is
tool/
  icon_probe.swift          derives adaptive-icon settings from a source image
  restore_alpha.swift       recovers transparency lost to a JPEG export
  alpha_grid.swift          renders an alpha channel as a 16×16 text grid
```

## Naming and icons

The user-visible name is **PrintTender**. Three related identifiers deliberately
do *not* follow it:

- **Dart package name** — still `printer_maintenance`, so none of the ~40 imports
  across `lib/` and `test/` need touching. Invisible to users.
- **Android applicationId** — still `com.franktriolo.printer_maintenance`, and the
  macOS bundle id is still `com.franktriolo.printerMaintenance`. Changing either
  would make the OS treat a new build as a different app, discarding the installed
  database on the phone.
- **Backup file marker** — an exported snapshot carries `"app": "printer_maintenance"`.
  That is how the importer recognises its own files; changing it would make every
  backup already exported fail validation.

Launcher icons are generated, never hand-edited. Two images feed the generator —
Round for Android, Square for macOS — and each has to carry real alpha first:

```sh
swift tool/restore_alpha.swift "assets/icon/PrintTender Round.png" assets/icon/printtender-round.png
swift tool/restore_alpha.swift "assets/icon/PrintTender Square.png" assets/icon/printtender-square.png
dart run flutter_launcher_icons
```

`restore_alpha` exists because JPEG cannot store transparency: exporting a
transparent image to JPEG flattens it and renders that transparency as a visible
checkerboard, which is exactly what both supplied files contained. Used as-is
they would have shipped an icon with a checkerboard border. The script keys it
back out — a pixel is a candidate only if it is neutral grey *and* bright,
matching the two checkerboard tones, and candidates are then flood-filled from
the image border so tinted artwork inside the design is never reached however
pale it gets. It prints the coverage it recovered; `tool/alpha_grid.swift`
dumps the result as a 16×16 opacity grid so the shape can be checked before
trusting it.

`dart run flutter_launcher_icons` then produces the five Android densities twice
over (the legacy `mipmap` bitmap for pre-8.0 launchers and the
`mipmap-anydpi-v26` adaptive icon) plus the full macOS `AppIcon.appiconset`.

Two adaptive-icon settings are worth understanding:

- **`adaptive_icon_foreground_inset: 16`** — how large the roundel reads. Android
  guarantees only a 66dp circle at the centre of the 108dp canvas stays visible,
  but the real mask is a squircle wider than that: the earlier square badge sat at
  68.3dp and was clipped only *slightly* at the corners, where a strict 66dp
  circular mask would have taken ~15dp off them. A circle inscribed at a
  squircle's full width is tangent along the axes and clears its rounded corners
  entirely, so a roundel can sit at that width and stay circular. The roundel is
  93% of its square, so 16% puts it at 68.4dp and 18% at 64.4dp. Lower the value
  to grow the roundel, raise it to shrink it — but keep it at or below the mask
  width, past which the mask's own shape takes over and the icon stops looking
  round.
- **`adaptive_icon_background: "#FFFFFF"`** — an opaque layer, which the adaptive
  format requires. It shows through the roundel's transparent margin as a thin
  white halo wherever the launcher's mask reaches past the artwork.

To re-derive both values from a new source image rather than inheriting them:

```sh
swift tool/icon_probe.swift assets/icon/printtender-round.png
```

It reports opaque coverage, the extent and centring of the design, and the
smallest inset that keeps it inside the 66dp safe zone. Given an image *without*
alpha it instead reports the edge colour and how flat it is, which is what
decides whether a flat adaptive background will sit seamlessly behind it.

## How the due-date maths works

For each scheduled task the app computes how far through each configured interval
you are:

```
hours_progress = (printer.total_print_hours - schedule.last_done_hours) / interval_hours
months_progress = (today - schedule.last_done_at) / months_to_days(interval_months)

progress = max(hours_progress, months_progress)
```

Whichever limit you reach first wins, so a task with both an hour and a month
interval comes due on the earlier of the two. `progress >= 1.0` is **overdue**,
`>= 0.85` is **due soon**, otherwise **OK**. A task that has never been performed
counts as overdue immediately. Setting the hour interval to 0 or leaving every
interval blank marks the task as *unscheduled*.

Month intervals are calendar-correct rather than a fixed 30 days: three months from
15 March spans 92 days, and adding a month to 31 January clamps to 28 February (29
in a leap year). The interval is described in the UI as, for example,
`every 200 h or 3 mo`.

## Print hours

`printer.total_print_hours` is the odometer — the total print time the machine
itself reports. It is the *only* thing hour-based intervals are measured against,
so a task scheduled purely by hours will never come due until that number grows.
Tasks scheduled by months are unaffected. Two things move it:

- the speed-dial button on a printer row on the dashboard, and
- logging a maintenance entry with a **higher** reading than the stored one, which
  carries the odometer forward automatically (a reading that is *lower* is recorded
  on the log entry but leaves the printer total alone, so a typo cannot rewind it).

The log-entry form adapts to the task being logged:

- **Calendar-scheduled task** (e.g. *Build plate*, every 3 months) — the print-hours
  field is hidden and a note explains why, because the reading is irrelevant.
  Logging still resets the clock.
- **Hour-scheduled task** (e.g. *Nozzle*, every 200 h or 3 mo) — the field is shown
  and **prefilled with the printer's current reading**, so the common case is
  accepting it.
- **One-off job** — the field is shown so you can record where the odometer stood.

New printers offer a *Start with the eight essentials* checkbox (on by default)
which installs the eight core tasks and marks them as serviced today, so a
freshly-added machine does not open with a wall of overdue alarms. Tasks you assign
by hand still count as never done, and therefore overdue, until you log them once.

## The macOS app

The desktop build is styled to look native rather than like a phone app in a window.
The widgets are still Material, restyled: a unified title bar with the traffic lights
inset into a 28px strip, `.AppleSystemUIFont` throughout, and the system accent
colour supplying the blue.

- **A source list, not a drawer.** Printers live in a sidebar, badged when they need
  attention; picking one opens its schedules and history in the pane beside it
  without leaving the window.
- **Menus in the menu bar**, with the shortcuts you would expect: ⌘N add printer,
  ⌘L maintenance library, ⌘E export, ⌘I import, ⌘1 schedule, ⌘2 history.
- **Sheets for the modal flows** — add/edit printer, log entry, maintenance library —
  dropping in over the window instead of replacing it.
- **A compact pane header.** The printer header is a single 152px bar carrying the
  name, serial and purchase date, nozzle and plate, the schedule/history switch and
  the actions. Both panes keep their scroll position when you switch.
- **A window that remembers itself** — opens at 1180×820, never smaller than
  900×620, and restores its own frame between launches.
- **Light and dark, both designed.** Dark uses Apple's system red, amber and green
  unchanged; light uses darker variants of the same hues, worth 5.3:1 or better on
  white, because the system colours land near 2.2:1 there and are hard to read.
- **Year board**, desktop only: the year as a grid of days, showing what was logged
  and what the schedules have coming.

A true native-controls port (AppKit widgets rather than restyled Material ones) was
considered and deliberately not attempted: it would have meant rewriting every screen
and putting the Android look at risk. The restyle buys most of the feel for far less
scope.

## Notifications

Reminders are local and scheduled on the device — no server, and the app stays
entirely offline.

An hour-based task has no date to alarm on: the odometer only moves when a
reading is logged, so "every 200 h" cannot be predicted ahead of time. Rather
than only covering the calendar intervals, the app sends one **morning digest**
at a time you pick — **09:00 local time** until you change it in Settings —
listing everything the schedules currently say is overdue or due soon:

```
2 tasks need attention
Nozzle on Voron 2.4 is overdue
Build plate on Prusa MK4 is due soon
```

- **Only when there is something to report.** If the workshop is healthy, the
  scheduled notification is cancelled, so there is nothing to swipe away and no
  daily nag.
- **The time is yours.** Settings — ⌘, on macOS, or the ⋯ menu on Android — picks
  the delivery time. It is kept in the device's own state rather than in the
  database, because importing a backup replaces the workshop and must not carry
  another machine's reminder time with it.
- **Refreshed on every dashboard load** — at launch, after every edit and on
  pull-to-refresh — because the text has to be written into the alarm when it is
  scheduled. The worst case is a digest that is one app session behind.
- **Asked for permission once**, on the first launch where a schedule exists,
  and never re-asked after that. Switching reminders back off afterwards is done
  in system settings (the Android 13+ runtime permission, or macOS notification
  settings).
- **Inexact alarms on purpose.** `inexactAllowWhileIdle` is the kind of alarm
  Android still grants without the restricted `SCHEDULE_EXACT_ALARM` permission,
  and a reminder does not need the second it fires in.
- **Survives a reboot** through the plugin's boot receiver (`RECEIVE_BOOT_COMPLETED`
  in the manifest), and is re-registered every time the app opens.
- **Battery optimisation on Android.** The digest is an alarm, and Android may
  defer or drop it while the app is in the background. The first time a schedule
  exists the app explains that once and offers the system exemption dialog;
  Settings → Reliability shows whether PrintTender is exempt and can reopen it,
  and while the exemption is missing a banner on the dashboard says so.
- **Both platforms.** The same code path schedules the digest on Android and on
  macOS, where it has been verified end to end from a clean install.

## Updates

Settings → Updates shows the installed version, a **Check automatically** switch
(on by default, at most one check a day when the app opens) and **Check now**.

When a newer release exists, the app shows what is new and offers to update:

- **Android** downloads the APK and hands it to the system installer. Android
  always asks the user to confirm an update — a sideloaded app cannot install
  silently — and the first time it also asks to allow PrintTender to install
  apps. The APK is the release asset, signed with the same key as the installed
  build, so it updates in place.
- **macOS** downloads the DMG and opens it in Finder. The app is sandboxed and
  cannot replace its own bundle, so the final step is dragging PrintTender onto
  Applications and reopening it.

The check is a single unauthenticated request to `api.github.com` for the latest
release. With the switch off there is no traffic to it. The only other traffic is
to a printer you connect yourself — see [Printer sync](#printer-sync).

## Notes

- **Desktop SQLite:** the `sqflite` plugin is mobile-only, so on macOS the app
  initialises `sqflite_common_ffi` and drives the OS SQLite library directly.
- **Storage location:** on macOS the database lives inside the sandbox container at
  `~/Library/Containers/com.franktriolo.printerMaintenance/Data/Library/Application Support/…`;
  on Android it lives in the app's private data directory; on Windows it lives at
  `%AppData%\Frank Triolo\PrintTender` (that path comes from the runner's version
  info, so changing the CompanyName/ProductName strings on another build would
  move the data).
- **Schema upgrades:** the schema is versioned and upgraded in place on open. Going
  from a v1 database renames the original eight seeded tasks (so any schedules
  already attached to them keep working) and then inserts whatever the full library
  adds. A task you had deleted comes back as a fresh, unscheduled entry. Going from
  v2 adds nozzles: each existing printer gets one carrying the type, size and hours
  its own columns held, and its schedules keep pointing at the machine. Going from
  v3 adds the optional Moonraker link and the print jobs mirrored from it, and v4
  adds the spare-parts shelf with the log entry's link to the part it used.
- **Printer sync is read-only and one-way.** PrintTender never writes to the
  printer, never sends gcode and never touches the job queue; it asks for the
  history totals and the job list and stores a copy.
- **Backups export, they do not sync.** The file is a plain JSON snapshot with row
  ids preserved, so foreign keys survive a restore. Importing *replaces everything*
  on the device after a confirmation prompt.
- **Notifications are best-effort.** Nothing runs in the background when a
  notification fires, so the digest carries whatever the last dashboard load
  computed. A task that comes due while the app is closed is reported the next
  time the app opens, and a failure to schedule is logged rather than shown — it
  must never turn a working dashboard into an error screen.
- **Backups on desktop** go through an ordinary save panel, so the file lands where
  you choose. There is no save panel on Android, so the export goes out through the
  system share sheet instead ("Save to Files", Drive, email, …).
- **No cloud sync.** Each device keeps its own database by design. The optional
  Moonraker link only reads from a printer; it never writes to it or shares
  anything between devices.
- The maintenance library and the months-based intervals were inspired by
  [frankt2012/3d-printer-maintenance-log](https://github.com/frankt2012/3d-printer-maintenance-log)
  (MIT licensed).

## Possible next steps

- A desktop shell for Windows: the Mac's sidebar, sheets and menu bar are gated on
  macOS, so Windows currently shows the Material layout inside a desktop window.
- Windows code signing, so the installer stops triggering SmartScreen.
- Attach photos to log entries (`image_picker` + macOS entitlements).
- Import print sessions from slicer history to advance the odometer automatically.
- Cloud sync (Supabase or similar).

## How this was built

Most of the code, tests and documentation here was written by an AI coding
assistant at **frankt2012**'s direction, with human decisions on design and scope,
and human verification of the test suite, release builds and shipped installers.
There has been no independent code review or security audit. Treat it accordingly.
Commits written with that assistance carry an `Assisted-by:` trailer in the
message, so `git log` shows it too.

## Licence

[MIT](LICENSE) © 2026 Frank Triolo.
