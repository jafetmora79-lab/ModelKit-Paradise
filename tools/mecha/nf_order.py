"""NEURAL FRAME stage 6: assembly order. Runs tools/dino/order.py (take the kit apart one connector at a time) on the
connected parts.   python -I tools/mecha/nf_order.py <conn_dir>   (needs the bpy module)"""
import sys, os, runpy
import bpy
D = os.path.abspath(sys.argv[1])
bpy.ops.wm.open_mainfile(filepath=os.path.join(D, "parts.blend"))
sys.argv = ["order.py", "--", os.path.join(D, "report.json")]
runpy.run_path(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "dino", "order.py"), run_name="__main__")
