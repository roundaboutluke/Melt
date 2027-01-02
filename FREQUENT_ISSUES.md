# Frequent Issues <!-- omit in toc -->

- [Melt's icon disappears](#melts-icon-disappears)
- [Melt asks for permissions that are already granted](#melt-asks-for-permissions-that-are-already-granted)
- [Melt shows app icons instead of pictures of the items](#melt-shows-app-icons-instead-of-pictures-of-the-items)
- [Nothing gets hidden](#nothing-gets-hidden)
- [An item can't be hidden or moved](#an-item-cant-be-hidden-or-moved)
- [The System & App Protection Override icon won't go away](#the-system--app-protection-override-icon-wont-go-away)
- [An item is still missing after Melt was removed](#an-item-is-still-missing-after-melt-was-removed)
- [Changing the spacing didn't affect an app](#changing-the-spacing-didnt-affect-an-app)

## Melt's icon disappears

If you hide the clock or Control Center, make sure that Melt is in the Applications folder. Otherwise, macOS hides its icon along with them.

To get to the settings without the icon, open Melt again, or run `open melt://settings` in Terminal.

## Melt asks for permissions that are already granted

Updates keep the permissions. But if you build Melt yourself, or switch between your own build and a release, macOS considers each build to be a different app. `System Settings` still shows Melt as turned on, but that only applies to the older build, and turning it off and on again doesn't help. Quit Melt, then remove the old permissions in Terminal:

```sh
tccutil reset Accessibility io.github.roundaboutluke.Melt
tccutil reset ScreenCapture io.github.roundaboutluke.Melt
```

Open Melt and grant the permissions again. [`Config/Signing.xcconfig`](Config/Signing.xcconfig) explains how to keep them between builds.

## Melt shows app icons instead of pictures of the items

Pictures need the optional Screen Recording permission, which you can grant in Melt's settings, under `Advanced`. If it's turned on in `System Settings`, but Melt says otherwise, see [above](#melt-asks-for-permissions-that-are-already-granted).

Melt can only take a picture of an item while it's visible. If a hidden item has no picture, turn off the Melt Bar and show your hidden items for a few seconds. Melt keeps the picture from then on.

## Nothing gets hidden

Look for a warning in Melt's settings, under `Menu Bar Layout`. Melt needs access to two files of macOS, which you can grant under `Advanced`. Make sure that no similar app is running, such as Ice, Thaw, or Bartender.

## An item can't be hidden or moved

macOS adds a switch for an app once it has shown one of its items, and Melt can only hide items that have one. If Melt says that macOS can't hide an item yet, log out and back in. This can also happen if you moved the app to another folder.

macOS doesn't allow the clock and Control Center to be moved.

## The System & App Protection Override icon won't go away

macOS 27.3 shows a Live Activity while an app uses this permission, and an icon for a while after. Other apps can cause this too, not just Melt.

- **The Live Activity** can be turned off for each app in `System Settings` › `Privacy & Security` › `System & App Protection Override`.
- **The icon** can be dragged into a hidden section in Melt's settings. It's a privacy notice from macOS, so you won't see anymore that an app has used the permission. If you leave it visible, it should go away when you lock your Mac, until an app uses the permission again.

Melt only uses the permission when it has to: when it opens, when you first show hidden icons or your apps have changed, when you ⌘-drag icons, and in the Melt Bar, search, and settings.

## An item is still missing after Melt was removed

Melt turns all items back on when it quits. If it couldn't, for example because it crashed, go to `System Settings` › `Menu Bar` and turn the item on there.

## Changing the spacing didn't affect an app

Apps only use the new spacing after they have been reopened. Melt asks them to quit, but never forces them to, as you could lose unsaved work. Reopen the apps that Melt lists, or log out and back in.
