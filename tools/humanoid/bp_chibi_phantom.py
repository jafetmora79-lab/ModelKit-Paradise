import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from bp_chibi import make
globals().update(make(dict(LX=0.66, ZF=-0.66, ZS=-0.37, ZL=-0.19, HX=0.33, HY=0.10, HZ=0.40, ZH=0.68, AX=0.40, ZA1=-0.05, ZA2=0.15, BY=0.10, ZB=-0.10, ZC=0.18, ZW=0.0)))
