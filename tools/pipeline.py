import numpy as np, recog
from PIL import Image

def detect_board(rgb):
    """rgb float array HxWx3 (0-255). returns (x0,y0,s) in that image's coords."""
    H, W, _ = rgb.shape
    sc = 300.0 / W
    small = np.array(Image.fromarray(rgb.astype(np.uint8)).resize((300, int(H*sc)), Image.BILINEAR), np.float32)
    h, w, _ = small.shape
    best = (-1e9, 0, 0, 0)
    for s in range(int(w*0.5), w+1, 4):
        q = s/8.0
        for y0 in range(0, h-s+1, 3):
            for x0 in range(0, w-s+1, 3):
                sc_ = score(small, x0, y0, q)
                if sc_ > best[0]: best = (sc_, x0, y0, s)
    _, bx, by, bs = best
    # refine on a 600px-wide image with samples close to square edges
    k = 600.0/300.0
    big = np.array(Image.fromarray(rgb.astype(np.uint8)).resize((600, int(H*600.0/W)), Image.BILINEAR), np.float32)
    hb, wb, _ = big.shape
    bx, by, bs = int(bx*k), int(by*k), int(bs*k)
    cands = []
    for s in range(bs-12, bs+13):
        for y0 in range(by-12, by+13):
            for x0 in range(bx-12, bx+13):
                if x0 < 0 or y0 < 0 or x0+s > wb or y0+s > hb: continue
                cands.append((score(big, x0, y0, s/8.0, 0.04), x0, y0, s))
    top = max(c[0] for c in cands)
    good = [c for c in cands if c[0] >= top - 0.03*abs(top) - 1]
    s = max(c[3] for c in good)
    sel = [c for c in good if c[3] == s]
    x0 = sum(c[1] for c in sel)/len(sel); y0 = sum(c[2] for c in sel)/len(sel)
    f = W/600.0
    return x0*f, y0*f, s*f

def score(img, x0, y0, q, f=0.12):
    light = []; dark = []
    for r in range(8):
        for c in range(8):
            for (fx, fy) in ((f, f), (1-f, f), (f, 1-f), (1-f, 1-f)):
                px = img[int(y0 + (r+fy)*q), int(x0 + (c+fx)*q)]
                (light if (r+c) % 2 == 0 else dark).append(px)
    L = np.array(light); D = np.array(dark)
    ml, md = np.median(L, 0), np.median(D, 0)
    sep = np.linalg.norm(ml-md)
    spread = np.mean(np.linalg.norm(L-ml, axis=1)) + np.mean(np.linalg.norm(D-md, axis=1))
    return sep - 1.5*spread

def read_squares(rgb, x0, y0, s, templates, S=64):
    q = s/8.0
    out = []
    for r in range(8):
        row = []
        for c in range(8):
            box = (int(x0+c*q), int(y0+r*q), int(x0+(c+1)*q), int(y0+(r+1)*q))
            sq = np.array(Image.fromarray(rgb.astype(np.uint8)).crop(box).resize((S, S), Image.BILINEAR), np.float32)
            k = 5
            corners = np.concatenate([sq[1:k, 1:k].reshape(-1, 3), sq[1:k, -k:-1].reshape(-1, 3), sq[-k:-1, 1:k].reshape(-1, 3), sq[-k:-1, -k:-1].reshape(-1, 3)])
            bg = np.median(corners, 0)
            diff = np.linalg.norm(sq - bg, axis=2)
            mask = diff > 45
            # ignore a 2px border (coordinate labels / grid lines)
            mask[:2] = mask[-2:] = False; mask[:, :2] = mask[:, -2:] = False
            frac = mask.mean()
            if frac < 0.06: row.append('.'); continue
            lum = (sq[..., 0]*0.299 + sq[..., 1]*0.587 + sq[..., 2]*0.114)[recog.fill_holes(mask)]
            white = np.mean(lum > 150) > 0.4
            d = recog.descriptor(mask)
            t = recog.classify(d, templates)
            row.append(t if white else t.lower())
        out.append(''.join(row))
    return out
