# Changelog

All notable changes to PrintTender are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

The release workflow takes each GitHub release's body from the matching section
below, so the entry has to exist before the tag is pushed.

## [1.9.0] - 2026-12-27

### Added

- **Android home-screen widget.** Pin PrintTender to the launcher for the
  workshop's overdue and due-soon counts plus the most urgent tasks. It resizes
  from a compact summary to a taller list, follows the system light/dark
  appearance, and opens the app on tap. The snapshot refreshes whenever the app's
  data changes, and the widget redraws periodically so its updated-ago label
  stays current.
- **Reset-safe print sync.** Factory resetting a printer or clearing Moonraker's
  history restarts its job numbering at `000001`, which used to let new prints
  overwrite older mirrored prints with the same id. PrintTender now detects a
  reused id belonging to a different print, keeps the old row under an archived
  id, and adds the new print; the printer's odometer stays at its high-water mark
  and maintenance history is untouched. The sync summary notes when older prints
  were kept after a reset.

## [1.8.1] - 2026-12-20

### Added

- **Mark several tasks done at once.** The printer's Schedule tab has a Select
  button: tick the jobs you actually did, then Mark done — or Select all / Clear —
  and each gets today's date, a reset timer and its own history entry.
- **Timer offer after a sync.** If hour-based tasks were marked done at a
  reading below the printer's real total — most often before the first Moonraker
  sync raised the odometer — the app offers once to move those last-done hours
  up to the current total so their hour timers start fresh.

## [1.8.0] - 2026-12-18

### Added

- **A Windows desktop app.** PrintTender now builds and runs on 64-bit Windows
  with the same database, library, schedules, history, spare-parts shelf, CSV
  exports and Moonraker printer sync as the other platforms. The interface is the
  Material layout used on Android, in a resizable window titled PrintTender.
- **A Windows installer.** `PrintTender-<version>-setup.exe` installs per user
  under `%LocalAppData%\Programs\PrintTender` without an administrator prompt,
  adds Start-menu and optional desktop shortcuts, and registers an uninstaller.
  Your data in `%AppData%\Frank Triolo\PrintTender` is left alone by an
  uninstall. The installer is unsigned, so SmartScreen warns once.
- **Notifications on Windows**, using the plugin's Windows backend, and a
  Windows build job in the release workflow so the port stays compiling.

## [1.7.1] - 2026-12-11

### Fixed

- **The spare-parts shelf is reachable from the tablet sidebar.** 1.7.0 added it
  to the Mac sidebar and the app menu, but the two-pane Android shell listed only
  the maintenance library, so the shelf was hidden behind the overflow menu. It now
  sits beside it, with its low-stock count.

## [1.7.0] - 2026-12-11

### Added

- **A spare-parts shelf**, reachable from the sidebar, the app menu and ⌘P. Track
  nozzles, PTFE, filters and lubricant with a
  quantity, a reorder level, a unit cost, supplier and where it lives. Parts at or
  below their level are flagged on the shelf, and the dashboard says how many need
  reordering. Use one or restock straight from a part's menu.
- **Logging a job can take stock off the shelf.** The log form offers a "Take from
  stock" picker with a quantity: the part is recorded on the entry and its count
  drops when the job is saved, never below zero. The free-text parts field stays for
  one-offs.
- **CSV exports** for the maintenance history and the inventory, from the app menu
  and, on the Mac, from the File menu.
  One row per job (date, printer, task, nozzle, hours, part, quantity, cost, notes)
  and one per part, with proper quoting so commas, quotes and multi-line notes
  survive a spreadsheet.

### Changed

- Backups are now format 4 and include the shelf. Formats 1 to 3 still restore.

## [1.6.0] - 2026-12-11

### Added

- **Printer sync with Moonraker.** A Klipper printer on the same network — the
  Creality K2 Plus is the one this was built against — can be connected from its
  new **Prints** tab. PrintTender reads its total print time and recent jobs,
  moves the odometer forward to match (never backwards, since Moonraker only
  counts the jobs it still remembers), and lists the last fifty prints with their
  duration and filament. It syncs when the app opens and whenever you press
  **Sync now**; a printer that is off or on another network is skipped silently.
  Only read-only Moonraker endpoints are used.
- **An optional Moonraker API key**, for a printer whose Moonraker requires a
  login (`force_logins`, or a device outside its trusted range). It is sent as
  `X-Api-Key`, kept out of the URL, and a refusal says whether a key is missing or
  was rejected.
