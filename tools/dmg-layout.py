"""Writes the .DS_Store that tells Finder how to show the installer: window size, background and icon places.

Doing it by hand means Finder doesn't have to be scripted, so making a release needs no permission.
Usage: dmg-layout.py <mounted volume> <background, inside the volume>
"""
import ctypes, plistlib, struct, sys

volume, background = sys.argv[1:3]
WINDOW, ICON = (640, 400), 128
PLACES = {"Dancify.app": (170, 190), "Applications": (470, 190)}


def alias(path):
    """An alias record, which is how Finder remembers the background picture."""
    cs = ctypes.CDLL("/System/Library/Frameworks/CoreServices.framework/CoreServices")
    for name in ("FSPathMakeRef", "FSNewAlias", "GetAliasSize"):
        getattr(cs, name)
    cs.GetAliasSize.restype, cs.GetAliasSize.argtypes = ctypes.c_long, [ctypes.c_void_p]
    cs.FSNewAlias.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p]
    refs = []
    for p in (volume, path):
        ref = ctypes.create_string_buffer(80)
        assert cs.FSPathMakeRef(p.encode(), ref, None) == 0, p
        refs.append(ref)
    handle = ctypes.c_void_p()
    assert cs.FSNewAlias(refs[0], refs[1], ctypes.byref(handle)) == 0
    return ctypes.string_at(ctypes.cast(handle, ctypes.POINTER(ctypes.c_void_p))[0], cs.GetAliasSize(handle))


def record(name, key, kind, data):
    return struct.pack(">I", len(name)) + name.encode("utf-16-be") + key + kind + data


def blob(data):
    return struct.pack(">I", len(data)) + data


def plist(d):
    return blob(plistlib.dumps(d, fmt=plistlib.FMT_BINARY))


window = {"ShowStatusBar": False, "ShowToolbar": False, "ShowTabView": False, "ShowPathbar": False, "ShowSidebar": False, "ContainerShowSidebar": False,
          "PreviewPaneVisibility": False, "SidebarWidth": 0, "WindowBounds": "{{360, 260}, {%d, %d}}" % (WINDOW[0], WINDOW[1] + 28)}
icons = {"viewOptionsVersion": 1, "backgroundType": 2, "backgroundImageAlias": alias(background), "backgroundColorRed": 1.0, "backgroundColorGreen": 1.0, "backgroundColorBlue": 1.0,
         "gridOffsetX": 0.0, "gridOffsetY": 0.0, "gridSpacing": 100.0, "arrangeBy": "none", "showIconPreview": True, "showItemInfo": False, "labelOnBottom": True,
         "textSize": 14.0, "iconSize": float(ICON), "scrollPositionX": 0.0, "scrollPositionY": 0.0}
records = [record(".", b"bwsp", b"blob", plist(window)), record(".", b"icvp", b"blob", plist(icons)), record(".", b"vSrn", b"long", struct.pack(">I", 1))]
for name in sorted(PLACES, key=str.lower):
    records.append(record(name, b"Iloc", b"blob", blob(struct.pack(">IIII", *PLACES[name], 0xFFFFFFFF, 0xFFFF0000))))

# One leaf of a B-tree inside a buddy allocator. Offsets count from the fourth byte of the file.
leaf = struct.pack(">II", 0, len(records)) + b"".join(records)
LEAF = 13
assert len(leaf) <= 1 << LEAF
tree = struct.pack(">IIIII", 2, 0, len(records), 1, 0x1000)
blocks = [0x800 | 11, 0x20 | 5, (1 << LEAF) | LEAF]
info = struct.pack(">II", len(blocks), 0) + struct.pack(">256I", *blocks, *[0] * (256 - len(blocks)))
info += struct.pack(">I", 1) + b"\x04DSDB" + struct.pack(">I", 1)
for k in range(32):
    free = [1 << k] if k in (6, 7, 8, 9, 10, 12) or LEAF < k < 31 else []
    info += struct.pack(">I", len(free)) + b"".join(struct.pack(">I", f) for f in free)
out = bytearray(2 << LEAF)
out[0:16] = b"Bud1" + struct.pack(">III", 0x800, 0x800, 0x800)
out[0x20:0x20 + len(tree)] = tree
out[0x800:0x800 + len(info)] = info
out[1 << LEAF:(1 << LEAF) + len(leaf)] = leaf
with open(volume + "/.DS_Store", "wb") as f:
    f.write(struct.pack(">I", 1) + out)
