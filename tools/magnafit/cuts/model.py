"""model selection for the cut pipeline: MODEL env var (eclipse default)."""
import os
MODEL = os.environ.get("MODEL", "eclipse")
GLB = {"eclipse": "nf05_eclipse", "phantom": "nf01_phantom", "ravager": "nf02_ravager", "bastion": "nf03_bastion", "velocity": "nf04_velocity"}[MODEL]
LABELS = f"build/fused/{MODEL}/labels.npy"
OUT = f"build/cuts/{MODEL}"
