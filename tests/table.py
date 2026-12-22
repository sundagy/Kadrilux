"""Folder details, selection, ordering and single-image preview without thumbnails under Xvfb."""
from base import *

items = [
    ('Архив с длинным именем файла и номером фотографии 007.png', (740, 410), 'red'),
    ('Лес.webp', (900, 600), 'lime'),
    ('Море.jpg', (640, 480), 'blue'),
    ('Снимок.png', (320, 220), 'yellow'),
]
for name, size, color in items:
    Image.new('RGB', size, color).save(folder / name)
(folder / 'Ошибка.png').write_bytes(b'invalid')
def launch():
    p = sp.Popen([app, folder], stderr=sp.PIPE, text=True)
    time.sleep(1.2)
    wid = x('search','--onlyvisible','--name','^Kadrilux$')
    assert wid, p.stderr.read() if p.poll() is not None else 'No window'
    x('windowfocus',wid)
    return p

def close(p):
    key('ctrl+q')
    assert p.wait(timeout=4) == 0
    log = p.stderr.read()
    print(log)
    assert all('.qml:' not in line or 'Ошибка.png: Unsupported image format' in line for line in log.splitlines())
    return log

def hit(a,b):
    click(a,b)
    time.sleep(.28)

def frame():
    return ImageGrab.grab(xdisplay=os.environ["DISPLAY"])

def selected(*rows):
    im = frame()
    actual = [n for n in range(5) if im.getpixel((46,131+30*n)) == (86,86,86)]
    assert actual == list(rows), (actual, rows)

def preview(rgb):
    pixel = frame().getpixel((970,460))
    assert max(abs(a - b) for a,b in zip(pixel, rgb)) < 8, (pixel, rgb)

def drag_bar(start, end):
    x('mousemove', *start, 'mousedown', 1)
    for i in range(1, 11):
        x('mousemove', *(a + (b-a)*i//10 for a,b in zip(start, end)))
    x('mouseup', 1, 'mousemove', 760, 95)
    time.sleep(.9)

def check_view(rgb):
    assert max(abs(a - b) for a,b in zip(frame().getpixel((640,460)), rgb)) < 8
    key('Escape')

p = launch()
hit(235,60)
hit(450,110)
shot('table-menu')
key('Escape')
shot('table-overview')
selected(0)
preview((255,0,0))
key('Down')
preview((0,255,0))
key('shift+Down')
shot('table-select')
selected(1,2)
preview((0,0,255))
key('ctrl+1')
key('ctrl+2')
selected(1,2)
key('Escape')
selected(2)
hit(290,98)  # JPEG first
selected(0)
hit(290,98)  # JPEG last
selected(4)
hit(390,98)  # ascending pixels
selected(2)
hit(390,98)
selected(1)
hit(490,98)  # bytes
selected(4)
hit(620,98) # modification time
hit(120,98)  # name
selected(2)
key('Return')
check_view((0,0,255))
selected(2)
x('mousemove',180,161,'click','--repeat','2','--delay',100,1)
time.sleep(.6)
check_view((0,255,0))
selected(1)
hit(235,60)
hit(394,338) # PNG only
key('Escape')
key('End')
selected(2)
key('ctrl+1')
key('ctrl+2')
selected(2)
key('Return')
check_view((255,255,0))
close(p)

p = launch()
shot('table-start')
selected(0)
preview((255,0,0))
hit(170,191)
selected(2)
preview((0,0,255))
key('Home')
preview((255,0,0))
key('i')
key('F9')
shot('table-panels')
key('i')
key('F9')
before = frame().crop((340,119,445,143)).tobytes()
Image.new('RGB',(1260,820),'black').save(folder / items[0][0])
time.sleep(.8)
preview((0,0,0))
assert before != frame().crop((340,119,445,143)).tobytes()
for i in range(100):
    Image.new('RGB',(10+i,20),'pink').save(folder/f'я{i:03}.png')
time.sleep(1)
# The scrollbar must remain visible at rest and have its own drag area.
shot('table-scroll')
thumb = (130,130,130)
track = (215,215,215)
assert frame().getpixel((693,190)) == thumb
assert frame().getpixel((693,760)) == track
drag_bar((693,190), (693,790))
assert frame().getpixel((693,190)) == track
assert frame().getpixel((693,760)) == thumb
selected()
preview((0,0,0))
drag_bar((693,760), (693,125))
selected(0)
key('i')
key('F9')
shot('table-scroll-panels')
assert frame().getpixel((350,833)) == thumb
drag_bar((350,833), (660,833))
assert frame().getpixel((350,833)) == track
key('i')
key('F9')
selected(0)
print('idle and draggable scrollbars OK')
key('End')
shot('table-end')
preview((255,192,203))
assert frame().getpixel((46,821)) == (86,86,86)
key('Home')
selected(0)
key('Page_Down')
selected()
key('Page_Up')
selected(0)
x('mousemove',200,201,'click','--repeat',5,5)
time.sleep(.8)
selected()
preview((0,0,0))
key('Home')
selected(0)
log = close(p)
assert 'cache hits=0 writes=0 fallback=0' in log
warm = [line for line in log.splitlines() if line.startswith('frames warmed=')]
assert warm and all('warmed=0 reused=0' in line for line in warm), warm
print('table ordering, selection, filter, opening, scrolling and single preview without thumbnails OK')
