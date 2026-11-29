# Thock

Mechanical keyboard sounds for the keyboard you already have.

**Website:** https://thock-mac.vercel.app

Thock is a tiny, free macOS menu bar app that plays a mechanical switch sound every time you press a key or click the mouse. Every sound is synthesized on your Mac, with no recordings and no network access.

## Install

```bash
brew install --cask shilp-tech/thock/thock
```

Then open **Thock** from Applications. It lives in the menu bar as a keyboard icon.
The first time it runs, macOS asks for **Input Monitoring**. Click *Open System Settings* and switch Thock on. That permission is what lets an app hear keys while you work in other apps.

Requires macOS 13 or later. Runs natively on Apple silicon and Intel.

## Features

- **10 switches.** Cream, Deep Thock, Marble Clack, Silent Linear, Brown Bump, Thocky Tactile, Blue Clicky, Box Click, Buckling Spring, Old Office
- Separate press and release sounds, heavier space bar and big keys with stabilizer rattle
- **Tone** slider from warm thock to bright clack, plus volume
- **Spatial sound:** left keys play on the left, right keys on the right
- Mouse click sounds
- Optional ambience: rain, ocean, fireplace, brown noise
- Daily key count and live typing speed
- `⌃⌥⌘K` mutes or unmutes from anywhere
- Open at Login

## Privacy

Thock sees that a key moved and which key position it was, plays a sound, and forgets it. It never stores or sends what you type, and it has no networking code at all. The only things it saves are your settings and a daily count of key presses.

## Not notarized

Thock is not signed with a paid Apple Developer ID. The Homebrew cask clears macOS's download quarantine flag after install so the app opens normally. If you'd rather check first, the entire app is one file: [`main.swift`](main.swift).

If you download the zip from Releases instead of using Homebrew, macOS will say Thock "cannot be opened". Move Thock.app to Applications, try to open it once, then go to System Settings → Privacy & Security and click **Open Anyway** next to Thock. Or clear the flag yourself:

```bash
xattr -dr com.apple.quarantine /Applications/Thock.app
```

## Build from source

Needs the Xcode Command Line Tools (`xcode-select --install`).

```bash
./build.sh            # builds build/Thock.app and a release zip
./build.sh --install  # also copies it into ~/Applications
```

After a rebuild, macOS treats the app as new. Remove Thock from **System Settings → Privacy & Security → Input Monitoring** and allow it again.

## Uninstall

```bash
brew uninstall --cask thock
```

## License

MIT
