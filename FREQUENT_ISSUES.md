# Frequent Issues <!-- omit in toc -->

- [Melt's icon disappears](#melts-icon-disappears)
- [Melt asks for the Accessibility permission again](#melt-asks-for-the-accessibility-permission-again)
- [Melt shows app icons instead of pictures of the items](#melt-shows-app-icons-instead-of-pictures-of-the-items)
- [Nothing gets hidden](#nothing-gets-hidden)
- [An item can't be hidden or moved](#an-item-cant-be-hidden-or-moved)
- [Changing the spacing didn't affect an app](#changing-the-spacing-didnt-affect-an-app)

## Melt's icon disappears

Make sure that Melt is in the Applications folder. Otherwise, macOS hides its icon along with the other items.

To get to the settings without the icon, open Melt again, or run `open melt://settings` in Terminal.

## Melt asks for the Accessibility permission again

This happens if you build Melt yourself, as macOS considers each build to be a different app. Remove Melt from the list in `System Settings` > `Privacy & Security` > `Accessibility`, then add it again. [`Config/Signing.xcconfig`](Config/Signing.xcconfig) explains how to avoid this.

## Melt shows app icons instead of pictures of the items

Pictures need the optional Screen Recording permission, which you can grant in Melt's settings, under `Advanced`. If Melt is already turned on in `System Settings`, but its own settings say otherwise, the permission belongs to an older build. Remove Melt from the list, then grant the permission again.

Melt can only take a picture of an item while it's visible, so show your hidden items once after granting the permission.

## Nothing gets hidden

Look for a warning in Melt's settings, under `Menu Bar Layout`. Make sure that no similar app is running, such as Ice, Thaw, or Bartender.

## An item can't be hidden or moved

macOS decides which items can be hidden, and doesn't allow some of its own to be moved. If the layout editor doesn't accept an item, Melt can't change it.

## Changing the spacing didn't affect an app

Apps only use the new spacing after they have been reopened. Melt asks them to quit, but never forces them to, as you could lose unsaved work. Reopen the apps that Melt lists, or log out and back in.
