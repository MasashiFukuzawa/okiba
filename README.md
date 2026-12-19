# Okiba

A small shelf for files on macOS. Start dragging a file and it appears at the bottom right. Drop the file there, then drag it out wherever you need it.

**Offline by design. No network permissions or telemetry.**

*Okiba* (置き場) is Japanese for "a place to put things".

## Install

```bash
git clone https://github.com/MasashiFukuzawa/okiba.git && ./okiba/install.sh
```

Requires macOS 15 or later and the Command Line Tools with Swift 6.2 or later (`xcode-select --install`).

- Update: `git pull && ./install.sh`
- Uninstall: `./uninstall.sh`

## Usage

| | |
|---|---|
| Add | Drag files onto the shelf |
| Add copied files | `⌥V` (change it from the menu bar). Copied `file://` URLs and file paths work too |
| Open or close | `⌥V` when nothing new is copied, or the menu bar |
| Hand over | Drag out of the shelf (`⌘`-click to select several) |
| Delete | `×` on a file, or `clear` |

## Notes

- Files are copied when added. Originals are never changed.
- Okiba has read-only access to your files, so that copied URLs and paths work. It reads only what you add, and macOS may ask for permission the first time.
- After you drag a file out, a copy is kept for 24 hours. You can delete it sooner from the menu bar.
- Direct file imports reject network drives and cloud files that aren't downloaded.
- Other apps may use their own network connections when you drag files to or from them.
- Turn off Handoff in macOS if you don't want to paste from your other devices.

## License

[MIT](LICENSE)
