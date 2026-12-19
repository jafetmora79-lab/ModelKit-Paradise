"""Single source of truth for the connector pairs of the Phase 2A parts (master units, 1.0 = rhino length; rhino = 10 kit units).
Both sides of every pair are built from these numbers. clearance = per-side radial gap of a receiver."""
CLEAR = 0.0004
# Plate (01) -> Hip housing cap (02): two round pegs on the plate's flat underside, insertion axis -Z (plate lowered onto the housing)
PLATE_SEAT_Z = -0.0515
PLATE_PEGS = [(0.391, 0.182), (0.411, 0.182)]      # x, y
PLATE_PEG_R, PLATE_PEG_LEN = 0.0075, 0.013
PLATE_SEAT_BOX = ((0.376, 0.422), (0.168, 0.200))  # x range, y range of the flat seat pad on the plate / seat on the housing cap

# Band (04) -> Hip housing (02): blade tab on the housing front-top enters the open lower end of the band.
# Insertion axis = lower band segment axis (from spine, see part04_band.tab_geometry), band is lowered onto the tab.
BAND_TAB_LEN_IN, BAND_TAB_LEN_OUT = 0.022, 0.026     # how far the tab root is buried in the housing wall / how far it enters the band
