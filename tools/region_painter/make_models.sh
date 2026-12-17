#!/bin/sh
# The painter loads base64 copies of the source models (not committed). Run from this folder.
base64 -w0 ../../source/meshy/rhino.glb > rhino.glb.b64.txt
base64 -w0 ../../source/meshy/wolf.glb > wolf.glb.b64.txt
base64 -w0 ../../source/meshy/lobster.glb > lobster.glb.b64.txt
base64 -w0 ../../source/meshy/scorpion.glb > scorpion.glb.b64.txt
base64 -w0 ../../source/meshy/cheetah.glb > cheetah.glb.b64.txt
echo "done - open index.html through any static server (python3 -m http.server)"
