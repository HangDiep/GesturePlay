"""Optional public Google test images as fake camera input; never opens a webcam."""
from pathlib import Path
from urllib.request import urlretrieve
import cv2
import numpy as np


def write_camera(root, name, image):
    scale = min(640 / image.shape[1], 480 / image.shape[0])
    image = cv2.resize(image, (round(image.shape[1] * scale), round(image.shape[0] * scale)))
    padded = np.full((480, 640, 3), 255, dtype=np.uint8)
    y, x = (480 - image.shape[0]) // 2, (640 - image.shape[1]) // 2
    padded[y:y + image.shape[0], x:x + image.shape[1]] = image
    frame = cv2.cvtColor(padded, cv2.COLOR_BGR2YUV_I420).tobytes()
    with (root / (name + '.y4m')).open('wb') as out:
        out.write(b'YUV4MPEG2 W640 H480 F30:1 Ip A1:1 C420jpeg\n')
        for _ in range(60):
            out.write(b'FRAME\n')
            out.write(frame)


if __name__ == '__main__':
    root = Path(__file__).resolve().parents[1] / '.cache/web-vision-fixtures'
    root.mkdir(parents=True, exist_ok=True)
    for name in ('right_hands', 'pose'):
        path = root / (name + '.jpg')
        if not path.exists():
            urlretrieve('https://storage.googleapis.com/mediapipe-assets/' + name + '.jpg', path)
        image = cv2.imread(str(path))
        if image is None:
            raise RuntimeError('Unreadable fixture: ' + name)
        write_camera(root, name, image)
        if name == 'right_hands':
            # Google right_hands.jpg has TWO RIGHT hands, not a left/right pair.
            # Crop one; mirror a copy to test a genuine opposite-handed pair.
            single = image[:, 360:]
            write_camera(root, 'single_right', single)
            write_camera(root, 'two_hands', np.concatenate([cv2.flip(single, 1), single], axis=1))
    print('Fake-camera fixtures ready. No webcam was accessed.')
