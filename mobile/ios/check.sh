#!/bin/bash
# 문항·기록 로직 점검 (시뮬레이터 없이)
set -e
cd "$(dirname "$0")"
T=$(mktemp -d)
swiftc App/Quiz.swift check/main.swift -o "$T/check"
"$T/check" App/questions.txt
