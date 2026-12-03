#!/usr/bin/env python3
"""공지방에 올릴 Omogi 소개 사진을 만든다 (1600x1200, 제목 + 앱 화면 캡처).

사용: python3 tools/make_omogi_photos.py <앱 화면 캡처 폴더> <결과 폴더>
캡처 폴더는 Mac 자체 점검(--wardrobe-selftest)이 만든 page-*.png 가 있는 곳이다.
"""
import pathlib
import sys

from PIL import Image, ImageDraw

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import make_omogi_demo as demo  # noqa: E402
import make_omogi_update as up  # noqa: E402
import make_pet_sprites as pet  # noqa: E402

font = demo.font
W, H = 1600, 1200
CREAM, INK, SUB, GREEN = (247, 240, 220), (90, 70, 51), (138, 116, 92), (52, 154, 114)

SHOTS = [("2-홈", "page-home.png", "창 하나로 모았어요", "위쪽 메뉴로 홈 · 기록 · 옷장 · 마을 · 편지 · 친구 · 설정을 오갑니다"),
         ("3-기록", "page-stats.png", "얼마나 풀었는지 한눈에", "과목 25개가 칸으로 나오고, 많이 풀수록 진한 초록이 됩니다"),
         ("4-옷장", "page-wardrobe.png", "문제를 맞혀서 옷을 사 입혀요", "맞힐 때마다 꼬마 뱁새 1마리 · 왕관은 문제를 전부 풀어야 받습니다"),
         ("5-마을", "page-village.png", "친구들의 새가 모이는 마을", "공부 중인 친구는 책을 보고, 내 새를 친구 화면에 보낼 수도 있어요")]


def canvas(title, sub):
    img = Image.new("RGBA", (W, H), CREAM + (255,))
    d = ImageDraw.Draw(img)
    d.text((W / 2, 70), title, font=font(64, "bold"), fill=INK, anchor="ma")
    d.text((W / 2, 164), sub, font=font(30, "medium"), fill=SUB, anchor="ma")
    d.text((W / 2, H - 52), "Omogi · 화면에 사는 작은 뱁새 · Mac · Windows 무료", font=font(24, "medium"), fill=(179, 160, 136), anchor="ma")
    return img, d


def bird(img, name, x, y, k, wear=(), right=True):
    im = up.sprites(wear)[name]
    if not right:
        im = im.transpose(Image.FLIP_LEFT_RIGHT)
    big = im.resize((pet.W * k, pet.H * k), Image.NEAREST)
    img.alpha_composite(big, (int(x - 18 * k), int(y - pet.GROUND * k)))


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    src, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)

    # 1: 표지 — 옷을 입은 새들
    img, d = canvas("Omogi", "화면에 사는 작은 뱁새")
    looks = [("scarf", "straw"), ("mask", "scrubcap"), ("scarf", "glasses", "gradcap"), ("bowtie", "shades", "phones"), ("crown",)]
    for i, wear in enumerate(looks):
        big = i == 2
        bird(img, "front", 260 + i * 270, 640 if big else 620, 14 if big else 10, wear=wear, right=i < 3)
    lines = ["화면 아래에서 돌아다니고, 졸고, 둥지를 지어요",
             "AI 답변을 기다리는 동안 국시 O/X 한 문제 (25과목 약 2,800문항)",
             "맞힌 만큼 옷을 사 입히고, 친구들과 마을에 모여요"]
    for i, t in enumerate(lines):
        d.text((W / 2, 760 + i * 62), t, font=font(34, "semibold"), fill=INK, anchor="ma")
    d.text((W / 2, 980), "같이 만들 분도 찾고 있어요", font=font(36, "bold"), fill=GREEN, anchor="ma")
    img.convert("RGB").save(out / "1-표지.png")

    # 2–5: 앱 화면
    for name, file, title, sub in SHOTS:
        img, d = canvas(title, sub)
        im = Image.open(src / file).convert("RGBA")
        k = min(1.0, 860 / im.height, 1300 / im.width)
        im = im.resize((round(im.width * k), round(im.height * k)), Image.LANCZOS)
        x, y = (W - im.width) // 2, 250 + (860 - im.height) // 2
        d.rounded_rectangle((x - 5, y - 5, x + im.width + 4, y + im.height + 4), 26, fill=(214, 201, 170))
        mask = Image.new("L", im.size, 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, im.width - 1, im.height - 1), 22, fill=255)
        img.paste(im, (x, y), mask)
        img.convert("RGB").save(out / f"{name}.png")
    print("사진 5장 →", out)


if __name__ == "__main__":
    main()
