#!/bin/sh
# One command: rebuild the painting data of every kit that has data but no longer matches its geometry or texture.
#   GODOT=/path/to/godot tools/paint/regenerate.sh            (a GPU window opens for the bake)
#   GODOT=/path/to/godot tools/paint/regenerate.sh wolf lion   (force these kits)
cd "$(dirname "$0")/../.." || exit 1
if [ $# -gt 0 ]; then exec tools/paint/rollout.sh "$@"; else exec tools/paint/rollout.sh --stale; fi
