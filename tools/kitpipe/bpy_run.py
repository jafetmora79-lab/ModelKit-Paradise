"""Run a kitpipe script inside Blender's Python with the scipy shim:
  blender -b -P tools/kitpipe/bpy_run.py -- <script.py> [script args...]
(kitpipe.py / kit_build.py read their own arguments after "--")."""
import os, sys, runpy
here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(here, "shim"))
sys.path.insert(0, here)
args = sys.argv[sys.argv.index("--") + 1:]
script = args[0]
sys.argv = [script, "--"] + args[1:]
runpy.run_path(os.path.join(here, script), run_name="__main__")
