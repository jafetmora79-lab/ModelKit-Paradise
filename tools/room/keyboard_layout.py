# Full-size ANSI layout in key units, shared by the legend atlas and the Blender model.
# (legend, x, y, w, h, tone)  x from the left edge, y from the back (F row) edge; tone: "d" dark, "s" silver, "l" light (space bar)
KEYS = []
def _row(y, x, items):
    for it in items:
        label, w, tone = (it + (None,))[:3] if len(it) == 2 else it
        KEYS.append((label, x, y, w, 1.0, tone or "s"))
        x += w
_row(0, 0, [("Esc", 1)])
_row(0, 2, [("F1", 1), ("F2", 1), ("F3", 1), ("F4", 1)])
_row(0, 6.5, [("F5", 1, "d"), ("F6", 1, "d"), ("F7", 1, "d"), ("F8", 1, "d")])
_row(0, 11, [("F9", 1), ("F10", 1), ("F11", 1), ("F12", 1)])
_row(0, 15.25, [("PrtSc", 1, "d"), ("ScrLk", 1, "d"), ("Pause", 1, "d")])
_row(1.25, 0, [("~\n`", 1), ("!\n1", 1), ("@\n2", 1), ("#\n3", 1), ("$\n4", 1), ("%\n5", 1), ("^\n6", 1), ("&\n7", 1), ("*\n8", 1), ("(\n9", 1), (")\n0", 1), ("_\n-", 1), ("+\n=", 1), ("<BKSP>", 2, "d")])
_row(2.25, 0, [("Tab", 1.5, "d")] + [(c, 1) for c in "QWERTYUIOP"] + [("{\n[", 1), ("}\n]", 1), ("|\n\\", 1.5)])
_row(3.25, 0, [("Caps Lock", 1.75, "d")] + [(c, 1) for c in "ASDFGHJKL"] + [(":\n;", 1), ("\"\n'", 1), ("Enter", 2.25, "d")])
_row(4.25, 0, [("Shift", 2.25, "d")] + [(c, 1) for c in "ZXCVBNM"] + [("<\n,", 1), (">\n.", 1), ("?\n/", 1), ("Shift", 2.75, "d")])
_row(5.25, 0, [("Ctrl", 1.25, "d"), ("Win", 1.25, "d"), ("Alt", 1.25, "d"), ("", 6.25, "l"), ("Alt", 1.25, "d"), ("Fn", 1.25, "d"), ("Menu", 1.25, "d"), ("Ctrl", 1.25, "d")])
_row(1.25, 15.25, [("Insert", 1, "d"), ("Home", 1, "d"), ("PgUp", 1, "d")])
_row(2.25, 15.25, [("Delete", 1, "d"), ("End", 1, "d"), ("PgDn", 1, "d")])
_row(4.25, 16.25, [("<UP>", 1)])
_row(5.25, 15.25, [("<LEFT>", 1), ("<DOWN>", 1), ("<RIGHT>", 1)])
_row(1.25, 18.5, [("Num\nLock", 1, "d"), ("/", 1, "d"), ("*", 1, "d"), ("-", 1, "d")])
_row(2.25, 18.5, [("7\nHome", 1), ("8\n<UP>", 1), ("9\nPgUp", 1)])
_row(3.25, 18.5, [("4\n<LEFT>", 1), ("5", 1), ("6\n<RIGHT>", 1)])
_row(4.25, 18.5, [("1\nEnd", 1), ("2\n<DOWN>", 1), ("3\nPgDn", 1)])
_row(5.25, 18.5, [("0\nIns", 2), (".\nDel", 1)])
KEYS.append(("+", 21.5, 2.25, 1.0, 2.0, "d"))
KEYS.append(("Enter", 21.5, 4.25, 1.0, 2.0, "d"))

TONES = {"d": (48, 51, 57), "s": (128, 132, 139), "l": (182, 186, 192)}
UNIT_PX = 72
ATLAS = 1024


def packed():
    """Atlas rectangle (x, y, w, h) in pixels for every key."""
    out, x, y, rowh = [], 0, 0, 0
    for k in KEYS:
        w, h = int(k[3] * UNIT_PX), int(k[4] * UNIT_PX)
        if x + w > ATLAS:
            x, y, rowh = 0, y + rowh + 2, 0
        out.append((x, y, w, h))
        x += w + 2
        rowh = max(rowh, h)
    assert y + rowh <= ATLAS
    return out
