#!/usr/bin/env python3
"""설정 창에 쓰는 동화책풍 그림을 코드로 그린다 (그림 모델 없이 numpy + Pillow).

결과: omogi/pet/header.png  — 설정 창 맨 위의 언덕 그림 (880x300, 창에서는 절반 크기로 보인다)
      omogi/pet/paper.png   — 창 바탕에 까는 종이결 (256x256, 이어 붙여도 이음매가 없다)
사용: python3 tools/make_storybook.py
같은 씨앗이면 언제나 같은 그림이 나온다.
"""
import math
import pathlib

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "omogi" / "pet"
W, H = 880, 300
rng = np.random.default_rng(7)


def rgb(h):
    return np.array([(h >> 16) & 255, (h >> 8) & 255, h & 255], dtype=np.float32)


def soft_noise(w, h, scale, seed):
    """부드러운 얼룩 (작게 만든 잡음을 키워서)."""
    r = np.random.default_rng(seed)
    small = Image.fromarray((r.random((max(2, h // scale), max(2, w // scale))) * 255).astype(np.uint8))
    return np.asarray(small.resize((w, h), Image.BICUBIC), dtype=np.float32) / 255.0


def grain(img, amount, seed):
    """과슈 물감의 알갱이: 밝기를 조금씩 흔든다."""
    r = np.random.default_rng(seed)
    n = r.normal(0, amount, img.shape[:2]).astype(np.float32)[..., None]
    return np.clip(img + n, 0, 255)


def blend(base, color, mask):
    return base * (1 - mask[..., None]) + color * mask[..., None]


def hill_mask(base_y, amp, waves, seed, edge=2.0):
    """언덕 하나: 사인 곡선 몇 개를 더한 능선 아래가 1."""
    r = np.random.default_rng(seed)
    x = np.arange(W, dtype=np.float32)
    ridge = np.full(W, base_y, dtype=np.float32)
    for k in range(waves):
        ridge += amp / (k + 1) * np.sin(x / W * math.pi * (1.2 + k * 1.7) + r.uniform(0, 6.28))
    y = np.arange(H, dtype=np.float32)[:, None]
    return np.clip((y - ridge[None, :]) / edge, 0, 1), ridge


def blobs(points, radius_range, seed, blur):
    """둥근 덩어리들 (구름, 나무 잎)."""
    r = np.random.default_rng(seed)
    m = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(m)
    for (cx, cy) in points:
        rad = r.uniform(*radius_range)
        d.ellipse([cx - rad, cy - rad * 0.86, cx + rad, cy + rad * 0.86], fill=255)
    return np.asarray(m.filter(ImageFilter.GaussianBlur(blur)), dtype=np.float32) / 255.0


def header():
    # 하늘: 위는 연한 하늘색, 아래로 갈수록 복숭앗빛
    t = np.linspace(0, 1, H, dtype=np.float32)[:, None, None]
    img = np.broadcast_to(rgb(0xcfe6ee) * (1 - t) + rgb(0xfbe6c6) * t, (H, W, 3)).copy()
    img += (soft_noise(W, H, 40, 1)[..., None] - 0.5) * 14          # 붓 자국처럼 얼룩지게

    # 해무리
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    sun = np.exp(-(((xx - 690) / 150) ** 2 + ((yy - 96) / 110) ** 2))
    img = blend(img, rgb(0xfff4cf), np.clip(sun * 0.85, 0, 1))
    disc = np.clip(1 - (np.hypot(xx - 690, yy - 96) - 30) / 2.5, 0, 1)
    img = blend(img, rgb(0xfff9e6), disc)

    # 구름
    for pts, a in (([(150, 62), (182, 52), (214, 64), (246, 70)], 0.92), ([(470, 44), (500, 38), (528, 48)], 0.8),
                   ([(790, 150), (818, 144), (842, 154)], 0.7)):
        m = blobs(pts, (20, 30), 11 + pts[0][0], 5)
        img = blend(img, rgb(0xffffff), np.clip(m * a, 0, 1))

    # 언덕 세 겹 (먼 것부터). 능선 바로 아래는 조금 밝게 칠해 둥근 느낌을 낸다.
    for base_y, amp, waves, seed, col, lit in ((176, 20, 3, 21, 0xb9dcc0, 0xd2ead0), (206, 26, 3, 22, 0x93cda3, 0xb4dfb4),
                                               (244, 18, 2, 23, 0x6fbd8c, 0x92d1a0)):
        m, ridge = hill_mask(base_y, amp, waves, seed)
        depth = np.clip((yy - ridge[None, :]) / 46, 0, 1)
        shade = (rgb(lit)[None, None, :] * (1 - depth[..., None]) + rgb(col)[None, None, :] * depth[..., None])
        shade += (soft_noise(W, H, 18, seed)[..., None] - 0.5) * 16
        img = img * (1 - m[..., None]) + shade * m[..., None]

    # 먼 언덕 위의 작은 집 (빨간 지붕, 노란 창)
    pil = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8))
    d = ImageDraw.Draw(pil, "RGBA")
    hx, hy = 566, 168
    d.rectangle([hx, hy, hx + 34, hy + 24], fill=(253, 244, 224, 255))
    d.polygon([(hx - 6, hy + 2), (hx + 17, hy - 18), (hx + 40, hy + 2)], fill=(222, 112, 92, 255))
    d.rectangle([hx + 6, hy + 8, hx + 14, hy + 16], fill=(250, 206, 104, 255))
    d.rectangle([hx + 21, hy + 10, hx + 28, hy + 24], fill=(150, 104, 74, 255))
    d.rectangle([hx + 26, hy - 16, hx + 31, hy - 4], fill=(198, 96, 80, 255))
    # 굴뚝 연기
    for i, (sx, sy, sr) in enumerate(((hx + 30, hy - 26, 5), (hx + 36, hy - 38, 6), (hx + 30, hy - 52, 7))):
        d.ellipse([sx - sr, sy - sr, sx + sr, sy + sr], fill=(255, 255, 255, 150 - i * 30))

    # 나무: 굽은 줄기와 가지
    trunk = (124, 88, 62, 255)
    d.polygon([(742, 262), (760, 262), (756, 190), (748, 190)], fill=trunk)
    d.line([(752, 204), (724, 170)], fill=trunk, width=6)
    d.line([(752, 196), (786, 162)], fill=trunk, width=6)
    img = np.asarray(pil, dtype=np.float32)

    # 잎: 어두운 덩어리 위에 밝은 덩어리를 겹친다
    crown = [(700, 150), (728, 118), (760, 104), (796, 120), (818, 150), (776, 150), (742, 146), (760, 132)]
    img = blend(img, rgb(0x4fa77a), np.clip(blobs(crown, (30, 40), 31, 2.2) * 1.4, 0, 1))
    lit = [(718, 132), (752, 102), (790, 112), (770, 130)]
    img = blend(img, rgb(0x7fcf97), np.clip(blobs(lit, (16, 24), 32, 4) * 0.9, 0, 1))
    # 열매 몇 알
    pil = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8))
    d = ImageDraw.Draw(pil, "RGBA")
    for (fx, fy) in ((712, 152), (744, 128), (790, 140), (806, 126), (768, 112)):
        d.ellipse([fx - 5, fy - 5, fx + 5, fy + 5], fill=(232, 110, 96, 255))
        d.ellipse([fx - 3, fy - 4, fx, fy - 1], fill=(255, 200, 190, 220))

    # 앞 언덕의 풀과 꽃
    r = np.random.default_rng(41)
    _, front = hill_mask(244, 18, 2, 23)
    for _ in range(170):
        x = int(r.uniform(6, W - 6))
        y = int(r.uniform(front[x] + 8, H - 4))
        if y >= H:
            continue
        d.line([(x, y), (x + r.uniform(-2, 2), y - r.uniform(4, 9))], fill=(86, 160, 112, 170), width=2)
    for _ in range(44):
        x = int(r.uniform(10, W - 10))
        y = int(r.uniform(front[x] + 10, H - 8))
        col = [(255, 250, 240, 255), (252, 208, 106, 255), (244, 160, 160, 255)][int(r.integers(0, 3))]
        s = r.uniform(2.6, 4.2)
        d.ellipse([x - s, y - s, x + s, y + s], fill=col)
        d.ellipse([x - 1.2, y - 1.2, x + 1.2, y + 1.2], fill=(240, 170, 70, 255))

    # 종이에 인쇄한 듯한 알갱이와, 아래로 갈수록 창 바탕색에 스며드는 끝
    img = grain(np.asarray(pil, dtype=np.float32), 5.5, 51)
    fade = np.clip((np.arange(H, dtype=np.float32) - (H - 46)) / 46, 0, 1)[:, None]
    img = img * (1 - fade[..., None]) + rgb(0xf7f0dc) * fade[..., None]
    Image.fromarray(np.clip(img, 0, 255).astype(np.uint8)).save(OUT / "header.png")


def paper():
    """이어 붙일 수 있는 종이결: 크림색 위에 아주 옅은 얼룩과 섬유."""
    n = 256
    r = np.random.default_rng(61)
    base = np.broadcast_to(rgb(0xf7f0dc), (n, n, 3)).copy()
    # 가장자리가 맞물리게: 잡음을 주기적으로 만든다 (푸리에 공간에서 낮은 주파수만 남긴다)
    f = np.fft.fft2(r.normal(0, 1, (n, n)))
    ky, kx = np.meshgrid(np.fft.fftfreq(n), np.fft.fftfreq(n), indexing="ij")
    low = np.real(np.fft.ifft2(f * np.exp(-(kx ** 2 + ky ** 2) * 900)))
    low = (low - low.mean()) / low.std()
    fine = r.normal(0, 1, (n, n))
    base += low[..., None] * 2.6 + fine[..., None] * 1.5
    Image.fromarray(np.clip(base, 0, 255).astype(np.uint8)).save(OUT / "paper.png")


if __name__ == "__main__":
    header()
    paper()
    print("그림 2장 →", (OUT / "header.png").relative_to(ROOT), (OUT / "paper.png").relative_to(ROOT))
