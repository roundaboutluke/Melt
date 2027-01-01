<div align="center">
    <img src="Ice/Assets.xcassets/AppIcon.appiconset/icon_256x256.png" width=200 height=200>
    <h1>Melt</h1>
</div>

Melt is a free and open source menu bar manager for macOS 27. It hides the menu bar items you don't need all the time, and brings them back when you do.

It is maintained by [@roundaboutluke](https://github.com/roundaboutluke), and is a fork of [Ice](https://github.com/jordanbaird/Ice) by Jordan Baird. In macOS 27, menu bar items are no longer windows, which is what Ice and most similar apps relied on. Melt replaces that part with an engine built for macOS 27.

> [!WARNING]
> Melt is an alpha version. See [Limitations](#limitations) for what to expect.

## Features

- Hidden and always-hidden sections, arranged by drag and drop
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

There is no download yet, so [build it yourself](#build). Then move Melt to the **Applications** folder. This is not optional: if Melt runs from anywhere else, macOS hides its icon together with the other items.

If you used Ice 0.11.13 or later, Melt takes over your settings the first time it runs. You need to sort your items into sections again.

Quit Ice, Bartender, and similar apps, as only one of them can control the menu bar at a time.

## Permissions

| Permission | | Used for |
| --- | --- | --- |
| Accessibility | Required | Reading, clicking, and moving items |
| Screen Recording | Optional | Showing pictures of items instead of app icons, and matching the color of the menu bar |

## Limitations

Melt hides items using a private part of macOS, as there is no public way to do it. It works by telling macOS which items may be shown. This has consequences that Melt can't change:

- **All items of an app are hidden together.**
- **While anything is hidden, macOS also hides some indicators of its own.** According to other projects that use the same mechanism, this includes Focus, AirDrop, Now Playing, Live Activities, and the **camera indicator**. If you rely on that indicator, don't hide any items.
- **Notification Center** doesn't open from the clock while items are hidden. Melt works around it by showing all items for as long as Notification Center is open.
- A macOS update can break hiding at any time. If it does, or if Melt quits or crashes, all items are shown.
- Apps outside the Applications folder may lose their items while others are hidden.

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

| Part | Location |
| --- | --- |
| Rules for layouts, profiles, and triggers, without any UI | [`Packages/MeltCore`](Packages/MeltCore) |
| Hiding, reading, and dragging items | [`Ice/MenuBar/Engine`](Ice/MenuBar/Engine) |
| Keeping track of items | [`MenuBarItemManager.swift`](Ice/MenuBar/MenuBarItems/MenuBarItemManager.swift) |
| URLs and Shortcuts | [`Ice/Automation`](Ice/Automation) |

Run the tests with `swift test` in `Packages/MeltCore`.

### Automatic updates

Melt includes [Sparkle](https://sparkle-project.org), but updates are off until there is somewhere to get them from. To turn them on, add `SUFeedURL` and `SUPublicEDKey` to [`Info.plist`](Ice/Resources/Info.plist).

## Credits

- [@roundaboutluke](https://github.com/roundaboutluke), who maintains Melt
- [Ice](https://github.com/jordanbaird/Ice) by Jordan Baird, which Melt is based on
- [Thaw](https://github.com/thaw-app/Thaw) and [Floe](https://github.com/ovidijusr/floe), whose work on macOS 27 showed how items can be hidden

## License

Melt is available under the [GPL-3.0 license](LICENSE), like Ice.
