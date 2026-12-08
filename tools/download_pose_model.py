"""Download the official lite pose task once; both Python and APK use this file."""
import hashlib
from pathlib import Path
import urllib.request
import zipfile

URL = 'https://storage.googleapis.com/mediapipe-models/pose_landmarker/pose_landmarker_lite/float16/latest/pose_landmarker_lite.task'
TARGET = Path(__file__).resolve().parents[1] / 'models/pose_landmarker_lite.task'

if __name__ == '__main__':
    if not TARGET.exists():
        part = TARGET.with_suffix('.part')
        urllib.request.urlretrieve(URL, part)
        with zipfile.ZipFile(part) as task:
            if not any('pose_landmarks' in name for name in task.namelist()):
                raise RuntimeError('Not a pose task bundle')
        part.replace(TARGET)
    print('Pose lite:', TARGET.stat().st_size, 'bytes; SHA256', hashlib.sha256(TARGET.read_bytes()).hexdigest())
