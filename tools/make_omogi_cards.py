#!/usr/bin/env python3
"""톡방 · 인스타에 올릴 Omogi 카드뉴스를 만든다 (1080x1350, 7장).

사용: python3 tools/make_omogi_cards.py <앱 화면 캡처 폴더> <결과 폴더>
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
W, H = 1080, 1350
CREAM, INK, SUB, FAINT = (247, 240, 220), (90, 70, 51), (138, 116, 92), (179, 160, 136)
GREEN, PAPER, LINE = (52, 154, 114), (255, 252, 244), (214, 201, 170)
TOTAL = 7


def canvas(n, title=None, sub=None):
    img = Image.new("RGBA", (W, H), CREAM + (255,))
    d = ImageDraw.Draw(img)
    d.text((70, 62), "Omogi", font=font(30, "bold"), fill=GREEN)
    d.text((W - 70, 62), f"{n} / {TOTAL}", font=font(26, "medium"), fill=FAINT, anchor="ra")
    if title:
        d.text((W / 2, 150), title, font=font(62, "bold"), fill=INK, anchor="ma")
    if sub:
        for i, t in enumerate(sub.split("\n")):
            d.text((W / 2, 244 + i * 48), t, font=font(32, "medium"), fill=SUB, anchor="ma")
    return img, d


def bird(img, name, x, y, k, wear=(), right=True):
    im = up.sprites(wear)[name]
    if not right:
        im = im.transpose(Image.FLIP_LEFT_RIGHT)
    big = im.resize((pet.W * k, pet.H * k), Image.NEAREST)
    img.alpha_composite(big, (int(x - 18 * k), int(y - pet.GROUND * k)))


def shot(img, d, path, top, bottom):
    """앱 화면 캡처를 top~bottom 사이에 맞춰 넣는다."""
    im = Image.open(path).convert("RGBA")
    k = min((bottom - top) / im.height, 960 / im.width)
    im = im.resize((round(im.width * k), round(im.height * k)), Image.LANCZOS)
    x, y = (W - im.width) // 2, top + (bottom - top - im.height) // 2
    d.rounded_rectangle((x - 5, y - 5, x + im.width + 4, y + im.height + 4), 26, fill=LINE)
    mask = Image.new("L", im.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, im.width - 1, im.height - 1), 22, fill=255)
    img.paste(im, (x, y), mask)


def ox_card(d, x0, y0):
    """O/X 카드 (정답을 맞힌 모습)."""
    x1, y1 = x0 + 760, y0 + 440
    d.rounded_rectangle((x0, y0, x1, y1), 36, fill=PAPER, outline=LINE, width=3)
    d.text((x0 + 44, y0 + 34), "순환기", font=font(28, "semibold"), fill=SUB)
    d.text((x1 - 44, y0 + 34), "연속 3", font=font(28, "semibold"), fill=GREEN, anchor="ra")
    d.text((x0 + 44, y0 + 96), "심방조동의 심전도에서는", font=font(42, "bold"), fill=INK)
    d.text((x0 + 44, y0 + 156), "톱니 모양의 F파가 보인다.", font=font(42, "bold"), fill=INK)
    for i, letter in enumerate("OX"):
        bx = x0 + 44 + i * 346
        on = letter == "O"
        d.rounded_rectangle((bx, y0 + 250, bx + 326, y0 + 356), 24, fill=GREEN if on else (240, 236, 226))
        d.text((bx + 163, y0 + 303), letter, font=font(60, "bold"), fill=(255, 255, 255) if on else (190, 182, 168), anchor="mm")
    d.text((x0 + 44, y0 + 378), "정답", font=font(30, "bold"), fill=GREEN)


def steps(d, items, y, gap):
    """번호 동그라미 + 굵은 한 줄 + 작은 설명."""
    for i, (head, body) in enumerate(items):
        cy = y + i * gap
        d.ellipse((90, cy, 166, cy + 76), fill=GREEN)
        d.text((128, cy + 38), str(i + 1), font=font(40, "bold"), fill=(255, 255, 255), anchor="mm")
        d.text((200, cy - 4), head, font=font(40, "bold"), fill=INK)
        for j, t in enumerate(body.split("\n")):
            d.text((200, cy + 54 + j * 42), t, font=font(29, "medium"), fill=SUB)


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    src, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    save = lambda img, name: img.convert("RGB").save(out / f"{name}.png")  # noqa: E731

    # 1: 표지
    img, d = canvas(1)
    d.text((W / 2, 230), "Omogi", font=font(150, "bold"), fill=INK, anchor="ma")
    d.text((W / 2, 420), "화면에 사는 작은 뱁새", font=font(50, "semibold"), fill=SUB, anchor="ma")
    bird(img, "front", 250, 900, 11, wear=("scarf", "straw"))
    bird(img, "front", 540, 930, 16, wear=("scarf", "glasses", "gradcap"))
    bird(img, "front", 830, 900, 11, wear=("crown",), right=False)
    d.text((W / 2, 1030), "AI 답변을 기다리는 동안", font=font(46, "bold"), fill=INK, anchor="ma")
    d.text((W / 2, 1096), "국시 O/X 한 문제", font=font(46, "bold"), fill=GREEN, anchor="ma")
    d.text((W / 2, 1220), "Mac · Windows 모두 가능 · 무료", font=font(32, "medium"), fill=FAINT, anchor="ma")
    save(img, "1-표지")

    # 2: O/X
    img, d = canvas(2, "기다리는 동안 한 문제", "Claude · ChatGPT 답변을 기다리면\n오모기가 O/X 카드를 물어 와요")
    ox_card(d, 160, 400)
    bird(img, "happy0", 250, 1130, 10, wear=("scarf", "straw"))
    d.text((440, 960), "25과목 약 2,800문항", font=font(40, "bold"), fill=INK)
    d.text((440, 1022), "과목을 골라서 풀 수도 있어요", font=font(30, "medium"), fill=SUB)
    d.text((440, 1066), "틀려도 깎이는 건 없어요", font=font(30, "medium"), fill=SUB)
    d.text((W / 2, 1230), "문항은 AI가 써서 틀린 것이 섞여 있을 수 있어요", font=font(26, "medium"), fill=FAINT, anchor="ma")
    save(img, "2-문제")

    # 3–5: 앱 화면
    for n, name, file, title, sub in [
        (3, "3-옷장", "page-wardrobe.png", "맞힌 만큼 옷을 사 입혀요", "맞힐 때마다 꼬마 뱁새 1마리\n왕관은 문제를 전부 풀어야 받아요"),
        (4, "4-기록", "page-stats.png", "얼마나 풀었는지 한눈에", "과목 25개가 칸으로 나오고\n많이 풀수록 진한 초록이 돼요"),
        (5, "5-마을", "page-village.png", "친구들의 새가 모이는 마을", "친구를 맺으면 서로의 새가 모이고\n편지도 주고받을 수 있어요"),
    ]:
        img, d = canvas(n, title, sub)
        shot(img, d, src / file, 370, 1290)
        save(img, name)

    # 6: 받는 법
    img, d = canvas(6, "받는 법", "Mac · Windows 모두 가능해요")
    steps(d, [
        ("링크로 들어가요", "github.com/Yunseong-Ko/loading-dose/releases\n에서 Omogi 0.6.0 (링크는 글에 있어요)"),
        ("내 컴퓨터에 맞는 파일 받기", "Mac: Omogi-Mac.zip\nWindows: Omogi-Windows.zip"),
        ("압축을 풀고 실행", "Mac은 Omogi를 \"응용 프로그램\" 폴더로\n옮긴 다음 열어요"),
        ("처음 한 번 뜨는 경고 넘기기", "Mac: 오른쪽 클릭 → \"열기\"\nWindows: \"추가 정보\" → \"실행\""),
    ], 380, 205)
    d.text((W / 2, 1230), "개인이 만든 프로그램이라 경고가 떠요 · 안 되면 물어봐 주세요", font=font(26, "medium"), fill=FAINT, anchor="ma")
    save(img, "6-받는법")

    # 7: 같이 만들어요
    img, d = canvas(7, "같이 만들어요", "코딩을 전혀 몰라도 괜찮아요")
    looks = [("mask", "scrubcap"), ("bowtie", "shades", "phones"), ("scarf", "straw"), ("steth",)]
    for i, wear in enumerate(looks):
        bird(img, "front", 210 + i * 220, 600, 9, wear=wear, right=i < 2)
    for i, (head, body) in enumerate([
        ("문항 검수 · 추가", "틀린 문제 찾기, 새 문제 쓰기"),
        ("도트 그림", "옷, 새 동작, 배경"),
        ("써 보고 의견 주기", "불편한 점, 있었으면 하는 것"),
        ("개발 · 아이디어", "Swift, C# — 몰라도 돼요"),
    ]):
        y = 680 + i * 118
        d.rounded_rectangle((110, y, W - 110, y + 98), 24, fill=PAPER, outline=LINE, width=3)
        d.text((150, y + 49), head, font=font(36, "bold"), fill=INK, anchor="lm")
        d.text((W - 150, y + 49), body, font=font(28, "medium"), fill=SUB, anchor="rm")
    d.text((W / 2, 1200), "자유롭게 연락 주세요", font=font(48, "bold"), fill=GREEN, anchor="ma")
    save(img, "7-같이만들어요")
    print(f"카드 {TOTAL}장 →", out)


if __name__ == "__main__":
    main()
