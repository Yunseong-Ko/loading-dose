#!/usr/bin/env python3
"""Omogi 소개 영상(0.6.0, 공지방용)의 프레임과 음악을 만든다. 업데이트 영상들과 같은 그림·같은 합성 음색을 쓴다.

사용: python3 tools/make_omogi_promo.py <프레임 폴더> <음악.wav> <앱 화면 캡처 폴더>
캡처 폴더에는 Mac 자체 점검(--wardrobe-selftest)이 만든 page-home.png, page-stats.png, page-wardrobe.png, page-village.png 가 있어야 한다.
그다음 tools/frames_to_mp4.swift 로 영상을 만들고 tools/mux_audio.swift 로 음악을 입힌다.
"""
import math
import pathlib
import sys
import wave

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import make_omogi_demo as demo  # noqa: E402
import make_omogi_teaser as tz  # noqa: E402
import make_omogi_update as up  # noqa: E402
import make_omogi_update_village as vg  # noqa: E402
import make_pet_sprites as pet  # noqa: E402

W, H, FPS = demo.W, demo.H, demo.FPS
FLOOR, BG, INK, SUB, PAPER = demo.FLOOR, demo.BG, demo.INK, demo.SUB, demo.PAPER
font, fly, flap, draw, ease = demo.font, demo.fly, demo.flap, up.draw, demo.ease
GREEN = tz.GREEN
CREAM = (247, 240, 220)

ME = ("scarf", "glasses", "gradcap")
JIWOO = ("scarf", "straw")
SEOYEON = ("crown",)
HOP = ["hop0", "hop1", "hop2"]
CLOTHES = [(("scarf",), "빨간 목도리", "50마리"), (("straw",), "밀짚모자", "100마리"), (("glasses",), "동그란 안경", "150마리"),
           (("mask",), "수술 마스크", "220마리"), (("bowtie",), "나비넥타이", "400마리"), (("phones",), "헤드폰", "650마리"),
           (("shades",), "선글라스", "800마리"), (("santa",), "산타 모자", "1200마리"), (("crown",), "왕관", "문제를 전부 풀면 받아요")]
PAGES = [("홈", "page-home.png"), ("기록", "page-stats.png"), ("옷장", "page-wardrobe.png"), ("마을", "page-village.png")]


def shot(path, max_h=700):
    """앱 화면 캡처를 영상(1600x900)에 올릴 크기로 줄이고 모서리를 둥글린다."""
    im = Image.open(path).convert("RGBA")
    k = min(1.0, max_h / im.height, 1100 / im.width)
    im = im.resize((round(im.width * k), round(im.height * k)), Image.LANCZOS)
    card = Image.new("RGBA", (im.width + 8, im.height + 8), (0, 0, 0, 0))
    d = ImageDraw.Draw(card)
    d.rounded_rectangle((0, 0, card.width - 1, card.height - 1), 22, fill=(214, 201, 170, 255))
    mask = Image.new("L", im.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, im.width - 1, im.height - 1), 18, fill=255)
    card.paste(im, (4, 4), mask)
    return card


