import os,sys,random,io,numpy as np, feat, evalnew, pipeline
from PIL import Image
random.seed(7)
feat.W_EDGE=2; feat.W_COL=1
T=None
def rand_pos():
    sq=list(range(64)); random.shuffle(sq); b=['.']*64
    b[sq[0]]='K'; b[sq[1]]='k'
    pool=list('QRRBBNNPPPPPPPP')+list('qrrbbnnpppppppp')
    n=random.randint(8,26)
    for i,p in enumerate(random.sample(pool,n)):
        s=sq[2+i]
        if p in 'Pp' and s//8 in (0,7): continue
        b[s]=p
    return b
def make(set_,L,D,b,flip=False):
    W,H=1170,2532; q=random.randint(120,146); x0=(W-8*q)//2; y0=random.randint(300,900)
    img=Image.new('RGBA',(W,H),(30,32,36,255))
    for r in range(8):
        for c in range(8):
            col=L if (r+c)%2==0 else D
            img.paste(col+(255,),(x0+c*q,y0+r*q,x0+(c+1)*q,y0+(r+1)*q))
            idx=(7-r)*8+c if not flip else r*8+7-c
            ch=b[idx]
            if ch!='.':
                p=feat.piece_img(set_,('w' if ch.isupper() else 'b')+ch.upper(),q); img.alpha_composite(p,(x0+c*q,y0+r*q))
    bb=io.BytesIO(); img.convert('RGB').save(bb,'JPEG',quality=80)
    return np.array(Image.open(bb),np.float32)
def recognize(a):
    x0,y0,s=pipeline.detect_board(a); q=s/8
    cells=[]
    for r in range(8):
        for c in range(8):
            box=(int(x0+c*q),int(y0+r*q),int(x0+(c+1)*q),int(y0+(r+1)*q))
            sq=np.array(Image.fromarray(a.astype(np.uint8)).crop(box).resize((64,64),Image.BILINEAR),np.float32)
            f=feat.features(sq)
            cells.append((r,c,f,feat.type_scores(f,T) if f else None))
    occ=[x for x in cells if x[2]]
    cols=feat.split_colors([x[2]['lum'] for x in occ])
    lab={}
    for (r,c,f,ts),col in zip(occ,cols):
        lab[(r,c)]=[col,max(ts,key=ts.get),ts]
    # king fix
    for col in 'wb':
        mine=[(k,v) for k,v in lab.items() if v[0]==col]
        if not mine: continue
        best=max(mine,key=lambda kv:kv[1][2]['K'])
        for k,v in mine:
            if k==best[0]: v[1]='K'
            elif v[1]=='K': v[1]=max((t for t in 'PNBRQ'),key=lambda t:v[2][t])
    wk=[k for k,v in lab.items() if v==v and v[0]=='w' and v[1]=='K']
    bottom = wk[0][0]>=4 if wk else True
    out=['.']*64
    for (r,c),v in lab.items():
        if v[1]=='P' and r in (0,7): v[1]=max('NBRQ',key=lambda t:v[2][t])
        idx=(7-r)*8+c if bottom else r*8+7-c
        out[idx]=v[1] if v[0]=='w' else v[1].lower()
    return out,bottom
if __name__=='__main__':
    T=evalnew.build(evalnew.TRAIN, feat.THEMES[:4])
    tot=0;err=0;boards=0;perfect=0
    for s in evalnew.HOLD:
        for L,D in feat.THEMES[4:]:
            b=rand_pos(); flip=random.random()<0.3
            a=make(s,L,D,b,flip)
            got,bottom=recognize(a)
            e=sum(x!=y for x,y in zip(got,b)); err+=e; tot+=64; boards+=1; perfect+=e==0
            if e: print(s,'errors',e,'flipguess ok' if bottom==(not flip) else 'FLIP WRONG',[(i,b[i],got[i]) for i in range(64) if b[i]!=got[i]])
    print('boards',boards,'perfect',perfect,'square acc',1-err/tot)
