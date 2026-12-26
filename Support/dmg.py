# How the disk image looks. Read by dmgbuild, see Scripts/make-dmg.sh.
app = defines["app"]  # noqa: F821
format = "UDZO"
filesystem = "HFS+"
files = [(app, "Loudmouth.app")]
symlinks = {"Applications": "/Applications"}
background = "Support/dmg-background.png"  # and the @2x one beside it
window_rect = ((200, 200), (560, 400))  # with the title bar
default_view = "icon-view"
show_status_bar = show_tab_view = show_toolbar = show_pathbar = show_sidebar = False
icon_size = 112
text_size = 13
icon_locations = {"Loudmouth.app": (150, 140), "Applications": (410, 140)}
