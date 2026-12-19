"""Finder layout for dmgbuild, invoked from the repository root."""

format = "UDZO"
files = [defines["app"]]
symlinks = {"Applications": "/Applications"}
icon = "Branding/CamMyMac.icns"
background = "Branding/Installer.png"
window_rect = ((150, 150), (640, 400))
icon_locations = {"CamMyMac.app": (164, 202), "Applications": (476, 202)}
icon_size = 100
text_size = 13
