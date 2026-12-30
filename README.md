<div align="center">

<img src="img/readme/icon.png" width="104" alt="Hidden Bar icon">

# Hidden Bar

Hide the menu bar icons you don't need.<br>
One click brings them back.

<a href="https://github.com/consolelabs/hidden/releases/latest/download/Hidden-Bar-macos.zip"><img src="img/readme/get-github.svg" height="40" alt="Download from GitHub"></a>&nbsp;
<a href="#install"><img src="img/readme/get-homebrew.svg" height="40" alt="Install with Homebrew"></a>&nbsp;
<a href="https://apps.apple.com/app/hidden-bar/id1452453066"><img src="img/readme/appstore.svg" height="40" alt="Download on the Mac App Store"></a>

<sub>Free and open source. No ads, no account, no data collected.</sub>

<br>

<img src="img/readme/one-click.png" width="760" alt="Two menu bars. Before: two system monitors, a calendar, a coffee cup and a clipboard icon sit left of the Hidden Bar arrow. After one click on the arrow they are gone, and everything right of it stays.">

</div>

<br>

## Install

> [!IMPORTANT]
> On macOS 27, use the download or Homebrew. The App Store version cannot hide icons there.

[Download](https://github.com/consolelabs/hidden/releases/latest/download/Hidden-Bar-macos.zip), unzip, and drag it to Applications. Or:

```sh
brew install --cask hiddenbar
```

## Use

1. Open Hidden Bar. On macOS 27, allow Accessibility when it asks.
2. Hold <kbd>⌘</kbd> and drag icons to the left of the arrow.
3. Click the arrow.

The icons hide again by themselves after 10 seconds. You can change that in Settings.

<details>
<summary><b>macOS 26 or older:</b> drag them to the left of the line</summary>

<br>

<img src="img/readme/macos26-line.png" width="640" alt="The menu bar on macOS 26: icons left of the thin line hide, icons right of it stay">

</details>

<br>

## Pick from a list

On macOS 27, Settings > Icons shows every app. Set each one to Visible, Hidden or Always hidden.

<img src="img/readme/macos27-icons.png" width="640" alt="The Icons tab in Settings: a list of apps, with the menu for Maccy open on Visible, Hidden and Always hidden">

<br>

## Find a hidden icon

On macOS 27, press your shortcut, type a few letters, press Return. Set the shortcut in Settings > General.

<img src="img/readme/macos27-find.png" width="560" alt="A search panel under the arrow that lists four hidden apps: Itsycal, KeepingYouAwake, Maccy and Stats">

<br>

## Something wrong?

<details>
<summary>It stopped hiding icons on macOS 27</summary>

<br>

You may have the App Store version. Quit it, move it to the Trash, then install the download or Homebrew version. It offers to [import your settings](docs/MANUAL.md#switching-from-the-app-store-version).

</details>

<details>
<summary>Nothing hides on the macOS 27.4 beta</summary>

<br>

Apple blocks hiding in that beta, so every icon stays visible. Follow [issue 646](https://github.com/consolelabs/hidden/issues/646).

</details>

<details>
<summary>The line next to the arrow is gone</summary>

<br>

macOS 27 does not need it. The arrow is the border now.

</details>

<details>
<summary>Icons right of the arrow vanish too</summary>

<br>

macOS 27 does this to Focus, Now Playing, Live Activities and apps outside the Applications folder. [A switch in Settings](docs/macos27-known-limits.md) keeps them, but then nothing hides while they show.

</details>

<details>
<summary>The icon of a new app is missing</summary>

<br>

On macOS 26 or older, click the arrow, then <kbd>⌘</kbd>-drag the icon to the right of the line. Once per app is enough.

On a MacBook with a notch, right-click the arrow and choose Show Notch Items. The App Store version does not have this.

</details>

<details>
<summary>My Mac runs macOS 12 or older</summary>

<br>

Get [version 1.10](https://github.com/consolelabs/hidden/releases/tag/v1.10), the last one for macOS 10.13 to 12.

</details>

More answers are in [the manual](docs/MANUAL.md#troubleshooting). Still stuck? [Open an issue](https://github.com/consolelabs/hidden/issues).

<br>

<a href="https://github.com/consolelabs/hidden/stargazers"><picture><source media="(prefers-color-scheme: dark)" srcset="https://go.console.so/hidden-bar-hello-dark.png"><img src="https://go.console.so/hidden-bar-hello.png" width="760" alt="The number of stars of Hidden Bar, with the pictures of the newest people who gave one. Thank you."></picture></a>

<br>

<a href="https://go.console.so/hidden-bar"><picture><source media="(prefers-color-scheme: dark)" srcset="https://go.console.so/hidden-bar-dark.png"><img src="https://go.console.so/hidden-bar.png" width="760" alt="Another Mac app by the makers of Hidden Bar"></picture></a>

<br>

---

[Manual](docs/MANUAL.md) · [Contribute](CONTRIBUTING.md) · [How hiding works](docs/SYSTEM-DESIGN.md#how-hiding-works) · [Website](https://hidden.console.so) · [MIT license](LICENSE)

<sub>Get it only here, from hidden.console.so, Homebrew or the Mac App Store. hiddenbar.app is not our site.<br>Made by <a href="https://console.so">Console Labs</a>.</sub>
