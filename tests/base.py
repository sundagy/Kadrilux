"""Only run in a disposable profile with a dedicated virtual X server."""
import os
from pathlib import Path
import subprocess as sp
import time
from PIL import Image, ImageGrab, ImageDraw

if os.environ.get('KADRILUX_UI_TEST') != 'xvfb':
    raise SystemExit('Run tests/run-x11.sh under Xvfb')
app = Path(os.environ['KADRILUX_APP']).resolve(strict=True)
folder = Path.home() / 'demo'
folder.mkdir()
out = Path(os.environ['KADRILUX_RESULTS'])

def x(*args):
    return sp.run(['xdotool', *map(str,args)], stdout=sp.PIPE, text=True).stdout.strip()

def shot(name):
    ImageGrab.grab(xdisplay=os.environ["DISPLAY"]).save(out / (name + '.png'))

def key(k):
    x('key',k)
    time.sleep(.35)

def click(a,b):
    x('mousemove',a,b,'click',1)
