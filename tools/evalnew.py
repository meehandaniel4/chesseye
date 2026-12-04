import os,sys,random,numpy as np, feat
random.seed(1)
ALL=sorted(s for s in os.listdir(feat.P) if os.path.exists(feat.P+s+'/wK.svg') and s not in ('letter','mono','shapes','disguised','pixel','xkcd','horsey','kiwen-suwi'))
HOLD=['staunty','california','maestro','cooke','gioco','tatiana']
TRAIN=[s for s in ALL if s not in HOLD]
def build(sets, themes):
    T=[]
    for s in sets:
        for code in feat.CODES:
            for L,D in themes:
                for col in (L,D):
                    f=feat.features(feat.render_square(s,code,col,px=96))
                    if f: T.append((code,f))
    return T
if __name__=='__main__':
    T=build(TRAIN, feat.THEMES[:4])
    print('templates',len(T))
    tests=[]
    for s in HOLD:
        for code in feat.CODES:
            for L,D in feat.THEMES[4:]:
                for col in (L,D):
                    px=random.randint(70,140)
                    hl=(246,246,105) if random.random()<0.3 else None
                    tests.append((code,feat.render_square(s,code,col,px=px,highlight=hl,jpeg=random.choice([None,70,85]),blur=random.choice([0,0,0.6]))))
    for we,wc in [(2,1),(2,2)]:
        feat.W_EDGE=we; feat.W_COL=wc
        ok=0; okt=0; okc=0
        conf={}
        for code,sq in tests:
            f=feat.features(sq)
            if not f: continue
            sc=feat.scores(f,T); p=max(sc,key=sc.get)
            ok+=p==code; okt+=p[1]==code[1]; okc+=p[0]==code[0]
            if p!=code: conf[(code,p)]=conf.get((code,p),0)+1
        print(f'edge={we} col={wc}: exact {ok}/{len(tests)} type {okt} color {okc}', sorted(conf.items(),key=lambda x:-x[1])[:6])
