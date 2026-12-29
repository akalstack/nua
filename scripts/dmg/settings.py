# The window of the disk image, for dmgbuild. scripts/dmg/make.sh gives it the app and the picture.
import os

app = defines["app"]  # noqa: F821
format = "ULMO"
filesystem = "APFS"
files = [app]
symlinks = {"Applications": "/Applications"}
# The icon is the one of the app, whichever it has.
icon = os.path.join(app, "Contents/Resources/Selancar.icns")
background = defines["picture"]  # noqa: F821

# The picture is 420 high, and the title bar comes on top of it.
window_rect = ((240, 160), (660, 452))
default_view = "icon-view"
show_status_bar = show_tab_view = show_toolbar = show_pathbar = show_sidebar = False
include_icon_view_settings = "auto"
arrange_by = None
icon_size = 128
text_size = 13
label_pos = "bottom"
# The arrow of picture.swift is at the same height.
icon_locations = {"Selancar.app": (170, 180), "Applications": (490, 180)}
# No hide_extensions: it writes a mark on the app, and then the app is not as it was signed. Finder hides ".app" anyway.
