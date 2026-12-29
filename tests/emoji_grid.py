"""Check that every sequence of emoji-test.txt is drawn as ONE glyph.

Usage: python3 tests/emoji_grid.py ./assemblium [path/to/emoji-test.txt]

Each sequence goes in its own 40 px cell (16 px text; one emoji is about 20 px wide).
A sequence that falls apart into several glyphs leaves ink in the empty right part of its
cell ("spill"); a sequence that draws nothing leaves its cell empty ("empty").
Needs Noto Color Emoji and the Unicode emoji data (Debian/Ubuntu: unicode-data).
"""
import os, subprocess, sys, tempfile, zlib
BIN = sys.argv[1]
DATA = sys.argv[2] if len(sys.argv) > 2 else "/usr/share/unicode/emoji/emoji-test.txt"
D = tempfile.mkdtemp(prefix="emoji_grid_")
seqs = []
for line in open(DATA, encoding="utf-8"):
    if line.startswith("#") or ";" not in line:
        continue
    cps, status = line.split(";")[0].split(), line.split(";")[1].split("#")[0].strip()
    seqs.append(("".join(chr(int(c, 16)) for c in cps), status))
def decode(path):
    data=open(path,'rb').read();pos=8;idat=b'';
    while pos<len(data):
        n=int.from_bytes(data[pos:pos+4],'big');k=data[pos+4:pos+8];b=data[pos+8:pos+8+n]
        if k==b'IHDR': w=int.from_bytes(b[0:4],'big');h=int.from_bytes(b[4:8],'big');bpp=3 if b[9]==2 else 4
        elif k==b'IDAT': idat+=b
        pos+=12+n
    raw=zlib.decompress(idat);rows=[];prev=bytearray(w*bpp);st=w*bpp
    for y in range(h):
        f=raw[y*(st+1)];cur=bytearray(raw[y*(st+1)+1:(y+1)*(st+1)])
        for i in range(st):
            a=cur[i-bpp] if i>=bpp else 0;b_=prev[i];c=prev[i-bpp] if i>=bpp else 0
            if f==1:cur[i]=(cur[i]+a)&255
            elif f==2:cur[i]=(cur[i]+b_)&255
            elif f==3:cur[i]=(cur[i]+((a+b_)>>1))&255
            elif f==4:
                pa,pb,pc=abs(b_-c),abs(a-c),abs(a+b_-2*c);cur[i]=(cur[i]+(a if pa<=pb and pa<=pc else b_ if pb<=pc else c))&255
        rows.append(cur);prev=cur
    return w,h,rows,bpp
COLS=12;ROWS=20;PER=COLS*ROWS;CW=40;RH=24
bad=[];empty=[]
for p in range(0,len(seqs),PER):
    chunk=seqs[p:p+PER]
    html='<!doctype html><meta charset="utf-8"><body style="margin:8px;font-size:16px;line-height:24px;background:#fff">'
    for r in range(0,len(chunk),COLS):
        html+='<div style="height:24px;white-space:nowrap">'+''.join('<span style="display:inline-block;width:40px">%s</span>'%s for s,_ in chunk[r:r+COLS])+'</div>'
    open(D+'/p.html','w').write(html+'</body>')
    subprocess.run([BIN,'--headless','--width','500','--height','500','--screenshot',D+'/p.png','file://'+D+'/p.html'],check=True,capture_output=True)
    w,h,rows,bpp=decode(D+'/p.png')
    for i,(s,st) in enumerate(chunk):
        r,c=divmod(i,COLS);x0=8+c*CW;y0=8+r*RH
        def ink(xa,xb):
            n=0
            for y in range(y0,min(y0+RH,h)):
                row=rows[y]
                for x in range(xa,xb):
                    if min(row[x*bpp:x*bpp+3])<235:n+=1
            return n
        tail=ink(x0+27,x0+CW); head=ink(x0,x0+27)
        if tail>0: bad.append((p+i,st,[hex(ord(ch)) for ch in s],tail))
        if head==0: empty.append((p+i,st,[hex(ord(ch)) for ch in s]))
print('sequences',len(seqs),'spill',len(bad),'empty',len(empty))
sys.exit(1 if bad or empty else 0)
for b in bad[:25]:print('SPILL',b)
for b in empty[:10]:print('EMPTY',b)
