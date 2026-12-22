"""Switch the live UI in both directions and check persistence across launches."""
from base import *

Image.new("RGB",(820,510),"#80d4bc").save(folder/"Lake.png")

def launch(locale):
    env = dict(os.environ, LANG=locale, LC_ALL=locale, LANGUAGE=locale.split("_")[0])
    p = sp.Popen([app,folder],env=env)
    time.sleep(1.2)
    wid = x("search","--onlyvisible","--name","^Kadrilux$")
    assert wid
    x("windowfocus",wid)
    return p

def stop(p):
    key("ctrl+q")
    assert p.wait(timeout=5) == 0

def sample(label):
    time.sleep(.45)
    frame = ImageGrab.grab(xdisplay=os.environ["DISPLAY"])
    frame.save(out/(label+".png"))
    # Toolbar, table headers, localized size/date and the EXIF panel.
    return tuple(frame.crop(box).tobytes() for box in
                 [(85,47,174,73),(45,84,540,114),(385,117,597,145),(974,88,1195,406)])

def choose(xpos):
    click(211,60)
    time.sleep(.3)
    # One format, table mode. The menu moves with the localized toolbar.
    click(xpos,418)
    time.sleep(.35)
    key("Escape")
    x("mousemove",0,0)

p = launch("ru_RU.UTF-8")
key("ctrl+2")
key("i")
ru = sample("locale-ru")
choose(427)
en = sample("locale-en")
assert all(a != b for a,b in zip(en,ru)), "A language-dependent section did not refresh"
stop(p)
p = launch("ru_RU.UTF-8")
key("i")
assert sample("locale-persisted") == en
choose(480)
assert sample("locale-return") == ru
choose(330)
stop(p)
p = launch("en_US.UTF-8")
key("i")
assert sample("locale-system") == en
stop(p)
print("Language switching, localized metadata, persistence and system default OK")
