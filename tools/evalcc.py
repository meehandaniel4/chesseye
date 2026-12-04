import os,random,numpy as np,feat,evalnew
random.seed(3); feat.W_EDGE=2; feat.W_COL=1
CC=['cc:'+s for s in sorted(os.listdir(feat.CC))]
HOLD=['cc:neo','cc:glass','cc:3d_wood','cc:bubblegum','cc:8_bit','cc:icy_sea','cc:lolz','cc:tigers']
TRAIN=evalnew.TRAIN+evalnew.HOLD+[s for s in CC if s not in HOLD]
def build(sets,themes):
    T=[]
    for s in sets:
        for code in feat.CODES:
            for L,D in themes:
                for col in (L,D):
                    f=feat.features(feat.render_square(s,code,col,px=96))
                    if f: T.append((code,f))
    return T
if __name__=='__main__':
    for name,train in [('lichess only',evalnew.ALL),('lichess+chess.com',TRAIN)]:
        T=build(train,feat.THEMES[:6])
        okt=0;okc=0;n=0;bad={}
        for s in HOLD:
            for L,D in feat.THEMES[6:]:
                fs=[];codes=[]
                for code in feat.CODES:
                    col=random.choice((L,D))
                    sq=feat.render_square(s,code,col,px=random.randint(80,140),jpeg=random.choice([None,80]))
                    f=feat.features(sq)
                    if not f: bad[s]=bad.get(s,0)+1; continue
                    fs.append(f);codes.append(code)
                cols=feat.split_colors([f['lum'] for f in fs])
                for f,code,c in zip(fs,codes,cols):
                    ts=feat.type_scores(f,T); t=max(ts,key=ts.get)
                    n+=1; okt+=t==code[1]; okc+=c==code[0]
                    if t!=code[1]: bad[s]=bad.get(s,0)+1
        print(name,len(T),'templates | type',okt,'/',n,'color',okc,'/',n,'| misses by set',bad)