- **A Prints tab on every printer**, showing what the printer itself finished, separate
  from the maintenance History tab.

### Changed

- The printer address is tried on port 7125 first and then on 4408, where Fluidd's
  nginx also serves Moonraker; whichever answers is remembered.
- Backups are now format 3 and include the mirrored print jobs and the printer's
  Moonraker address. Format-1 and format-2 backups still restore.

## [1.5.0] - 2026-11-27

### Added

- **Per-nozzle tracking.** A printer is no longer one nozzle: the printer form now
  holds a list of them, each with its own label, type, size and print-hour
  odometer. On a multi-toolhead machine a scheduled task can belong to the whole
  printer or to a single nozzle, and it wears against that nozzle's hours. Logging
  a nozzle job moves only the nozzle; the machine total stays where it was. Past
  log entries show which nozzle was serviced.
- **Snooze a task.** Each schedule's menu offers Snooze 1 day, 3 days, 1 week or
  1 month, plus Clear snooze. A snoozed schedule drops out of the dashboard and the
  daily digest until the date passes, and keeps its interval untouched meanwhile.
  It stays in the printer's own schedule, badged Snoozed with the date, in the
  place its wear puts it, so the snooze can be cleared where it was set.

### Changed

- Existing printers gain a single nozzle that carries the type, size and hours
  they already recorded, so nothing has to be re-entered.
- Backups are now format 2 and include nozzles. Format-1 backups still restore and
  come back with one nozzle per printer.
- A one-off log entry can name the toolhead it was for when the printer has more
  than one.
- A task that has never been done counts as fully overdue, so its card sorts with
  the overdue jobs and draws a full bar, rather than sitting at the bottom looking
  untouched.

## [1.4.0] - 2026-11-15

### Added

- **Create a task from the assign sheet.** "Assign a maintenance task" now offers
  a "New maintenance task" entry, so a job that turns out to be missing can be
  added and assigned without leaving the printer.
- **A standing battery warning on Android.** While the app is not exempt from
  battery optimisation, the dashboard shows a "Reminders may not arrive" banner
  with a Fix button. It clears as soon as the exemption is granted.

## [1.3.0] - 2026-11-05

### Added

- **A battery-optimisation reminder on Android.** The daily digest is an alarm,
  and Android is free to defer or drop it while the app is in the background.
  The app now explains that once and offers the system exemption dialog, and
  Settings → Reliability shows whether PrintTender is exempt.
- **In-app update checks.** Settings → Updates shows the installed version, a
  switch for checking automatically (on by default, at most once a day) and a
  Check now button. When a newer release exists, Android downloads the APK and
  opens the system installer; macOS downloads the DMG and mounts it, since a
  sandboxed app cannot replace itself.

### Changed

- The app now makes one optional network request — `api.github.com` for the
  latest release — when an update check runs. Nothing else leaves the device, and
  the check can be switched off.

## [1.1.0] - 2026-11-01

### Added

- **An Android tablet layout.** From 600 dp on the screen's shorter side the phone
  screens give way to a printer list beside a content well: selecting a printer
  opens its schedules in the pane instead of pushing a new screen, and the year
  board is available there too.
- **A layout preference** under Settings → Layout, with Automatic (the 600 dp
  breakpoint), Always and Never. It is Android-only and stored per device.

## [1.0.1] - 2026-10-31

### Added

- **A Settings screen**, reachable from the app menu (⌘, on macOS) and from the
  overflow menu, with a pickable time for the daily digest. It stays at 09:00
  until changed, offers half-hour steps on macOS and the Material time picker on
  Android, and reschedules the next reminder as soon as it closes.

### Changed

- The digest time is per device, not part of the database, so importing a backup
  from another machine does not carry its reminder time along.
- Release APKs are now signed with a dedicated release key rather than the public
  Android debug key. **The 1.0.1 APK cannot install over a 1.0.0 install** — the
  signing identity changed — so uninstall 1.0.0 first. Releases after 1.0.1 install
  over it as updates.

## [1.0.0] - 2026-10-19

### Added

- First public release: printer inventory, a 58-task maintenance library,
  per-printer schedules graded OK / due soon / overdue, a dashboard of everything
  that needs attention, a maintenance log with parts and costs, per-printer
  history, a year board on desktop, and JSON backup export and import.
- Local notifications: one morning digest of what is overdue or due soon, silent
  when the workshop is healthy.
- A macOS build that restyles Material to follow AppKit conventions, alongside a
  stock-Material Android build.
