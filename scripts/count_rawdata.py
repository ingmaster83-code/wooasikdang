#!/usr/bin/env python3
"""_rawdata/{prefix}*.json 샤드의 전체 업소 수(동 레코드의 total 합)를 출력한다. (월간 갱신 워크플로의 전후 비교용)
사용: python scripts/count_rawdata.py fd_
"""
import glob, json, sys
from pathlib import Path

prefix = sys.argv[1] if len(sys.argv) > 1 else "fd_"
root = Path(__file__).parent.parent / "_rawdata"
print(sum(d["total"] for f in sorted(glob.glob(str(root / f"{prefix}*.json"))) for d in json.loads(Path(f).read_text(encoding="utf-8"))))
