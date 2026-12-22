"""Launch a packaged build with a Unicode path in a disposable profile."""
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import time
import zlib

def chunk(tag, data):
    return struct.pack('>I',len(data)) + tag + data + struct.pack('>I',zlib.crc32(tag+data))

def smoke(app):
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        folder = root / 'Снимки 旅行'
        folder.mkdir()
        image = folder / 'зима 雪.png'
        image.write_bytes(b'\x89PNG\r\n\x1a\n' +
                          chunk(b'IHDR',struct.pack('>IIBBBBB',32,32,8,2,0,0,0)) +
                          chunk(b'IDAT',zlib.compress((b'\0'+b'\x20\xc0\x80'*32)*32)) +
                          chunk(b'IEND',b''))
        env = dict(os.environ, HOME=tmp, USERPROFILE=tmp, LOCALAPPDATA=tmp,
                   APPDATA=tmp, XDG_CACHE_HOME=tmp, XDG_STATE_HOME=tmp,
                   XDG_CONFIG_HOME=tmp, QT_QUICK_BACKEND='software',
                   QT_FORCE_STDERR_LOGGING='1', RV_STATS='1')
        if sys.platform.startswith('linux') and not env.get('DISPLAY'):
            env['QT_QPA_PLATFORM']='offscreen'
        # GUI builds on Windows need explicit handles to capture QML errors.
        log = tempfile.TemporaryFile()
        p = subprocess.Popen([str(app),str(folder)],env=env,stdout=log,stderr=log)
        try:
            for _ in range(150):
                if p.poll() is not None:
                    raise RuntimeError(f'viewer exited early with {p.returncode}')
                if next(root.glob('**/thumbs-v1/*/*.png'),None):
                    print('Thumbnail produced by packaged GUI and worker')
                    return
                time.sleep(.1)
            raise RuntimeError('No thumbnail was generated')
        finally:
            if p.poll() is None:
                p.terminate()
            p.wait(timeout=10)
            log.seek(0)
            sys.stderr.buffer.write(log.read())
            log.close()

if __name__ == '__main__':
    smoke(Path(sys.argv[1]).resolve(strict=True))