def frames(shots):
    """(작은 그림 800x450, 그 위에 원래 해상도로 올릴 것들 [(그림, x, y)]) 를 차례로 낸다."""
    def n(sec):
        return range(int(round(sec * FPS)))

    # 0–2.5초: 제목
    for i in n(2.5):
        img, d = tz.scene("")
        draw(img, "frontBlink" if i in (12, 13) else "tilt" if 20 <= i < 26 else "front", W / 2, 214, 6, wear=ME)
        d.text((W / 2, 238), "Omogi", font=font(50, "bold"), fill=INK, anchor="ma")
        d.text((W / 2, 304), "화면에 사는 작은 뱁새", font=font(24, "medium"), fill=SUB, anchor="ma")
        yield img, []

    # 2.5–6초: 화면 아래를 돌아다닌다
    for i in n(3.5):
        t = i / FPS
        img, d = tz.scene("화면 아래에서 돌아다니고, 졸아요")
        if t < 1.8:
            x = 120 + (t / 1.8) * 300
            draw(img, HOP[i % 3], x, FLOOR - (12 if i % 3 == 1 else 0), 4, wear=ME)
        elif t < 2.4:
            draw(img, "sit0", 420, FLOOR, 4, wear=ME)
        else:
            draw(img, "sleep0" if (i // 5) % 2 == 0 else "sleep1", 420, FLOOR, 4, wear=ME)
        yield img, []

    # 6–10.5초: O/X 한 문제
    for i in n(4.5):
        t = i / FPS
        img, d = tz.scene("AI 답변을 기다리는 동안, O/X 한 문제")
        right = t >= 2.0
        tz.card(img, d, "right" if right else "ask", streak=3 if right else 2)
        draw(img, ("happy0" if i % 2 == 0 else "happy1") if right else "sit0", 180, FLOOR - (6 if right and i % 2 else 0), 4, wear=ME)
        if 1.2 < t < 2.0:
            up.cursor(d, 372, 262)
        up.counter(img, d, 41 if right else 40, bump=4 * max(0, 1 - (t - 2.0) / 0.2) if right else 0)
        if right:
            up.plus(d, 180, FLOOR - 130, t - 2.0)
            d.text((W / 2 + 70, 344), "맞히면 꼬마 뱁새가 한 마리씩 모여요", font=font(16, "medium"), fill=SUB, anchor="ma")
        yield img, []

    # 10.5–15초: 옷
    for i in n(4.5):
        t = i / FPS
        idx = min(len(CLOTHES) - 1, int(t / 0.5))
        wear, name, price = CLOTHES[idx]
        since = t - idx * 0.5
        img, d = tz.scene("모은 꼬마 뱁새로 옷을 사 입혀요")
        pop = 0.5 * max(0, 1 - since / 0.12)
        draw(img, "front", W / 2, 290 - pop * 6, 6 + pop, wear=wear)
        d.text((W / 2, 304), name, font=font(26, "bold"), fill=INK, anchor="ma")
        d.text((W / 2, 342), price, font=font(16, "medium"), fill=GREEN if idx == len(CLOTHES) - 1 else SUB, anchor="ma")
        yield img, []

    # 15–18.5초: 마을
    for i in n(3.5):
        img, d = tz.scene("친구들의 새가 마을에 모여요")
        vg.yard(img, d, i)
        yield img, []

    # 18.5–24.5초: 창 하나 (실제 화면)
    per = 1.5
    for i in n(per * len(PAGES)):
        t = i / FPS
        idx = min(len(PAGES) - 1, int(t / per))
        since = t - idx * per
        img = Image.new("RGBA", (W, H), CREAM + (255,))
        d = ImageDraw.Draw(img)
        d.text((W / 2, 24), "창 하나에서 " + PAGES[idx][0] + " · 기록 · 옷장 · 마을을 오가요" if False else "창 하나에서 전부 — " + PAGES[idx][0], font=font(30, "bold"), fill=INK, anchor="ma")
        over = []
        top = 176
        if idx > 0 and since < 0.3:                      # 앞 화면 위로 새 화면이 미끄러져 들어온다
            prev = shots[idx - 1]
            over.append((prev, (1600 - prev.width) // 2, top))
        cur = shots[idx]
        slide = (1 - ease(since / 0.3)) * 1300
        over.append((cur, int((1600 - cur.width) // 2 + slide), top))
        yield img, over

    # 24.5–28.5초: 끝
    for i in n(4.0):
        img = Image.new("RGBA", (W, H), BG + (255,))
        d = ImageDraw.Draw(img)
        name = "frontBlink" if i in (14, 15) else "tilt" if 22 <= i < 32 else "front"
        side = "frontBlink" if i in (20, 21) else "front"
        draw(img, side, W / 2 - 150, 56 + pet.GROUND * 5, 5, wear=JIWOO)
        draw(img, side, W / 2 + 150, 56 + pet.GROUND * 5, 5, right=False, wear=SEOYEON)
        draw(img, name, W / 2, 40 + pet.GROUND * 7, 7, wear=ME)
        d.text((W / 2, 244), "Omogi", font=font(52, "bold"), fill=INK, anchor="ma")
        d.text((W / 2, 312), "Mac · Windows · 무료 · 테스트 버전", font=font(21, "medium"), fill=SUB, anchor="ma")
        d.text((W / 2, 352), "같이 만들 분도 찾고 있어요", font=font(21, "bold"), fill=GREEN, anchor="ma")
        d.text((W / 2, 392), "제작 @hi20010205", font=font(15, "medium"), fill=(160, 156, 148), anchor="ma")
        yield img, []


# ───────────────────── 음악 (업데이트 영상과 같은 화음·음색) ─────────────────────
SR, BEAT = tz.SR, tz.BEAT
tone, noise, kick, hz = tz.tone, tz.noise, tz.kick, tz.hz


def music(total):
    out = np.zeros(int(SR * (total + 0.5)))
    body = total - 4.0                                   # 여기까지 반복하고, 그 뒤는 마무리

    def put(sig, at):
        i = int(SR * at)
        j = min(len(out), i + len(sig))
        if i < len(out):
            out[i:j] += sig[: j - i]

    def coin(at, up_=0):
        put(tone("sq", 88 + up_, 0.07, 0.11), at)
        put(tone("sq", 93 + up_, 0.16, 0.11), at + 0.07)

    chords = [(60, 64, 67), (55, 59, 62), (57, 60, 64), (53, 57, 60)]         # C  G  Am  F
    tunes = [[72, None, 76, 79, 76, None, 72, 74], [74, None, 79, 83, 79, None, 74, 71],
             [72, None, 76, 81, 76, None, 72, 76], [77, 76, 72, None, 69, 72, 77, None]]
    b = 0
    while b * 2.0 < body:
        t0 = b * 2.0
        ch, tune = chords[b % 4], tunes[b % 4]
        soft = 1.25 <= b < 3.0                           # 조는 장면은 조용히
        lift = 12 if 7.5 <= b < 9.25 else 0              # 마을 장면은 한 옥타브 위로
        if b >= 1:
            for s, m in enumerate(tune):
                if m is not None and t0 + s * 0.25 < body:
                    put(tone("sq", m + lift, 0.24, 0.09 if soft else 0.15), t0 + s * 0.25)
        for s in range(8):
            if t0 + s * 0.25 < body:
                put(tone("pulse", ch[s % 3] + 12, 0.2, 0.07), t0 + s * 0.25)
        for beat in range(4):
            at = t0 + beat * BEAT
            if at < body:
                put(tone("tri", ch[0] - 24 + (7 if beat == 2 else 0), 0.45, 0.30), at)
                if not soft:
                    put(kick(), at)
                put(noise(0.05, 0.10, 90), at + 0.25)
        b += 1
    for s, m in enumerate((79, 84, 88)):                 # 정답
        put(tone("sq", m, 0.12, 0.13), 8.0 + s * 0.1)
    for j in range(len(CLOTHES)):                        # 옷을 갈아입을 때마다
        coin(10.5 + j * 0.5, up_=j)
    for j in range(1, len(PAGES)):                       # 화면이 넘어갈 때
        put(noise(0.07, 0.12, 70), 18.5 + j * 1.5)
    for s, m in enumerate((72, 76, 79, 84, 79, 84, 88)):  # 마무리
        put(tone("sq", m, 0.3, 0.15), body + s * 0.25)
    for m, v in ((48, 0.3), (60, 0.12), (64, 0.12), (67, 0.12), (72, 0.14)):
        tt = np.arange(int(SR * 2.0)) / SR
        f = hz(m)
        w = (2 * np.abs(2 * ((tt * f) % 1) - 1) - 1) if m == 48 else np.where((tt * f) % 1 < 0.5, 1.0, -1.0)
        put(w * np.exp(-tt * 1.6) * v, body + 1.75)
    out = out[: int(SR * total)]
    fade = int(SR * 0.6)
    out[-fade:] *= np.linspace(1, 0, fade)
    out = np.tanh(out * 1.1) * 0.8
    return (out * 32767).astype(np.int16)


def main():
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    d = pathlib.Path(sys.argv[1])
    d.mkdir(parents=True, exist_ok=True)
    src = pathlib.Path(sys.argv[3])
    shots = [shot(src / name) for _, name in PAGES]
    count = 0
    for i, (f, over) in enumerate(frames(shots)):
        big = f.convert("RGBA").resize((W * 2, H * 2), Image.NEAREST)
        for im, x, y in over:
            if x < W * 2:
                big.alpha_composite(im, (x, y))
        big.convert("RGB").save(d / f"{i:04d}.png")
        count += 1
    total = count / FPS
    pcm = music(total)
    with wave.open(sys.argv[2], "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())
    print(f"{count}프레임 ({total:.1f}초) → {d}, 음악 → {sys.argv[2]}")


if __name__ == "__main__":
    main()
