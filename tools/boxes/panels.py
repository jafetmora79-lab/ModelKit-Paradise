"""Sets the three printed faces of a retail box (cover, long side, short end). From the owner's MKP box kit; guide in docs/BOX_GUIDE.md.
python tools/boxes/panels.py --kit reaper --title Reaper --series "Neural Frame Series" --number 26 --parts 64 \
  --outer 18.36 9.20 12.96 --scene night.jpg --model hero.png --output OUT [--fit 0.9 --shift 60 0]     (outer = BoxArt.outer(id))"""
from pathlib import Path
import argparse,re
from PIL import Image,ImageDraw,ImageFont,ImageOps
root=Path(__file__).resolve().parents[2]
ref=root/'assets/kits/eclipse/retail'          # the logo is cut from an approved box
p=argparse.ArgumentParser(description=__doc__)
for key in 'kit title series scene model output'.split():p.add_argument('--'+key,required=True)
for key in ['number','parts']:p.add_argument('--'+key,type=int,required=True)
p.add_argument('--outer',nargs=3,type=float,required=True,metavar=('WIDTH','HEIGHT','DEPTH'))
p.add_argument('--fit',type=float,default=1.0,help='size of the model on the cover')
p.add_argument('--shift',nargs=2,type=int,default=(0,0),help='move the model on the cover, pixels')
a=p.parse_args()
if not re.fullmatch('[a-z0-9_]+',a.kit) or not 1<=a.number<=999 or not 1<=a.parts<=999 or min(a.outer)<=0: p.error('Check ID, new catalogue number, parts and dimensions')
navy='#111e37';cream='#fef2da';red='#df3926'
scene=Image.open(a.scene).convert('RGB')
model=Image.open(a.model).convert('RGBA')
if model.getchannel('A').getextrema()!=(0,255):p.error('Provide a full-opacity model with transparent background')
model=model.crop(model.getchannel('A').getbbox())
num=f'{a.number:03}'
title=a.title.upper()
series=a.series.upper()
W,H,D=a.outer
def text(im,word,x,y,width,height,color,ratio=1.3,slant=0,mono=False):
 font=ImageFont.truetype(str(root/'assets/ui/fonts'/('IBMPlexMono-Medium.ttf' if mono else 'Rajdhani-Bold.ttf')),180)
 mask=Image.new('L',(int(font.getlength(word))+50,320))
 ImageDraw.Draw(mask).text((20,0),word,font=font,fill=255)
 mask=mask.crop(mask.getbbox())
 w=min(width-slant,round(mask.width*height/mask.height*ratio))
 mask=mask.resize((w,height),Image.Resampling.LANCZOS)
 if slant:mask=mask.transform((w+slant,height),Image.Transform.AFFINE,(1,slant/height,-slant,0,1,0),Image.Resampling.BICUBIC)
 im.paste(color,(x,y,x+mask.width,y+height),mask)
def art(w,h,dark=False,fit=1.0,shift=(0,0)):
 b=ImageOps.fit(scene,(w,h),method=Image.Resampling.LANCZOS)
 if dark:b=Image.blend(b,Image.new('RGB',b.size,navy),.83)
 m=ImageOps.contain(model,(round(w*.86*fit),round(h*.94*fit)),Image.Resampling.LANCZOS)
 b.paste(m,((w-m.width)//2+shift[0],(h-m.height)//2+shift[1]),m)
 return b
def slashes(im):                                       # double slash and count, smooth edges, text clear of the slash
 m=Image.new('L',(1420*4,134*4));d=ImageDraw.Draw(m)
 for x in (1139,1184):d.polygon([(4*(x-50),134*4),(4*(x-18),134*4),(4*(x+32),0),(4*x,0)],255)
 im.paste(red,(0,866,1420,1000),m.resize((1420,134),Image.Resampling.LANCZOS))
 text(im,f'{a.parts} PARTS',1226,884,176,30,navy,1.05)
 text(im,'SNAP FIT',1226,937,176,30,navy,1.05)
im=Image.new('RGB',(1420,1000),cream)
im.paste(art(1420,859,fit=a.fit,shift=a.shift))
orig=Image.open(ref/'cover.jpg')
mask=Image.new('L',im.size)
d=ImageDraw.Draw(mask)
d.polygon([(0,0),(275,0),(233,110),(0,110)],255)
im.paste(orig,(0,0),mask)
d=ImageDraw.Draw(im)
d.polygon([(1186,23),(1420,23),(1420,118),(1148,118)],cream)
d.polygon([(1190,29),(1420,29),(1420,112),(1157,112)],navy)
text(im,num,1254,42,146,55,cream,1.46)
d.polygon([(0,812),(652,812),(634,859),(0,859)],navy)
d.rectangle((0,859,1420,864),red)
text(im,series,25,822,590,25,cream,1,mono=True)
text(im,title,39,882,1040,86,navy,1.43,21)
slashes(im)
faces={'cover':im}
for side in [True,False]:
 face='side' if side else 'end'
 w=1024 if side else 820
 h=round(w*H/(W if side else D))
 head=64 if side else 73
 foot=131 if side else 148
 mid=h-head-foot-6
 if mid<110:foot-=16;mid+=16                     # low box: tighter title bar, more picture
 if mid<90:p.error('Box too shallow for standard template')
 im=Image.new('RGB',(w,h),cream)
 orig=Image.open(ref/(face+'.jpg'))
 im.paste(orig.crop((0,0,w,head)))
 d=ImageDraw.Draw(im)
 x=160 if side else 165
 d.rectangle((x,0,w,head-1),navy)
 text(im,series,x+9,21 if side else 25,w-x-175,18,cream,1.36)
 text(im,num,w-135,15,115,32 if side else 35,cream,1.68)
 im.paste(art(w,mid,side),(0,head))
 d.rectangle((0,head+mid,w,h-foot-1),red)
 text(im,title,32,h-foot+14,w-62,43 if side else 50,navy,1.60)
 text(im,f'{a.parts} PARTS     /     SNAP FIT     /     MODELKIT PARADISE',33,h-42 if side else h-47,w-68,16 if side else 18,navy,1.36)
 faces[face]=im
out=Path(a.output)/a.kit/'retail'
out.mkdir(parents=True,exist_ok=False)
for name,im in faces.items():
 im.save(out/(name+'.jpg'),quality=96,subsampling=0)
 print(name,im.size)
