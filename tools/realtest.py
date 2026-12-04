import os,io,random,pickle,numpy as np,feat,evalnew,boardeval
from PIL import Image,ImageDraw,ImageFont
feat.W_EDGE=2; feat.W_COL=1
sets=evalnew.ALL+['cc:'+s for s in sorted(os.listdir(feat.CC))]
if os.path.exists('/tmp/T.pkl'): T=pickle.load(open('/tmp/T.pkl','rb'))
else:
    import evalcc; T=evalcc.build(sets,feat.THEMES[:6]); pickle.dump(T,open('/tmp/T.pkl','wb'))
boardeval.T=T
L,D=(235,236,208),(115,149,82)
FEN=['r.bqk..r','ppp..ppp','..np.n..','..b.p...','..B.P...','..NP.N..','PPP..PPP','R.BQK..R']
def shot(set_='cc:neo',coords=True,hl=True,q=146):
    W,H=1170,2532; x0=(W-8*q)//2; y0=640
    img=Image.new('RGBA',(W,H),(49,46,43,255)); d=ImageDraw.Draw(img)
    try: font=ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf',int(q*0.2))
    except: font=ImageFont.load_default()
    for r in range(8):
        for c in range(8):
            col=L if (r+c)%2==0 else D
            if hl and (r,c) in [(4,2),(6,3)]: col=(245,246,130) if (r+c)%2==0 else (185,202,67)
            d.rectangle([x0+c*q,y0+r*q,x0+(c+1)*q-1,y0+(r+1)*q-1],fill=col+(255,))
            other=D if (r+c)%2==0 else L
            if coords and c==0: d.text((x0+c*q+5,y0+r*q+3),str(8-r),font=font,fill=other+(255,))
            if coords and r==7: d.text((x0+(c+1)*q-int(q*0.18),y0+(r+1)*q-int(q*0.26)),'abcdefgh'[c],font=font,fill=other+(255,))
            ch=FEN[r][c]
            if ch!='.':
                p=feat.piece_img(set_,('w' if ch.isupper() else 'b')+ch.upper(),q); img.alpha_composite(p,(x0+c*q,y0+r*q))
    return np.array(img.convert('RGB'),np.float32)
truth=[FEN[7-i//8][i%8] for i in range(64)]
for set_ in ['cc:neo','cc:classic','cc:alpha','cc:game_room']:
  for coords in (False,True):
    got,bottom=boardeval.recognize(shot(set_,coords))
    errs=[(i,truth[i],got[i]) for i in range(64) if got[i]!=truth[i]]
    print(set_,'coords' if coords else 'no-coords',len(errs),errs)
