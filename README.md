<div align="center">
    <img src="Ice/Resources/Assets.xcassets/AppIcon.appiconset/icon_256x256.png" width=200 height=200>
    <h1>Melt</h1>
</div>

Melt is a free and open source menu bar manager for macOS 27. It hides the menu bar items you don't need all the time, and brings them back when you do.

It is maintained by [@roundaboutluke](https://github.com/roundaboutluke), and is a fork of [Ice](https://github.com/jordanbaird/Ice) by Jordan Baird. In macOS 27, menu bar items are no longer windows, which is what Ice and most similar apps relied on. Melt replaces that part with an engine built for macOS 27.

> [!WARNING]
> Melt is an alpha version. See [Limitations](#limitations) for what to expect.

## Features

- Hidden and always-hidden sections, for each item separately. Items appear and disappear in place, and nothing gets dragged around.
- Arrange items by drag and drop in Melt's settings
- Or in the menu bar itself: hold ⌘ Command and drag an item across Melt's icon, to the left to hide it, or to the right to show it
- Show hidden items by clicking the icon, or by clicking, hovering, or scrolling in the menu bar
- Melt Bar: show hidden items below the menu bar, for example because of the notch
- Search for items and click them with the keyboard
- Profiles, each with its own layout
- Triggers that show items or switch profiles, based on apps, battery, displays, or the time
- Hotkeys for sections, profiles, and individual items
- Spacers, either blank or with a label or emoji
- Actions for the Shortcuts app, and `melt://` URLs for scripts
- Menu bar tint, shadow, border, and shape
- Item spacing

## Install

You need macOS 27.

1. Download the zip file of the [latest release](https://github.com/roundaboutluke/Melt/releases/latest), and open it.
2. Move Melt to the **Applications** folder, then open it. macOS says that it can't verify Melt.
3. Go to `System Settings` › `Privacy & Security`, scroll down, and click **Open Anyway** next to the message about Melt.

You only have to do this once. macOS asks because Melt isn't notarized by Apple, which requires a paid developer account. If you'd rather not trust the download, [build Melt yourself](#build).

Melt asks whether to check for updates automatically. You can also do that in its settings, under `About`. Updates come from the releases on GitHub.

If you used Ice 0.11.13 or later, Melt takes over your settings the first time it runs. You need to sort your items into sections again.

Quit Ice, Bartender, and similar apps, as only one of them can control the menu bar at a time.

## Permissions

| Permission | | Used for |
| --- | --- | --- |
| Accessibility (macOS 27.3: System & App Protection Override) | Required | Reading and clicking items |
| Menu Bar Switches | Required | Hiding items. Choose the file `group.com.apple.controlcenter.plist` when Melt asks for it. |
| Menu Bar Order | Required | Changing the order of items. Choose the file `com.apple.MenuBar.plist` when Melt asks for it. |
| Screen Recording | Optional | Showing pictures of items instead of app icons, and matching the color of the menu bar |

macOS protects the two files, which hold its own settings for the menu bar. Choosing them gives Melt access to these files only.

> [!NOTE]
> In macOS 27.3, Apple [split up](https://developer.apple.com/news/?id=oqng0zjk) the Accessibility permission, and no longer asks for it. Go to `System Settings` › `Privacy & Security` › `System & App Protection Override`, click **+**, choose Melt, then **Override System Protections**. If you gave Melt the permission before you updated, it still applies.

### The “System & App Protection Override” indicator

macOS 27.3 shows a Live Activity in the menu bar while an app uses the permission, and for about 15 seconds after. A minute later, it's replaced by an icon that stands for recent use. Melt triggers this when it reads the menu bar, which it only does if it has to:

- when you open Melt
- when you first show the hidden items, or an app with an item was opened or has quit since
- when you ⌘-drag items, or use the Melt Bar, search, or Melt's settings

The two are separate, and only one of them is optional:

| | Can it be hidden? |
| --- | --- |
| **Live Activity** (while in use) | Yes. Turn it off for each app in `System Settings` › `Privacy & Security` › `System & App Protection Override`. |
| **Icon** (recent use) | **No, neither by Melt nor by turning off the Live Activity.** macOS keeps it in the menu bar, even where it removes other items that don't fit. |

Apple marks the icon as one that users can't hide, as it's a privacy warning. That's why you can't drag it into a hidden section. It should go away when you lock your Mac, until an app uses the permission again. Other apps with the permission can make it appear too, not just Melt.

Clicks right next to the items don't show the hidden ones, as that's where macOS puts its indicators.

### How hiding Weather works

Weather's menu bar item belongs to a small background process (`WeatherMenu`) that is separate from the Weather app. Changing its setting isn't enough to hide or show the item right away, so Melt also stops and starts that process:

- **To hide it**, Melt turns Weather off in the menu bar settings and quits the process.
- **To show it**, Melt turns Weather back on and starts the process again. That's why it appears about half a second after the other items.

The Weather app itself and its widgets aren't touched. Melt brings the item back when it quits. If Melt crashes while Weather is hidden, open Melt again to get it back.

Melt could hide Weather without stopping it, by pushing it out of the menu bar with a blank item. That's faster, but macOS leaves a noticeable gap in the menu bar for as long as Weather is hidden, so Melt doesn't do it.

## Limitations

- **The icon for the recent use of System & App Protection Override can't be hidden**, as macOS doesn't allow it. See [above](#the-system--app-protection-override-indicator).
- **The clock and Control Center can't be turned off**, so hiding them takes a private part of macOS that has side effects. For as long as they're hidden, macOS also hides some indicators of its own. According to other projects that use the same mechanism, this includes Focus, AirDrop, Now Playing, Live Activities, and the **camera indicator**. Apps outside the Applications folder may lose their items. None of this applies if you leave both visible.
- Hidden items come back where they were, so they aren't always next to each other.
- macOS can only turn off all items of an app at once. To hide just some of them, Melt puts them at the left end of the menu bar, so they don't stay where they were.
- Weather takes about half a second longer than other items to appear. See [How hiding Weather works](#how-hiding-weather-works).
- Hidden items are turned off in `System Settings` › `Menu Bar` as well. Melt turns them back on when it quits. If it crashes, they stay off until you open Melt again, or turn them on yourself.
- macOS doesn't document how it stores these settings, so an update can break hiding at any time.

Melt has mostly been tested on a MacBook with a notch and macOS 27.0 and 27.3.1, without other displays.

## Automation

```sh
open melt://toggle                          # or show, hide
open "melt://show?section=always-hidden"
open "melt://profile?name=Work"
open melt://search
open melt://settings
```

The Shortcuts app has actions to show or hide a section, switch profiles, and click an item.

## Build

You need macOS 27 and Xcode 27.

```sh
git clone https://github.com/roundaboutluke/Melt.git
cd Melt
xcodebuild -project Ice.xcodeproj -scheme Melt -configuration Release -derivedDataPath build
ditto build/Build/Products/Release/Melt.app /Applications/Melt.app
```

macOS ties permissions to the signature of an app. By default, Melt is signed for local use only, so you have to [reset and grant permissions again](FREQUENT_ISSUES.md#melt-asks-for-permissions-that-are-already-granted) after each build. To avoid this, see [`Config/Signing.xcconfig`](Config/Signing.xcconfig).

### How it works

Melt hides items with the switches that macOS has for them in `System Settings` › `Menu Bar`, which take effect right away. macOS also remembers a position for each item, and looks at it when the item appears. So to move an item, Melt turns it off, changes the position, and turns it back on. [`MenuBarSwitches.swift`](Ice/MenuBar/Engine/MenuBarSwitches.swift) and [`PositionStore.swift`](Ice/MenuBar/Engine/PositionStore.swift) have the details.

Melt keeps a record of what it turned off. That way, it never turns on anything that you turned off yourself, and can clean up after a crash.

| Part | Location |
| --- | --- |
| Rules for layouts, profiles, and triggers, without any UI | [`Packages/MeltCore`](Packages/MeltCore) |
| Hiding, reading, and placing items | [`Ice/MenuBar/Engine`](Ice/MenuBar/Engine) |
| Keeping track of items | [`MenuBarItemManager.swift`](Ice/MenuBar/MenuBarItems/MenuBarItemManager.swift) |
| URLs and Shortcuts | [`Ice/Automation`](Ice/Automation) |

Run the tests with `swift test` in `Packages/MeltCore`.

### Automatic updates

Melt uses [Sparkle](https://sparkle-project.org) to update itself. Its feed is the file `appcast.xml` of the latest release on GitHub. Both the feed and the download have to be signed with the key that belongs to `SUPublicEDKey` in [`Info.plist`](Ice/Resources/Info.plist), so Melt refuses anything that was changed.

If you fork Melt, replace that key and `SUFeedURL` with your own.

### Releases

GitHub [builds and publishes](.github/workflows/release.yml) a release as soon as there is a new version on the `main` branch. To make one:

1. Change `MARKETING_VERSION` and increase `CURRENT_PROJECT_VERSION` in the Xcode project, for both configurations. The updater only looks at the latter.
2. Add a section for the version to [`CHANGELOG.md`](CHANGELOG.md).
3. Merge that into `main`.

This needs the repository secret `RELEASE_KEYS`, which [`package-release.sh`](Scripts/package-release.sh) describes. Keep a backup of it. Without the keys, existing copies of Melt can't update themselves anymore.

Releases are signed with a certificate that only exists for this purpose. It doesn't make macOS trust Melt, but it lets macOS recognize new versions, so permissions carry over.

## Credits

- [@roundaboutluke](https://github.com/roundaboutluke), who maintains Melt
- [Ice](https://github.com/jordanbaird/Ice) by Jordan Baird, which Melt is based on
- [Chest](https://github.com/boringbar/chest), whose research showed how macOS stores the switches and positions of items
- [Thaw](https://github.com/thaw-app/Thaw) and [Floe](https://github.com/ovidijusr/floe), whose work on macOS 27 showed how the clock and Control Center can be hidden

## License

Melt is available under the [GPL-3.0 license](LICENSE), like Ice.
