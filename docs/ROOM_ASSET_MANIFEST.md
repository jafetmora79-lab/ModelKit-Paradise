# Room asset manifest

Units: 1 unit = 1 cm, Y up, game desktop plane at y=0, room floor at y=-75.

Drop a GLB at `assets/room/<id>.glb`: the room loads it instead of the placeholder, scales it uniformly to fit the listed size (largest fitting scale) and puts its bottom centre at the slot origin. No code changes are needed. Orientation: glTF front is +Z; the room turns it to face the player.

No Meshy credits are used by the game; the placeholders are procedural.

## `workbench_body` - Hobby workbench (carcass, top edge, drawer pedestals, knee shelf)

| | |
|---|---|
| Size W x D x H (cm) | 128 x 88 x 75 |
| Orientation | Front faces +Z, Y up, origin at bottom centre; the top surface is at the height given (75) and the game's desk plane sits exactly on it |
| Function | Carries the playable desktop. Two 3-drawer pedestals plus a centre knee shelf. Drawers may stay closed models. |
| Collision | none (the desktop collision is built in code, Workbench.HALF_X/HALF_Z) |
| Independently movable parts | optional: 6 drawers as separate nodes named Drawer_1..6 (pull along +Z) |
| Used in the room | Under the desk plane; room centre |
| Reference | supplied desk image |

## `workbench_hutch` - Desk hutch (rear organiser with cubbies and small drawers)

| | |
|---|---|
| Size W x D x H (cm) | 124 x 16 x 24 |
| Orientation | Front faces +Z, Y up, origin at bottom centre; stands on the rear ledge of the desk |
| Function | Back-edge organiser. Disable this slot (enabled:false) if the workbench GLB already includes its hutch. |
| Collision | none |
| Independently movable parts | optional: small drawers Drawer_a.. |
| Used in the room | Rear edge of the desktop, z 36..52 |
| Reference | supplied desk image |

## `desk_lamp` - Adjustable desk lamp (articulated, spring arm, dome shade)

| | |
|---|---|
| Size W x D x H (cm) | 30 x 50 x 55 |
| Orientation | Front faces +Z, Y up, origin at bottom centre; base disc on the desk |
| Function | Warm bulb glow; the game keeps a SpotLight3D aimed at the mat |
| Collision | three boxes (base, post, head), already built in code from the mesh |
| Independently movable parts | optional: Arm_Lower, Arm_Upper, Shade as separate nodes for future posing |
| Used in the room | Right of the mat on the desk. NOT yet wired to this slot: the game still uses assets/props/lamp.glb |
| Reference | supplied lamp image |

## `office_chair` - Leather office chair (headrest, armrests, five-star base)

| | |
|---|---|
| Size W x D x H (cm) | 66 x 66 x 112 |
| Orientation | Front faces +Z, Y up, origin at bottom centre; seat faces the desk |
| Function | Decor; seen when the camera looks from the side |
| Collision | none |
| Independently movable parts | none |
| Used in the room | Left front of the desk, pushed slightly out |
| Reference | supplied chair image |

## `wall_shelf` - Wall shelf with brackets (two instances)

| | |
|---|---|
| Size W x D x H (cm) | 90 x 18 x 4 |
| Orientation | Front faces +Z, Y up, origin at bottom centre |
| Function | Holds paint jars, reference books, small display items |
| Collision | none |
| Independently movable parts | none |
| Used in the room | Back wall above the desk at 40 cm and 64 cm |
| Reference | - |

## `paint_rack` - Paint bottle rack (tiered, 24 bottles)

| | |
|---|---|
| Size W x D x H (cm) | 44 x 10 x 30 |
| Orientation | Front faces +Z, Y up, origin at bottom centre |
| Function | Shows the paint colours; later the paint choice can highlight the bottle |
| Collision | none |
| Independently movable parts | optional: bottles as Bottle_01..24 |
| Used in the room | On the upper wall shelf |
| Reference | - |

## `tool_pegboard` - Tool pegboard with organiser (nippers, tweezers, knives, files, brushes)

| | |
|---|---|
| Size W x D x H (cm) | 64 x 3 x 46 |
| Orientation | Front faces +Z, Y up, origin at bottom centre |
| Function | Tool storage backdrop |
| Collision | none |
| Independently movable parts | none |
| Used in the room | Back wall, right of the shelves |
| Reference | - |

## `display_cabinet` - Glass-front display cabinet, 4 shelves, interior light strip

| | |
|---|---|
| Size W x D x H (cm) | 72 x 32 x 120 |
| Orientation | Front faces +Z, Y up, origin at bottom centre; glass doors in front |
| Function | Shows completed models. Needs 4 shelf surfaces with Marker3D children named ModelSlot_1..N at shelf centres (cm, Y up) |
| Collision | none |
| Independently movable parts | doors (Door_L, Door_R) optional |
| Used in the room | Back wall, left of the desk. Larger cabinet is a career unlock |
| Reference | - |

## `storage_drawers` - Tall storage drawer unit (3-5 drawers)

| | |
|---|---|
| Size W x D x H (cm) | 44 x 40 x 96 |
| Orientation | Front faces +Z, Y up, origin at bottom centre |
| Function | Kit and supplies storage (visual; boxes still use the desk) |
| Collision | none |
| Independently movable parts | optional drawers |
| Used in the room | Right of the desk against the back wall |
| Reference | - |

## `photo_corner` - Photography corner (small table, light tent, tripod with camera)

| | |
|---|---|
| Size W x D x H (cm) | 70 x 60 x 90 |
| Orientation | Front faces +Z, Y up, origin at bottom centre |
| Function | Where photography happens; the studio view stays the capture scene |
| Collision | none |
| Independently movable parts | none |
| Used in the room | Right side of the room |
| Reference | - |

## `window` - Window with frame and sill

| | |
|---|---|
| Size W x D x H (cm) | 96 x 6 x 110 |
| Orientation | Front faces +Z, Y up, origin at bottom centre; looks into the room (+Z faces the room interior along +X wall normal after yaw) |
| Function | Daylight source; the glass pane takes its colour from the atmosphere preset (day / evening / rain) |
| Collision | none |
| Independently movable parts | none |
| Used in the room | Left wall |
| Reference | - |

## `floor_rug` - Floor rug

| | |
|---|---|
| Size W x D x H (cm) | 220 x 150 x 1 |
| Orientation | Flat on the floor, Y up |
| Function | Decor |
| Collision | none |
| Independently movable parts | none |
| Used in the room | Under the desk and chair |
| Reference | - |
