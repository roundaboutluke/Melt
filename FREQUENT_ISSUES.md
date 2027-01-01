# Frequent Issues <!-- omit in toc -->

- [Melt's icon disappears](#melts-icon-disappears)
- [Melt asks for permissions that are already granted](#melt-asks-for-permissions-that-are-already-granted)
- [Melt shows app icons instead of pictures of the items](#melt-shows-app-icons-instead-of-pictures-of-the-items)
- [Nothing gets hidden](#nothing-gets-hidden)
- [An item can't be hidden or moved](#an-item-cant-be-hidden-or-moved)
- [Changing the spacing didn't affect an app](#changing-the-spacing-didnt-affect-an-app)

## Melt's icon disappears

If you hide the clock or Control Center, make sure that Melt is in the Applications folder. Otherwise, macOS hides its icon along with them.

To get to the settings without the icon, open Melt again, or run `open melt://settings` in Terminal.

## Melt asks for permissions that are already granted

If you build Melt yourself, macOS considers each build to be a different app. `System Settings` still shows Melt as turned on, but that only applies to the older build, and turning it off and on again doesn't help. Quit Melt, then remove the old permissions in Terminal:

```sh
tccutil reset Accessibility io.github.roundaboutluke.Melt
tccutil reset ScreenCapture io.github.roundaboutluke.Melt
```

Open Melt and grant the permissions again. [`Config/Signing.xcconfig`](Config/Signing.xcconfig) explains how to keep them between builds.

## Melt shows app icons instead of pictures of the items

Pictures need the optional Screen Recording permission, which you can grant in Melt's settings, under `Advanced`. If it's turned on in `System Settings`, but Melt says otherwise, see [above](#melt-asks-for-permissions-that-are-already-granted).

Melt can only take a picture of an item while it's visible. If a hidden item has no picture, turn off the Melt Bar and show your hidden items for a few seconds. Melt keeps the picture from then on.

## Nothing gets hidden

Look for a warning in Melt's settings, under `Menu Bar Layout`. Make sure that no similar app is running, such as Ice, Thaw, or Bartender.

## An item can't be hidden or moved

macOS doesn't allow the clock and Control Center to be moved. Other items can't be moved if their app prevents it, or if it's busy.

Melt moves an item by dragging it, so it may fail if you use the mouse at the same time. Try again, or hold ⌘ Command and drag the item yourself. Hidden items have to be to the left of the visible ones, and always-hidden items to the left of those.

## Changing the spacing didn't affect an app

Apps only use the new spacing after they have been reopened. Melt asks them to quit, but never forces them to, as you could lose unsaved work. Reopen the apps that Melt lists, or log out and back in.
