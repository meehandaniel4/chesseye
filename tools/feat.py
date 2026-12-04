# Feature extraction + kNN shared spec (mirrored in Swift Recognizer)
import numpy as np, io, cairosvg, random
from PIL import Image, ImageFilter
P='/home/claude/lila/public/piece/'
S=64; G=16; E=12
CODES=[c+t for c in 'wb' for t in 'PNBRQK']

def fill_holes(m):
    n=m.shape[0]; out=np.zeros_like(m); st=[]
    for k in range(n): st += [(0,k),(n-1,k),(k,0),(k,n-1)]
    while st:
        y,x=st.pop()
        if out[y,x] or m[y,x]: continue
        out[y,x]=True
        if y>0: st.append((y-1,x))
        if y<n-1: st.append((y+1,x))
        if x>0: st.append((y,x-1))
        if x<n-1: st.append((y,x+1))
    return ~out

def main_blobs(m):
    """keep the biggest connected blob + any blob >= 20% of it (drops coordinate labels, dots)"""
    n=m.shape[0]; lab=np.zeros(m.shape,np.int32); sizes=[0]; cur=0
    for y in range(n):
        for x in range(n):
            if m[y,x] and not lab[y,x]:
                cur+=1; st=[(y,x)]; lab[y,x]=cur; c=0
                while st:
                    a,b=st.pop(); c+=1
                    for dy,dx in ((1,0),(-1,0),(0,1),(0,-1)):
                        yy,xx=a+dy,b+dx
                        if 0<=yy<n and 0<=xx<n and m[yy,xx] and not lab[yy,xx]:
                            lab[yy,xx]=cur; st.append((yy,xx))
                sizes.append(c)
    if cur<=1: return m
    big=max(sizes); keep=[i for i,c in enumerate(sizes) if i and c>=0.2*big]
    return np.isin(lab,keep)

def grid(arr, y0,y1,x0,x1, g):
    ch, cw = y1-y0, x1-x0
    out=np.zeros(g*g,np.float32)
    for gy in range(g):
        a0=gy*ch//g; a1=max(a0+1,(gy+1)*ch//g)
        for gx in range(g):
            b0=gx*cw//g; b1=max(b0+1,(gx+1)*cw//g)
            out[gy*g+gx]=arr[y0+a0:y0+a1, x0+b0:x0+b1].mean()
    return out

def features(sq):
    """sq: SxSx3 float. returns None (empty) or feature dict"""
    k=5
    corners=np.concatenate([sq[1:k,1:k].reshape(-1,3),sq[1:k,-k:-1].reshape(-1,3),sq[-k:-1,1:k].reshape(-1,3),sq[-k:-1,-k:-1].reshape(-1,3)])
    bg=np.median(corners,0)
    diff=np.linalg.norm(sq-bg,axis=2)
    mask=diff>40
    mask[:2]=mask[-2:]=False; mask[:,:2]=mask[:,-2:]=False
    if mask.mean()<0.06: return None
    mask=main_blobs(mask)
    f=fill_holes(mask)
    ys,xs=np.nonzero(f)
    y0,y1,x0,x1=ys.min(),ys.max()+1,xs.min(),xs.max()+1
    lum=sq[...,0]*0.299+sq[...,1]*0.587+sq[...,2]*0.114
    # gradient magnitude, only inside piece
    gx=np.zeros_like(lum); gy=np.zeros_like(lum)
    gx[:,1:-1]=lum[:,2:]-lum[:,:-2]; gy[1:-1,:]=lum[2:,:]-lum[:-2,:]
    gm=(np.abs(gx)+np.abs(gy))*f
    sil=grid(f.astype(np.float32),y0,y1,x0,x1,G)
    edg=grid(gm,y0,y1,x0,x1,E)
    mx=edg.max()
    if mx>0: edg=edg/mx
    inside=lum[f]
    bright=float(np.mean(inside>150))
    return dict(h=(y1-y0)/S, w=(x1-x0)/S, sil=sil, edg=edg, bright=bright, lum=float(inside.mean()))

W_EDGE=1.0; W_COL=1.0; W_HW=2.0
def dist(a,b):
    return (np.mean((a['sil']-b['sil'])**2) + W_EDGE*np.mean((a['edg']-b['edg'])**2)
            + W_HW*((a['h']-b['h'])**2+(a['w']-b['w'])**2) + W_COL*(a['bright']-b['bright'])**2)

def scores(fe, T, k=7):
    d=sorted(((dist(fe,t[1]),t[0]) for t in T), key=lambda z:z[0])[:k]
    sc={}
    for dd,c in d: sc[c]=sc.get(c,0)+1/(dd+1e-3)
    return sc

_cache={}
CC='/home/claude/ccpieces/'
def piece_img(set_,code,px):
    """returns px x px RGBA. chess.com sets are prefixed 'cc:'; tall 3D pieces are bottom-aligned and cropped."""
    key=(set_,code,px)
    if key not in _cache:
        if set_.startswith('cc:'):
            im=Image.open(CC+set_[3:]+'/'+code.lower()+'.png').convert('RGBA')
            w,h=im.size; im=im.resize((px,round(h*px/w)),Image.LANCZOS)
            im=im.crop((0,im.size[1]-px,px,im.size[1]))
        else:
            png=cairosvg.svg2png(url=P+f'{set_}/{code}.svg',output_width=px,output_height=px)
            im=Image.open(io.BytesIO(png)).convert('RGBA')
        _cache[key]=im
    return _cache[key]

def to_sq(img):
    return np.array(img.convert('RGB').resize((S,S),Image.BILINEAR),np.float32)

def render_square(set_, code, color, px=96, highlight=None, jpeg=None, blur=0):
    im=Image.new('RGBA',(px,px),tuple(color)+(255,))
    if highlight: im=Image.blend(im, Image.new('RGBA',(px,px),highlight+(255,)),0.35)
    if code:
        p=piece_img(set_,code,px); im.alpha_composite(p)
    im=im.convert('RGB')
    if blur: im=im.filter(ImageFilter.GaussianBlur(blur))
    if jpeg:
        b=io.BytesIO(); im.save(b,'JPEG',quality=jpeg); im=Image.open(b)
    return to_sq(im)

THEMES=[((234,233,210),(75,115,153)),((239,239,239),(136,119,183)),((240,217,181),(181,136,99)),((238,238,210),(118,150,86)),((222,227,230),(140,162,173)),((235,236,208),(115,149,82)),((232,235,239),(125,135,150)),((255,206,158),(209,139,71))]

TYPES='PNBRQK'
def type_scores(fe,T,k=7):
    sc=scores(fe,T,k); out={t:0.0 for t in TYPES}
    for c,v in sc.items(): out[c[1]]+=v
    tot=sum(out.values()); return {t:v/tot for t,v in out.items()}

def split_colors(lums):
    """2-means on piece luminance -> list of 'w'/'b'"""
    if not lums: return []
    lo,hi=min(lums),max(lums)
    if hi-lo<40: return ['w' if l>120 else 'b' for l in lums]
    for _ in range(10):
        a=[l for l in lums if abs(l-lo)<=abs(l-hi)]; b=[l for l in lums if abs(l-lo)>abs(l-hi)]
        if a: lo=sum(a)/len(a)
        if b: hi=sum(b)/len(b)
    return ['b' if abs(l-lo)<=abs(l-hi) else 'w' for l in lums]
