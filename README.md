# DeskJump

A small menu bar app for macOS that gives your desktops (Spaces) names and lets you jump straight to them.

![Animated demo: a desktop is renamed to "Design" from the menu bar, the names show in Mission Control, Control + Option + a number jumps between desktops, and a window is placed by dragging across a grid](docs/demo.gif)

## What it does

- **Names your desktops.** The current desktop's name shows in the menu bar, and names are kept between restarts.
- **Shows your names in Mission Control**, in place of "Desktop 1", "Desktop 2" and so on.
- **Jumps to any desktop** on any screen, by number, by name, or from the menu.
- **Places windows on a grid.** Drag across a 6 by 4 grid to choose where the current window goes.

## Shortcuts

| Keys | What happens |
| --- | --- |
| Control + Option + 1 to 9 | Jump to that desktop. The numbers match Mission Control. |
| Control + Option + J | Open the quick switcher: type a few letters and press Return. |
| Control + Option + G | Open the window grid for the current window. |

To rename a desktop, open the DeskJump menu and choose **Rename**. An empty name goes back to the default one.

## Requirements

- macOS 26 or later. It has only been tested on macOS 27.2, on a Mac with Apple Silicon.
- Swift 6.2 or later, which comes with Xcode 26.

## Build and open

There is no ready-made download, so you build it yourself:

```bash
git clone https://github.com/ytpm/DeskJump.git
cd DeskJump
./build.sh
open build/DeskJump.app
```

`build.sh` signs the app with your Apple Development certificate if you have one. Without one the app still
works, but macOS may ask for the Accessibility permission again after each build.

## Permissions

Naming desktops, jumping and the shortcuts need no permission. Two features need **Accessibility**
(System Settings > Privacy & Security > Accessibility):

- showing your names in Mission Control
- placing windows on the grid

Names are saved on your Mac, and the app does not use the network.

## Good to know

- Apple has no public way to list desktops or to change their names, so DeskJump relies on undocumented parts
  of macOS. An update can break it, and it cannot go in the Mac App Store.
- The Mission Control names are drawn on top of Apple's labels. macOS itself still calls the desktops
  "Desktop 1", "Desktop 2" and so on.
- Now and then a name in Mission Control gets stuck for up to half a second while the bar moves. The cause is
  not known yet.

See the [changelog](docs/CHANGELOG.md) for the full history.
