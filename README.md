<div align="center">
    <img src="Ice/Resources/Assets.xcassets/AppIcon.appiconset/icon_256x256.png" width=200 height=200>
    <h1>Melt</h1>
</div>

Melt tidies up your menu bar. It hides the icons you don't need all the time, and brings them back when you do. It's free, open source, and made for macOS 27.

Melt is a fork of [Ice](https://github.com/jordanbaird/Ice) by Jordan Baird, maintained by [@roundaboutluke](https://github.com/roundaboutluke). It stays close to Ice's original code and style, and only changes what macOS 27 or a new feature calls for.

> [!WARNING]
> Melt is still in alpha, so expect some rough edges.

## Features

- **Hide icons** in a hidden or always-hidden section, and show them with a click, hover, or scroll
- **Arrange them your way** in Melt's settings, or by ⌘-dragging them in the menu bar
- **Melt Bar** shows hidden icons below the menu bar, which is handy if you have a notch. You can limit it to your built-in or smaller displays
- **New icons** go straight to the section you choose
- **Search** for icons and open them from the keyboard
- **Profiles and triggers** switch layouts based on apps, battery, displays, or time
- **Hotkeys, Shortcuts actions, and [URLs](CONTRIBUTING.md#urls)** for automation
- **Styling**, with tint, shadow, borders, spacers, and item spacing
- **Export and import** your settings

## Install

1. Download the [latest release](https://github.com/roundaboutluke/Melt/releases/latest), unzip it, and move Melt to your **Applications** folder.
2. Open Melt. macOS will say it can't verify the app, because Melt isn't notarized by Apple.
3. Go to `System Settings` › `Privacy & Security`, scroll down, and click **Open Anyway**. You only have to do this once.

Quit Ice, Bartender, or similar apps first, as they'd get in each other's way. Melt can update itself from then on.

## Permissions

Melt walks you through these when you first open it.

| Permission | Why |
| --- | --- |
| Accessibility, called **System & App Protection Override** since macOS 27.3 | To see and click icons |
| Two macOS settings files, which Melt asks you to choose | To hide and arrange icons |
| Screen Recording (optional) | To show what icons really look like, and match the menu bar's color |

On macOS 27.3, add Melt yourself: go to `System Settings` › `Privacy & Security` › `System & App Protection Override`, click **+**, choose Melt, then **Override System Protections**.

## Good to know

- **The System & App Protection Override icon can be hidden** like any other. macOS shows it after an app has used that permission, so once it's hidden, you won't see that anymore. Melt doesn't touch the Live Activity that can come before it. [More about this](FREQUENT_ISSUES.md#the-system--app-protection-override-icon-wont-go-away)
- **Hiding the clock or Control Center can hide other things too**, such as Live Activities and the **camera indicator**. Leave both visible to avoid this. From macOS 27.4, only Apple's own apps can hide them.
- **Weather takes about half a second to come back**, as Melt has to restart it.
- **Hiding only some icons of an app** moves them to the left end of the menu bar.
- **If Melt crashes**, open it again to get your hidden icons back.

Melt has mostly been tested on a MacBook with a notch, without other displays. Something not working? See [Frequent Issues](FREQUENT_ISSUES.md).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for how to build Melt and how it works.

## Credits

- [Ice](https://github.com/jordanbaird/Ice) by Jordan Baird, which Melt is based on
- [Chest](https://github.com/boringbar/chest), which worked out how macOS 27 stores its menu bar settings

Melt is available under the [GPL-3.0 license](LICENSE), like Ice.
