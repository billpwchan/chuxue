# dmgbuild settings for the release disk image; scripts/build.sh --release passes app and background.
format = "UDZO"
files = [defines["app"]]  # noqa: F821
symlinks = {"Applications": "/Applications"}
icon_locations = {"Chuxue.app": (170, 196), "Applications": (470, 196)}
background = defines["background"]  # noqa: F821
window_rect = ((200, 640), (640, 448))
default_view = "icon-view"
show_icon_preview = False
icon_size = 112
text_size = 13
