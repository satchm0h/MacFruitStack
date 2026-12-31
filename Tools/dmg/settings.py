# dmgbuild settings for the Fruit Stack installer window.
# Run through Tools/dmg/make-dmg.sh, which passes: app, background, icon.
# Icon positions match the layout drawn by `art-export dmg-background` (DMGArt in ArtExport).
import os.path

app = defines["app"]  # noqa: F821  (injected by dmgbuild)
appname = os.path.basename(app)

format = "UDZO"  # zlib-compressed, opens on every macOS version
filesystem = "HFS+"
size = None  # computed from contents

files = [app]
symlinks = {"Applications": "/Applications"}
icon = defines.get("icon")  # noqa: F821  volume icon (.icns)

hide_extension = [appname]
icon_locations = {
    appname: (170, 196),
    "Applications": (490, 196),
}

# Window: a fixed 660x420 pane with nothing but the art and two icons.
background = defines["background"]  # noqa: F821  multi-resolution TIFF (1x + 2x)
# Height includes the ~32 pt title bar so the full 420 pt background is visible.
window_rect = ((240, 160), (660, 452))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
sidebar_width = 0
show_icon_preview = False
include_icon_view_settings = True
include_list_view_settings = False

arrange_by = None
grid_offset = (0, 0)
grid_spacing = 100
scroll_position = (0, 0)
label_pos = "bottom"
text_size = 14
icon_size = 128
