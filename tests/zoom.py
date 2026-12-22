"""Measure the position of a landmark while zooming, panning and changing files."""
from base import *

# Exact fit at half size. The marker is off center in both axes.
im = Image.new("RGB", (2400,1516), (30,85,110))
ImageDraw.Draw(im).rectangle((1440,840,1599,999),fill=(240,45,20))
im.save(folder/"a.png")
Image.new("RGB",(160,90),(240,45,20)).save(folder/"b.png")
p=sp.Popen([app,folder/"a.png"])
time.sleep(1.2)
wid=x('search','--onlyvisible','--name','^Kadrilux$')
assert wid
x('windowfocus',wid)

def marker(left=0):
    crop=ImageGrab.grab(xdisplay=os.environ["DISPLAY"]).crop((40+left,82,1240,840))
    box=crop.getchannel('R').point(lambda r: 255 if r>155 else 0).getbbox()
    if box is None: return None
    a,b,c,d=box
    return (left+(a+c)/2,(b+d)/2,c-a,d-b)

def check(label,cx,cy,w,h=None):
    if h is None: h=w
    actual=marker(660 if label == "preview" else 0)
    print(label,actual)
    if not actual or max(abs(a-b) for a,b in zip(actual,(cx,cy,w,h)))>2:
        shot("zoom-failure")
        raise AssertionError((label,actual,(cx,cy,w,h)))

def wheel(button,n=1):
    x('mousemove',800,542,'keydown','ctrl','click','--repeat',n,'--delay',25,button,'keyup','ctrl')
    time.sleep(.45)

check('fit',760,460,80)
wheel(4)
check('wheel anchor',760,460,100)
wheel(4,2)
check('rapid wheel',760,460,156.25)
wheel(5,2)
check('wheel out',760,460,100)
x('mousemove',800,542,'mousedown',1,'mousemove',860,572,'mouseup',1)
time.sleep(.3)
check('drag',820,490,100)
key('ctrl+Right')
check('horizontal pan',756,490,100)
key('ctrl+Down')
check('vertical pan',756,426,100)
x('mousemove',200,200,'mousedown',1,'mousemove',1150,770,'mouseup',1)
time.sleep(.2)
check('top left boundary',950,575,100)
x('mousemove',1150,770,'mousedown',1,'mousemove',200,200,'mouseup',1)
time.sleep(.2)
check('bottom right boundary',650,385.5,100)
key('0')
check('reset',760,460,80)
x('key','--delay',0,'equal')
start=time.monotonic()
samples=[]
while time.monotonic()-start<.3:
    samples.append(marker()[2])
print('animated widths',sorted(set(samples)))
assert any(80<w<100 for w in samples) and samples[-1]==100
key('minus')
for plus,minus in [('shift+equal','minus'),('equal','minus'),('ctrl+equal','ctrl+minus'),('ctrl+shift+equal','ctrl+minus'),('KP_Add','KP_Subtract')]:
    key(plus)
    check(plus,800,480.25,100)
    key(minus)
    check(minus,760,460,80)
key('1')
check('native',920,541,160)
key('minus')
check('from native',856,508.6,128)
for state in ('off','on'):
    key('KP_Multiply')
    check('numpad * '+state,920,541,160)
    key('ctrl+Right')
    check('pan at native',856,541,160)
    key('KP_Multiply')
    check('recenter at native',920,541,160)
    key('Num_Lock')
    key('minus')
key('F11')
full=x('search','--onlyvisible','--name','^Kadrilux ·')
assert full
x('windowfocus', full)
geo=dict(line.split('=',1) for line in x('getwindowgeometry','--shell',full).splitlines())
print('fullscreen geometry',geo)
key('KP_Multiply')
check('fullscreen native',int(geo['X'])+int(geo['WIDTH'])/2+320-40,
      int(geo['Y'])+int(geo['HEIGHT'])/2+162-82,160)
key('Escape')
x('windowfocus',wid)
key('0')
wheel(4)
x('click',5)
time.sleep(.5)
check('next file',600,379,160,90)
key('equal')
check('small image zoom',600,379,200,112.5)
key('ctrl+0')
check('small image reset',600,379,160,90)
key('Escape')
wheel(4)
check('preview',930,379,200,112.5)
key('KP_Multiply')
check('preview',930,379,160,90)
key('ctrl+q')
assert p.wait(timeout=4)==0
