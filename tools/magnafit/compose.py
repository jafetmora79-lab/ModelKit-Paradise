# Compose the tile PNGs from sheets.py into contact sheets. Run with system python from the folder that holds mf/tiles (edit T). Needs PIL, numpy.
import json, sys
from PIL import Image, ImageDraw, ImageChops
import numpy as np
T='mf/tiles/'; names=list(json.load(open('tools/magnafit/recipes/lion_pilot.json'))['components'].keys())
def lab(im,t):
    d=ImageDraw.Draw(im); d.rectangle((0,0,len(t)*6+6,12),fill=(0,0,0)); d.text((3,1),t,fill=(255,255,255)); return im
def grid(rows,cols,w,h): return Image.new('RGB',(cols*w,rows*h),(40,42,48))
# 1 comparison
V=['left','q_ext','q_under','top']; g=grid(3,4,420,420); met={}
for c,v in enumerate(V):
    a=Image.open(T+f'orig_tex_{v}.png').convert('RGB'); b=Image.open(T+f'asm_tex_{v}.png').convert('RGB')
    d=ImageChops.difference(a,b); dn=np.array(d).astype(float).sum(2)
    bg=np.array(a)[0,0]; sa=(np.abs(np.array(a).astype(int)-bg).sum(2)>12); sb=(np.abs(np.array(b).astype(int)-bg).sum(2)>12)
    iou=(sa&sb).sum()/max(1,(sa|sb).sum()); inside=sa|sb
    met[v]=dict(silhouette_iou=round(float(iou),5), mean_abs_diff_in_silhouette=round(float(dn[inside].mean()/3),3), pixels_over_30=int((dn>90).sum()))
    for r,im in enumerate([a,b,d.point(lambda x:min(255,x*6))]):
        g.paste(lab(im.resize((420,420)),['ORIGINAL','MANUFACTURED','DIFF x6'][r]+' '+v),(c*420,r*420))
g.save('s1_compare.jpg',quality=84); json.dump(met,open('compare_metrics.json','w'),indent=1)
# 2 component inspection
V6=['front','back','left','right','top','bottom']; g=grid(len(names),6,200,200)
for r,n in enumerate(names):
    for c,v in enumerate(V6):
        g.paste(Image.open(T+f'{n}_tex_{v}.png').convert('RGB').resize((200,200)),(c*200,r*200))
    lab(g.crop((0,r*200,200,r*200+13)),n); d=ImageDraw.Draw(g); d.rectangle((0,r*200,len(n)*6+6,r*200+12),fill=(0,0,0)); d.text((3,r*200+1),n,fill=(255,255,255))
g.save('s2_components.jpg',quality=82)
# 3 interior / underside
K=['clay_q_ext','clay_q_int','clay_q_under','diag_q_int','diag_q_under']; g=grid(len(names),5,220,220)
for r,n in enumerate(names):
    for c,k in enumerate(K): g.paste(Image.open(T+f'{n}_{k}.png').convert('RGB').resize((220,220)),(c*220,r*220))
    d=ImageDraw.Draw(g); d.rectangle((0,r*220,len(n)*6+6,r*220+12),fill=(0,0,0)); d.text((3,r*220+1),n,fill=(255,255,255))
g.save('s3_interior.jpg',quality=82)
# 4 diagnostic assembled
D=['left','q_ext','q_under','top','q_int','back','front']; g=grid(2,4,420,420)
for i,v in enumerate(D): g.paste(lab(Image.open(T+f'asm_diag_{v}.png').convert('RGB').resize((420,420)),v),((i%4)*420,(i//4)*420))
g.save('s4_diag.jpg',quality=84)
# 4b: diagnostic with the rest of the lion present
CV=['left','q_ext','q_under','top','back']; g=grid(1,5,360,360); mag={}
for i,v in enumerate(CV):
    im=Image.open(T+f'ctx_diag_{v}.png').convert('RGB'); a=np.array(im).astype(int)
    import colorsys
    hsv=np.array(im.convert('HSV')).astype(int); m=((hsv[:,:,0]>195)&(hsv[:,:,0]<235)&(hsv[:,:,1]>110)&(hsv[:,:,2]>90)); mag[v]=int(m.sum())
    g.paste(lab(im.resize((360,360)),v+' (magenta px %d)'%m.sum()),(i*360,0))
g.save('s4b_diag_in_lion.jpg',quality=84); json.dump(mag,open('magenta_visible.json','w'))
print('magenta visible in full-lion context',mag)
# 5 exploded
g=grid(1,2,700,700)
for i,v in enumerate(['left','q_ext']): g.paste(Image.open(T+f'exploded_{v}.png').convert('RGB'),(i*700,0))
g.save('s5_exploded.jpg',quality=84)
print(json.dumps(met))
