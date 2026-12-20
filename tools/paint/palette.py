"""Usage: python palette.py ALBEDO.png OUTPUT_PREFIX [lion|auto]. numpy and Pillow."""
import sys,json,numpy as np
from PIL import Image
a=np.asarray(Image.open(sys.argv[1]).convert('RGB').resize((512,512),Image.Resampling.BILINEAR),float).reshape(-1,3)
r,g,b=a.T
if sys.argv[3:] == ['lion']:
 k=np.select([(r>55)&(r>g*1.95)&(b>g*.62),(r>55)&(g>1.28*b)&(r>1.13*g)&(g<r*.49),(r>60)&(g>b*1.52)&(r>1.09*g),a.mean(1)>130,a.mean(1)>55],[0,1,2,3,4],5)
 names=['Crimson','Copper','Solar gold','Ivory','Titanium','Graphite']
else:
 x=np.c_[a,a/(a.max(1,keepdims=True)+20)*140]
 c=x[np.random.default_rng(17).choice(len(a),6,replace=False)]
 for i in range(12):
  k=np.argmin([np.sum((x-v)**2,axis=1) for v in c],axis=0)
  for j in range(6):
   if (k==j).any():c[j]=x[k==j].mean(0)
 names=['Coat %d'%(j+1) for j in range(6)]
k.astype('uint8').tofile(sys.argv[2]+'.bin')
colors=[]
for j in range(6):
 p=a[k==j]
 colors.append('%02x%02x%02x'%tuple(np.percentile(p,80,axis=0).astype(int)) if len(p) else '000000')
 print(names[j],len(p),colors[-1])
json.dump(dict(names=names,colors=colors),open(sys.argv[2]+'.json','w'))
