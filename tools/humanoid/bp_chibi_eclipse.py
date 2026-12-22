import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from bp_chibi import make
globals().update(make(dict(LX=0.40, ZF=-0.76, ZS=-0.46, ZL=-0.23, HX=0.36, HY=0.10, HZ=0.38, ZH=0.70, AX=0.40, ZA1=-0.26, ZA2=-0.05, BY=0.12, ZB=-0.05, ZC=0.10, ZW=-0.06, HBP="Face")))
