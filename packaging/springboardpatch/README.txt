SpringBoardPatch for Winter Glass Core 1.0.0 on rootless iOS 16
Copyright Winter Glass contributors. GPL-3.0-or-later.

When no module plist is installed, dpkg keeps the WinterGlass library outside
the tweak loader directory. Installing a module restores regular Winter Glass
behavior after SpringBoard restarts. Removing the last module parks Core again.
Uninstalling this patch restores the vendor's layout if Core is still installed.
