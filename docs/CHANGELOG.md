# Changelog

All notable changes to DeskJump, newest first. Everything up to the first commit was built on one day,
before the project was in git, so that part was written afterwards from the record of the work.
The numbers come from test runs on macOS 27.2 with three screens and five desktops.

## [Unreleased]

### Number shortcuts - 2026-12-26

**Added**
- Control + Option + 1 to 9 jumps straight to that desktop, on any screen (`HotKeyCenter.swift`,
  `AppDelegate.swift`). The numbers match Mission Control, so they follow a desktop's position, not its name.
  A number with no desktop beeps (`DesktopService.swift`).
- The menu shows each desktop's shortcut next to its name (`MenuBarController.swift`).

## [0.1.0] - 2026-12-25

### 4. Names that move with Mission Control

**Changed**
- Names now slide in, grow, and slide out together with the Mission Control bar. Before, they
  disappeared whenever the bar grew, showed Apple's own label, and then came back.
- Names copy the live position of Apple's desktop previews every few milliseconds, instead of
  waiting for the bar to stop (`MissionControlStrip.swift`, `MissionControlLabels.swift`).
- While the bar is small there are no previews to copy, so the slide follows Apple's measured
  movement (`MissionControlSlide.swift`).
- The background behind a name stretches a little while it moves, so Apple's label stays covered when
  it is one screen refresh ahead.
- One screen changing no longer hides the names on the other screens.

**Tried and dropped**
- Animating the names with Apple's measured movement: Apple's start time varies by one or two screen
  refreshes, and some names froze.
- A separate window for each name: 60 to 90 ms behind Apple's label with AppKit, and about 80 ms behind
  with windows made directly by the window server.
- Shifting those windows only at display time: the names did not show in Mission Control.

**Known limits**
- In 4 of 44 recorded openings, a name got stuck partway for up to half a second. DeskJump keeps sending
  the right position, but the screen stops showing it for a moment. The cause was not found.
- Apple's label can still show for single frames, mostly while closing (9 of 140 frames in the last check).
- Not tested: closing Mission Control by clicking a desktop, or while the bar is still growing.

### 3. Names in Mission Control

**Added**
- Custom names cover Apple's "Desktop 1" labels in Mission Control, on every screen
  (`MissionControlReader.swift`, `MissionControlLabels.swift`). This needs the Accessibility permission.
- A menu item, "Show Names in Mission Control…", asks for that permission. It only shows while it is missing.

**Changed**
- Desktops are numbered in the same order as Mission Control (`DesktopService.swift`). Names belong to the
  desktop itself, so they stay correct when macOS reorders desktops.

### 2. Window grid fix

**Fixed**
- Windows moved to another screen could end up too small, because macOS still limited them to the size of
  the old screen. DeskJump now resizes, moves, resizes again, and tries up to three times
  (`WindowMover.swift`). Correct placements went from 95 of 120 to 600 of 600.

### 1. First version

**Added**
- The current desktop's name in the menu bar, with a menu to jump to or rename any desktop
  (`MenuBarController.swift`, `RenameView.swift`). Names are saved between restarts
  (`DesktopNameStore.swift`).
- A quick switcher on Control + Option + J: type a few letters and press Return (`SwitcherView.swift`).
- Jumping to a desktop on any screen, without needing a permission (`DesktopService.swift`).
- A 6 by 4 window grid on Control + Option + G: drag across it to place the current window
  (`GridOverlay.swift`). This needs the Accessibility permission.
- Shortcuts that also work with a Hebrew keyboard layout (`HotKeyCenter.swift`).
- `build.sh`, which builds and signs `build/DeskJump.app`. Signing with a developer certificate keeps the
  Accessibility permission between builds.

**Fixed before first use**
- The switcher and rename panels opened with no size, so they could not be seen (`FloatingPanel.swift`).
- A jump that was replaced by a newer one could still take the focus (`DesktopService.swift`).
