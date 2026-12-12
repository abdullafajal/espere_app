"""Turns frames from test_preview/guide_video_test.dart into the website's guide videos.

    python3 tool/guide_video.py FRAMES_DIR OUT_DIR clip [clip...]

Draws the finger (a soft dot that presses in, with a ring when it lifts) and the caption under
the screen, then encodes OUT_DIR/<clip>.mp4 (H.264) and a poster OUT_DIR/<clip>.webp.
"""
import os, subprocess, sys, tempfile
from PIL import Image, ImageDraw, ImageFont

S = 1.5  # frames are 1.5x the app's logical size
FONT = os.path.join(os.path.dirname(__file__), '..', 'assets', 'fonts', 'PlusJakartaSans-Bold.ttf')
INK = (20, 20, 20)
PAPER = (245, 246, 242)
CAP_H = 120

def main():
    frames, out, clips = sys.argv[1], sys.argv[2], sys.argv[3:]
    os.makedirs(out, exist_ok=True)
    font = ImageFont.truetype(FONT, 30)
    for clip in clips:
        d = os.path.join(frames, clip)
        log = [l.rstrip('\n').split('\t') for l in open(os.path.join(d, 'log.txt'))]
        tmp = tempfile.mkdtemp()
        lift = 99
        for i, (x, y, down, cap) in enumerate(log):
            im = Image.open(os.path.join(d, f'{i:04d}.png')).convert('RGB')
            w, h = im.size
            canvas = Image.new('RGB', (w, h + CAP_H), PAPER)
            canvas.paste(im, (0, 0))
            over = Image.new('RGBA', canvas.size, (0, 0, 0, 0))
            g = ImageDraw.Draw(over)
            x, y, down = int(x), int(y), down == '1'
            lift = 0 if (not down and i > 0 and log[i - 1][2] == '1') else lift + 1
            if x >= 0:
                cx, cy = x * S, y * S
                r = 26 if down else 32
                g.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(20, 20, 20, 90 if down else 60), outline=(255, 255, 255, 230), width=4)
            if lift < 6 and x >= 0:
                cx, cy = x * S, y * S
                rr = 32 + lift * 9
                g.ellipse([cx - rr, cy - rr, cx + rr, cy + rr], outline=(20, 20, 20, int(160 * (1 - lift / 6))), width=4)
            canvas = Image.alpha_composite(canvas.convert('RGBA'), over).convert('RGB')
            cd = ImageDraw.Draw(canvas)
            cd.rectangle([0, h, w, h + CAP_H], fill=INK)
            if cap:
                tw = cd.textlength(cap, font=font)
                if tw > w - 40:
                    f2 = ImageFont.truetype(FONT, int(30 * (w - 40) / tw))
                else:
                    f2 = font
                tw = cd.textlength(cap, font=f2)
                cd.text(((w - tw) / 2, h + CAP_H / 2), cap, font=f2, fill=(255, 255, 255), anchor='lm')
            canvas.save(os.path.join(tmp, f'{i:04d}.png'))
            if i == min(len(log) - 1, 20):
                canvas.resize((480, int((h + CAP_H) * 480 / w))).save(os.path.join(out, clip + '.webp'), 'WEBP', quality=80)
        subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-framerate', '15', '-i', os.path.join(tmp, '%04d.png'),
                        '-vf', 'scale=480:-2:flags=lanczos', '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-crf', '27',
                        '-preset', 'slow', '-movflags', '+faststart', os.path.join(out, clip + '.mp4')], check=True)
        print(clip, len(log), 'frames', os.path.getsize(os.path.join(out, clip + '.mp4')) // 1024, 'KB')

main()
