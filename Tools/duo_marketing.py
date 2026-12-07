import os, sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter
SRC=os.path.expanduser("~/Desktop/Cleaver-AppStore-Handoff/2.4.0/Duo-Screenshots")
DST=os.path.expanduser("~/Desktop/Cleaver-AppStore-Handoff/2.4.1/Duo-Screenshots")
CREAM=(246,240,232); INK=(28,25,22); SUB=(122,114,104); RED=(226,59,47)
SERIF="/System/Library/Fonts/Supplemental/Georgia Bold.ttf"; SANS="/System/Library/Fonts/Supplemental/Georgia.ttf"
SETS={"inner":((2007,2853),[("01-library-inner-host-v2.png","Your recipes, unfolded.","Your whole library on the big screen."),
 ("02-cook-together-timeline-inner-host.png","Dinner, timed to the minute.","Make-ahead steps included."),
 ("04-timers-inner-host-v2.png","Every timer at a glance.","Run several at once."),
 ("05-meal-plan-week-inner-host-v3.png","Plan the whole week.","See every dinner at a glance."),
 ("06-shopping-list-inner-host-v2.png","A shopping list that sorts itself.","Grouped by aisle and store.")]),
 "outer":((1398,2034),[("01-library-outer-portrait.png","Your recipes, folded.","Everything fits on the cover screen."),
 ("02-cook-together-timeline-outer-portrait.png","Dinner, timed to the minute.","Make-ahead steps included."),
 ("03-cooking-mode-step-closedOuterDisplay-outer-portrait.png","Cook one step at a time.","Big, clear steps at the stove."),
 ("04-timers-outer-portrait.png","Every timer at a glance.","Run several at once."),
 ("05-meal-plan-week-outer-portrait.png","Plan the whole week.","See every dinner at a glance."),
 ("06-shopping-list-outer-portrait.png","A shopping list that sorts itself.","Grouped by aisle and store.")])}
def wrap(d,t,f,w):
    out=[];cur=""
    for word in t.split():
        x=(cur+" "+word).strip()
        if d.textlength(x,font=f)<=w: cur=x
        else: out.append(cur);cur=word
    return out+[cur]
for k,((W,H),items) in SETS.items():
    if len(sys.argv)>1 and k not in sys.argv[1:]: continue
    os.makedirs(f"{DST}/{k}",exist_ok=True)
    for i,(fn,head,sub) in enumerate(items,1):
        base=fn.split("-host")[0].split("-portrait")[0]; out=f"{DST}/{k}/{base}-{W}x{H}.png"
        if os.path.exists(out): print("exists, skip",out); continue
        c=Image.new("RGB",(W,H),CREAM); d=ImageDraw.Draw(c)
        hf=ImageFont.truetype(SERIF,int(W*0.068)); sf=ImageFont.truetype(SANS,int(W*0.034))
        y=int(H*0.055)
        for line in wrap(d,head,hf,W*0.86):
            d.text((W/2,y),line,font=hf,fill=INK,anchor="ma"); y+=int(hf.size*1.18)
        d.rectangle([W/2-W*0.04,y+10,W/2+W*0.04,y+16],fill=RED); y+=46
        d.text((W/2,y),sub,font=sf,fill=SUB,anchor="ma"); y+=int(sf.size*1.6)+20
        s=Image.open(f"{SRC}/{k}/{fn}").convert("RGB")
        avail_h=H-y-int(H*0.03); sc=min(W*0.84/s.width,avail_h/s.height)
        s=s.resize((int(s.width*sc),int(s.height*sc)),Image.LANCZOS)
        r=int(W*0.045); m=Image.new("L",s.size,0); ImageDraw.Draw(m).rounded_rectangle([0,0,s.width-1,s.height-1],r,fill=255)
        x=(W-s.width)//2
        sh=Image.new("L",(W,H),0); ImageDraw.Draw(sh).rounded_rectangle([x,y+18,x+s.width,y+18+s.height],r,fill=90)
        c=Image.composite(Image.new("RGB",(W,H),(150,135,115)),c,sh.filter(ImageFilter.GaussianBlur(30)))
        fr=Image.new("RGB",(s.width+16,s.height+16),INK); fm=Image.new("L",fr.size,0); ImageDraw.Draw(fm).rounded_rectangle([0,0,fr.width-1,fr.height-1],r+8,fill=255)
        c.paste(fr,(x-8,y-8),fm); c.paste(s,(x,y),m)
        assert c.size==(W,H); c.save(out); print(out,c.size)
