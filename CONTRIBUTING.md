# Contributing

## Build

You need macOS 27 and Xcode 27.

```sh
git clone https://github.com/roundaboutluke/Melt.git
cd Melt
xcodebuild -project Ice.xcodeproj -scheme Melt -configuration Release -derivedDataPath build
ditto build/Build/Products/Release/Melt.app /Applications/Melt.app
```

You have to [grant permissions again](FREQUENT_ISSUES.md#melt-asks-for-permissions-that-are-already-granted) after each build, unless you sign Melt with your own team. See [`Config/Signing.xcconfig`](Config/Signing.xcconfig).

Run the tests with `swift test` in `Packages/MeltCore`, and check the style with `swiftlint --strict`.

## Code style

Melt stays close to [Ice](https://github.com/jordanbaird/Ice), so that its code remains familiar and fixes can move between the two:

- Keep the names and structure of Ice's code, such as `IceBar`, even if the app calls it Melt Bar.
- Change only what you need to, and prefer the way Ice already does something.
- Write short functions and comments, and document each member like the code around it.

## How it works

Melt hides icons with the switches that macOS has for them in `System Settings` › `Menu Bar`. macOS also remembers a position for each icon, but only looks at it when the icon appears. So to move one, Melt turns it off, changes the position, and turns it back on.

Melt keeps a record of what it turned off. That way, it never turns on anything you turned off yourself, and can clean up after a crash.

There are a few exceptions:

- **Some icons of an app:** macOS can only turn off all of them. To hide just some, Melt moves them to the left end, and adds a blank item that pushes them out of the menu bar.
- **Weather** comes from a background process, `WeatherMenu`, that Melt has to stop and start. A blank item would be faster, but leaves a visible gap.
- **The clock and Control Center** have no switch. Hiding them takes a private part of macOS that affects some indicators as well, and that is reserved for Apple's own apps from macOS 27.4.
- **The System & App Protection Override icon** isn't listed in System Settings. Melt adds a switch for it once you hide it.

| Part | Location |
| --- | --- |
| Rules for layouts, profiles, and triggers, without any UI | [`Packages/MeltCore`](Packages/MeltCore) |
| Hiding, reading, and placing icons | [`Ice/MenuBar/Engine`](Ice/MenuBar/Engine) |
| Keeping track of icons | [`MenuBarItemManager.swift`](Ice/MenuBar/MenuBarItems/MenuBarItemManager.swift) |
| URLs and Shortcuts | [`Ice/Automation`](Ice/Automation) |

## URLs

```sh
open melt://toggle                          # or show, hide
open "melt://show?section=always-hidden"
open "melt://profile?name=Work"
open melt://search
open melt://settings
```

## Releases

For the maintainer: merging a new version into `main` [publishes it](.github/workflows/release.yml).

1. Change `MARKETING_VERSION` and increase `CURRENT_PROJECT_VERSION` in the Xcode project.
2. Describe the changes in [`CHANGELOG.md`](CHANGELOG.md).
3. Merge into `main`.

[`package-release.sh`](Scripts/package-release.sh) explains the signing keys. If you fork Melt, use your own, and change `SUFeedURL` and `SUPublicEDKey` in [`Info.plist`](Ice/Resources/Info.plist).
