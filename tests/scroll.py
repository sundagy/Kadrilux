"""Check grid wheel steps, persistent scrollbar and selection while dragging."""
from base import *
for i in range(60):
    color=(40+10*(i//3),170,90)
    Image.new("RGB",(640,360),color).save(folder/f"{i:02}.png")
p=sp.Popen([app,folder])
time.sleep(1.3)
wid=x('search','--onlyvisible','--name','^Kadrilux$')
assert wid
x('windowfocus',wid)
def lines():
    x('mousemove',760,95)  # Keep hover styling out of the row comparison.
    time.sleep(.5)
    im=ImageGrab.grab(xdisplay=os.environ["DISPLAY"])
    assert im.getpixel((980,450))==(40,170,90)
    return [im.getpixel((160,y)) for y in range(90,837)]
def wheel(button,n=1):
    x('mousemove',160,150,'click','--repeat',n,'--delay',30,button)
    return lines()
def offset(a,b):
    return min(range(0,600),key=lambda d:sum(u!=v for u,v in zip(a[d:d+140],b[:140])))
def drag_bar(start, end):
    x('mousemove',694,start,'mousedown',1)
    for i in range(1,11):
        x('mousemove',694,start+(end-start)*i//10)
    x('mouseup',1,'mousemove',760,95)
    time.sleep(.85)

def bar_colors():
    im=ImageGrab.grab(xdisplay=os.environ["DISPLAY"])
    return [im.getpixel((694,y)) for y in (160,770)]

thumb=(130,130,130)
track=(215,215,215)
top=lines()
shot('grid-scroll')
assert bar_colors()==[thumb,track], bar_colors()
one=wheel(5)
dy=offset(top,one)
print('Pixels per wheel notch:',dy)
assert dy==164
assert offset(top,wheel(5,2))==492
assert offset(top,wheel(4,2))==164
assert wheel(4,2)==top
bottom=wheel(5,22)
assert bottom==wheel(5)
assert wheel(4,24)==top
drag_bar(160,805)
assert bar_colors()==[track,thumb], bar_colors()
shot('grid-scroll-end')
assert lines()==bottom
drag_bar(770,100)
assert bar_colors()==[thumb,track], bar_colors()
assert lines()==top
key('ctrl+2')
key('ctrl+1')
assert lines()==top
assert bar_colors()==[thumb,track], bar_colors()
# Only the synthetic files in the sandbox are removed.
for f in sorted(folder.glob('*.png'))[3:]:
    f.unlink()
time.sleep(1)
assert bar_colors()==[(196,196,196)]*2, bar_colors()
print('OK: idle scrollbar, drag to both ends, view switch, no scrollbar for short grid')
key('ctrl+q')
assert p.wait(timeout=4)==0
print('OK: single and rapid notches, selection, direction reversal and both boundaries')
