# MagicPad

Use your Magic Mouse like a trackpad.

MagicPad is a small menu bar app for macOS. Slide one finger across the top of your Magic Mouse and the pointer moves. You don't have to move the mouse.

## What it does

- **One finger slides:** the pointer moves, with acceleration like a trackpad.
- **Two fingers slide:** the page scrolls, with a glide after a flick. The direction follows your Natural scrolling setting.
- **Tap:** left click. Tap twice for a double click.
- **Click with two fingers on the mouse:** right click, like a trackpad.
- **Flick, then touch to stop:** the touch stops the glide and does not click.
- **Click and slide:** drag.
- **Ignore mouse movement (optional):** moving the mouse itself does nothing. Only your finger moves the pointer.
- The built-in trackpad keeps working as normal.

All of these can be changed in **Settings** (menu bar icon › Settings…).

## Requirements

- macOS 14 Sonoma or later
- Magic Mouse 2 or the USB-C Magic Mouse
- Xcode or the Swift 6 toolchain, to build

## Build and install

```bash
git clone https://github.com/vcspr/magicpad.git
cd magicpad
./build-app.sh
```

The script runs the tests, builds `MagicPad.app`, and copies it to `~/Applications`. Then open it:

```bash
open ~/Applications/MagicPad.app
```

## Permissions

MagicPad needs **Accessibility** permission. It needs it to move the pointer, make clicks, and stop the mouse's own one-finger scroll.

1. Open **System Settings › Privacy & Security › Accessibility**.
2. Turn on **MagicPad**. If it's not in the list, click **+**, press **Cmd+Shift+G**, and enter `~/Applications/MagicPad.app`.

The build is signed ad hoc. That means it has no Apple Developer ID. So each time you rebuild, macOS forgets the permission: remove MagicPad from the list and add it again.

## How it works

- **Touches:** macOS has a private framework, `MultitouchSupport`, that reports each finger on the Magic Mouse surface. MagicPad loads it at run time (`Sources/CMultitouch`).
- **Pointer, scroll and clicks:** MagicPad turns the touches into these events (`Sources/MagicPadCore`, fully unit-tested).
- **Event tap:** the tap blocks the mouse's own one-finger scroll. When "Ignore mouse movement" is on, it also puts the pointer back if the mouse itself moved it.

Because `MultitouchSupport` is private, a future macOS update could break MagicPad.

## Known limits

- With "Ignore mouse movement" on, the pointer can shake for a moment when you bump the mouse. macOS moves the pointer before any app can stop it.
- "Ignore mouse movement" also ignores other mice, but not the built-in trackpad.

## Debugging

Run the app from a terminal with `--log`. It prints every finger, every action, and where the menu bar icon is. A bare build (`swift run`, `.build/...`) only runs with `--log`; the everyday app is always `MagicPad.app`.

```bash
~/Applications/MagicPad.app/Contents/MacOS/MagicPad --log
```

## Tests

```bash
swift test
```

## License

MIT. See [LICENSE](LICENSE).
