"""Verify actual on-screen ordering, filters, selection and persisted grid preferences."""
from base import *

names=['a.png','b.jpg','c.PNG','d.webp','e.jpeg']
colors=[(225,35,35),(35,210,35),(35,35,205),(210,210,35),(35,210,210)]
sizes=[(400,200),(600,400),(500,300),(200,100),(800,600)]
lengths=[30000,20000,50000,40000,10000]
times=[3,5,1,2,4]
def make(i):
    f=folder/names[i]
    Image.new('RGB',sizes[i],colors[i]).save(f)
    f.write_bytes(f.read_bytes().ljust(lengths[i],b'\0'))
    assert f.stat().st_size==lengths[i]
    stamp=1700000000+times[i]
    os.utime(f,(stamp,stamp))
for i in range(5): make(i)

def launch():
    p=sp.Popen([app,folder])
    time.sleep(1.3)
    wid=x('search','--onlyvisible','--name','^Kadrilux$')
    assert wid
    x('windowfocus',wid)
    return p

def hit(a,b):
    click(a,b)
    time.sleep(.28)

def menu_left():
    # The translated Open folder button determines the popup's left edge.
    frame = ImageGrab.grab(xdisplay=os.environ["DISPLAY"])
    return next(x for x in range(150,260)
                if frame.getpixel((x,110)) == (238,238,238)) - 1

def menu(*points):
    hit(225,60)
    for a,b in points: hit(left+a,b+40)
    key('Escape')

def color_at(frame,x,y):
    rgb=frame.getpixel((x,y))
    for i,c in enumerate(colors):
        if max(abs(a-b) for a,b in zip(rgb,c))<8: return i
    return -1

def check(label,order,preview,cols=3):
    dx=648//cols
    dy=int((dx-12)*.63)+36
    points=[(44+dx//2+(i%cols)*dx,86+int(dy*.38)+(i//cols)*dy) for i in range(len(order))]
    until=time.monotonic()+2
    while True:
        frame=ImageGrab.grab(xdisplay=os.environ["DISPLAY"])
        actual=[color_at(frame,*pt) for pt in points]
        current=color_at(frame,975,456)
        if actual==order and current==preview: break
        if time.monotonic()>=until:
            shot('grid-failure')
            raise AssertionError((label,actual,current,order,preview))
        time.sleep(.06)
    print(label,actual,current)
p=launch()
hit(350,150)
hit(225,60)
left = menu_left()
shot('grid-options')
key('Escape')
check('initial',[0,1,2,3,4],1)
menu((248,140))
check('modified',[2,3,0,4,1],1)
menu((92,177))
check('bytes',[4,1,0,3,2],1)
menu((249,180))
check('resolution',[3,0,2,1,4],1)
menu((249,218))
check('descending',[4,1,2,0,3],1)
hit(225,60)
hit(left+112,418)
hit(left+189,418)
shot('grid-filter')
key('Escape')
check('JPEG and PNG',[4,1,2,0,-1],1)
key('Return')
key('Page_Down')
assert color_at(ImageGrab.grab(xdisplay=os.environ["DISPLAY"]),640,455)==2
key('Escape')
key('ctrl+a')
menu((112,378))
check('PNG only',[2,0,-1],2)
key('F5')
check('refresh',[2,0,-1],2)
key('F2')
x('type','--delay',20,'album')
key('Return')
time.sleep(.6)
assert (folder/'album_001.PNG').exists() and (folder/'album_002.png').exists(),list(folder.iterdir())
for i in [1,3,4]: assert (folder/names[i]).exists()
names[2]='album_001.PNG'
names[0]='album_002.png'
print('batch numbering follows visible order, hidden files unchanged')
sizes[0]=(1000,700)
make(0)
check('external resize',[0,2,-1],2)
menu((44,378))
check('all formats',[0,4,1,2,3],2)
menu((31,296))
check('smaller thumbnails',[0,4,1,2,3],2,4)
x('mousemove',130,130,'keydown','ctrl','click',4,'keyup','ctrl')
time.sleep(.55)
check('Ctrl wheel',[0,4,1,2,3],2)
menu((314,300))
check('larger thumbnails',[0,4,1,2,3],2,2)
menu((189,378))
check('before restart',[0,2,-1],2,2)
key('ctrl+q')
assert p.wait(timeout=4)==0
p=launch()
check('persistence, no stale filter',[0,4,1,2,3],0,2)
menu((94,420))
check('reset',[2,0,1,3,4],0)
menu((249,219))
check('name descending',[4,3,1,0,2],0)
menu((260,377))
check('only WebP',[3,-1],3)
(folder/names[3]).unlink()
check('empty result',[-1,-1],-1)
shot('grid-empty')
make(3)
check('new matching image',[3,-1],3)
menu((40,375))
check('clear filter',[4,3,1,0,2],3)
menu((92,418))
check('reset all',[2,0,1,3,4],3)
menu((58,299))
check('slider minimum',[2,0,1,3,4],3,6)
menu((92,418))
menu((184,377))
check('filtered before changing folder',[2,0,-1],2)
other=folder/'Second'
other.mkdir()
Image.new('RGB',(800,480),colors[4]).save(other/'other.webp')
key('ctrl+o')
hit(426,307)
hit(802,615)
check('filter cleared for different folder',[4,-1],4)
x('search','--onlyvisible','--name','^Kadrilux$','windowfocus')
key('ctrl+q')
assert p.wait(timeout=4)==0
