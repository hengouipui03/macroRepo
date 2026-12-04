"""Misty Village path colours and the white/magenta junction placement start.

Fixture: a real Misty Village frame (P on, mid-match, title bar cropped)."""
from pathlib import Path
import cv2
import numpy as np
import MinimapVision as mv

root = Path(__file__).resolve().parent
frame = mv.read_image(str(root / 'misty-path-fixture.png'))[30:]  # drop the window title bar


def world(image, palette):
    w = mv.World(mv.Vision()); w.static = image
    w.path_palette(palette)
    return w, w.world(0, 0, image.shape[1], image.shape[0])


def points(reply):
    return [tuple(map(int, p.split(','))) for p in reply['points'].split(';') if p]


# The real frame: magenta and white chevrons are read as the lit path, the
# junction is where the white meets the magenta, and placement starts there.
w, scene = world(frame, 'misty')
assert int(scene['path']) > 0, 'Misty path colours not read as path'
assert w.anchor is not None, 'white/magenta junction not found'
ax, ay = w.anchor[0] * 2, w.anchor[1] * 2
assert abs(ax - 436) <= 30 and abs(ay - 426) <= 30, ('junction misplaced', ax, ay)
reply = w.placement_line(48, '-', '-', '-', '0', '0')
first = points(reply)[0]
assert np.hypot(first[0] - ax, first[1] - ay) <= 45, ('placement does not start at the junction', first)
assert 'front' in reply and int(reply['front']) >= 1, 'no lanes both ways from the junction'
ux, uy = map(float, reply['up'].split(','))
assert ux < 0, 'front lane should run toward the white chevrons (left)'

# Junction spots used up ("pathanchor off"): lines start beside the player
# again, anywhere along the lit path; "worldreset" turns the junction back on.
w.path_anchor('off')
reply = w.placement_line(48, '-', '-', '-', '0', '0')
assert 'origin' not in reply, 'junction still used after pathanchor off'
first = points(reply)[0]
assert np.hypot(first[0] - ax, first[1] - ay) > 45, ('fallback still starts at the junction', first)
w.reset()
assert w.anchor_enabled, 'worldreset did not re-enable the junction'

# The usual lime palette keeps its old behaviour on this frame: no junction,
# placement starts beside the player.
w, scene = world(frame, 'lime')
assert w.anchor is None, 'junction used outside Misty Village'

# Synthetic: round pink dots (enemy markers) beside white chevrons are not a
# junction; a magenta band is.
base = np.full((600, 800, 3), 30, np.uint8)
for x in range(120, 380, 60):
    cv2.fillConvexPoly(base, np.array([[x, 320], [x + 30, 340], [x, 360], [x + 15, 340]], np.int32), (235, 215, 205))
dots = base.copy()
for x in range(400, 640, 40):
    cv2.circle(dots, (x, 300), 4, (200, 30, 220), -1)
w, _ = world(dots, 'misty')
assert w.anchor is None, 'enemy dots mistaken for the magenta path'
band = base.copy()
for x in range(420, 700, 60):
    cv2.fillConvexPoly(band, np.array([[x, 320], [x + 30, 340], [x, 360], [x + 15, 340]], np.int32), (200, 30, 220))
cv2.line(band, (400, 318), (700, 318), (200, 30, 220), 3); cv2.line(band, (400, 362), (700, 362), (200, 30, 220), 3)
w, _ = world(band, 'misty')
assert w.anchor is not None and 360 <= w.anchor[0] * 2 <= 440, ('synthetic junction', w.anchor)
print('PASS: Misty path colours read; junction found on the real frame; placement starts there with lanes both ways; pathanchor off falls back to any lit path; lime palette unchanged; enemy dots ignored.')
