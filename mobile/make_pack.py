#!/usr/bin/env python3
"""packs/parts/*.txt 에서 mobile/제외문항.txt 의 문장을 뺀 앱용 문항 파일을 만든다. 원본은 고치지 않는다.

사용: python3 mobile/make_pack.py
"""
import pathlib
import sys

here = pathlib.Path(__file__).resolve().parent
excluded = {l.strip() for l in (here / "제외문항.txt").read_text(encoding="utf-8").splitlines() if l.strip() and not l.startswith("#")}
out, used, total = [], set(), 0
for f in sorted((here.parent / "packs/parts").glob("*.txt")):
    for line in f.read_text(encoding="utf-8").splitlines():
        q = line.split("|")[0].strip()
        if q in excluded:
            used.add(q)
            continue
        total += "|" in line
        out.append(line)
if excluded - used:   # 원본 문장이 고쳐졌으면 제외가 조용히 풀리지 않게 멈춘다
    sys.exit("원본에서 찾지 못한 제외 문항:\n" + "\n".join(sorted(excluded - used)))
(here / "ios/App/questions.txt").write_text("\n".join(out) + "\n", encoding="utf-8")
print(f"{total}문항, 제외 {len(used)}문항")
