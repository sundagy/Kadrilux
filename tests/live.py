"""Filesystem events must affect only the changed image and keep selection."""
from base import *
from io import BytesIO

red=(224,40,52)
blue=(40,66,201)
green=(30,160,40)
yellow=(220,180,60)
def save(file, color):
    buf=BytesIO()
    Image.new("RGB",(640,360),color).save(buf,"PNG")
    file.write_bytes(buf.getvalue().ljust(4096,b'\0'))

a=folder/'1 first.png'
b=folder/'2 #файл%.png'
c=folder/'0.png'
renamed=folder/'0 новый.png'
save(a,red)
save(b,blue)
p=sp.Popen([app,folder])
time.sleep(1)
x('search','--onlyvisible','--name','^Kadrilux$','windowfocus')
def expect(label, preview, *tiles, viewer=False):
    end=time.monotonic()+3
    points=[(640 if viewer else 975,450)]+[(140+216*i,150) for i in range(len(tiles))]
    while time.monotonic()<end:
        frame=ImageGrab.grab(xdisplay=os.environ["DISPLAY"])
        actual=[frame.getpixel(pt) for pt in points]
        if all(max(abs(u-v) for u,v in zip(c,r))<5 for c,r in zip(actual,[preview,*tiles])):
            print(label,'OK')
            return
        time.sleep(.045)
    shot("04-live-failure")
    raise AssertionError((label,actual,[preview,*tiles]))

expect('initial',red,red,blue)
key('Right')
expect('select',blue,red,blue)
save(c,green)
expect('insert before selection',blue,green,red,blue)
b.rename(renamed)
expect('rename selected',blue,blue,green,red)
old=renamed.stat()
save(renamed,yellow)
os.utime(renamed,ns=(old.st_atime_ns,old.st_mtime_ns))
expect('same size and time',yellow,yellow,green,red)
tmp=folder/'.save.tmp'
for color in [red,green,yellow,blue]:
    save(tmp,color)
    tmp.replace(renamed)
expect('atomic replaces',blue,blue,green,red)
key('Return')
time.sleep(.4)
save(renamed,green)
expect('viewer rewrite',green,viewer=True)
save(c,blue)
time.sleep(.35)
key('Page_Down')
expect('changed prefetched neighbor',blue,viewer=True)
key('Escape')
expect('back',blue,green,blue,red)
c.unlink()
expect('delete selected',red,green,red)
renamed.unlink()
expect('delete preceding',red,red)
a.unlink()
time.sleep(.45)
save(folder/'новый.png',yellow)
expect('empty then add',yellow,yellow)
key('ctrl+q')
assert p.wait(timeout=4)==0
