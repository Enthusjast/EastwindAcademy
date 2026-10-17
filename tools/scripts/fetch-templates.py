"""Fetch only Windows templates from the official Godot 4.7 archive via HTTP ranges.
The 1.2GB archive is not downloaded in full. HTTPS transport and ZIP CRC are checked.
"""
import hashlib
import io
import os
from pathlib import Path
import urllib.request
import zipfile

URL = 'https://github.com/godotengine/godot-builds/releases/download/4.7-stable/Godot_v4.7-stable_export_templates.tpz'
class RemoteZip(io.RawIOBase):
    def __init__(self):
        self.url = URL
        with urllib.request.urlopen(urllib.request.Request(URL, method='HEAD')) as response:
            self.length = int(response.headers['Content-Length'])
            self.url = response.url
        self.position = 0
    def seekable(self): return True
    def readable(self): return True
    def tell(self): return self.position
    def seek(self, offset, whence=0):
        self.position = offset if whence == 0 else self.position + offset if whence == 1 else self.length + offset
        return self.position
    def read(self, size=-1):
        size = self.length - self.position if size < 0 else min(size, self.length - self.position)
        if size <= 0: return b''
        request = urllib.request.Request(self.url, headers={'Range': f'bytes={self.position}-{self.position + size - 1}'})
        with urllib.request.urlopen(request, timeout=120) as response:
            if response.status != 206:
                raise RuntimeError('Host did not honor Range; refusing a full archive download')
            data = response.read(size)
        self.position += len(data)
        return data

root = Path(os.environ.get('GODOT_TEMPLATE_DIR', str(Path.home()/'.local/share/godot/export_templates/4.7.stable')))
root.mkdir(parents=True, exist_ok=True)
with zipfile.ZipFile(RemoteZip()) as archive:
    for name in ['windows_release_x86_64.exe', 'windows_debug_x86_64.exe']:
        data = archive.read('templates/' + name)
        (root/name).write_bytes(data)
        print(name, len(data), hashlib.sha256(data).hexdigest())
