#!/usr/bin/env python3
"""
process_data.py (우아식당) - 행안부 LOCALDATA 일반음식점·휴게음식점(카페)·제과점영업 CSV(영업/정상)를
시도별 동 단위 집계 JSON(_rawdata/fd_{시도}.json)과 검색 인덱스(search_index.json)로 가공한다.

- 개별 업소 상세 페이지는 만들지 않는다(약 90만 곳 → 용량 한도). 동×종류 페이지에 오래된 순 상위 N곳만 싣는다.
- 종류 분류는 업태구분명 + 상호 키워드(classify). 편의점·백화점·푸드트럭 등 식당이 아닌 휴게음식점은 제외.
입력: data/raw/{general_restaurants,rest_cafes,bakeries}.csv  (또는 --raw DIR)
출력: _rawdata/fd_{시도}.json, search_index.json
"""
import argparse, json, re, sys
from collections import Counter, defaultdict
from datetime import datetime
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from lib_localdata import *  # noqa

sys.stdout.reconfigure(encoding="utf-8")
ROOT = Path(__file__).parent.parent
YEAR = datetime.now().year

MIN_PAGE = 6      # 동×종류 목록 페이지를 만드는 최소 업소 수
MIN_DONG = 3      # 업소 수가 이보다 적은 동은 페이지를 만들지 않는다(얇은 페이지 방지)
CAP_ROWS = 24     # 목록 페이지에 싣는 업소 수(오래된 순)
HUB_ROWS = 3      # 동 허브 페이지에서 종류별로 보여주는 업소 수

# (종류, slug, 아이콘)
CATS = [
    ("치킨", "chicken", "🍗"), ("피자", "pizza", "🍕"), ("족발·보쌈", "jokbal", "🐖"), ("국밥·탕", "gukbap", "🍲"),
    ("국수·냉면", "noodle", "🍜"), ("고깃집", "bbq", "🥩"), ("중국집", "chinese", "🥢"), ("일식", "japanese", "🍣"),
    ("횟집·해산물", "seafood", "🐟"), ("분식", "bunsik", "🍢"), ("양식", "western", "🍝"), ("뷔페", "buffet", "🍽️"),
    ("패스트푸드", "fastfood", "🍔"), ("호프·술집", "pub", "🍺"), ("카페", "cafe", "☕"), ("베이커리", "bakery", "🥐"),
    ("한식", "korean", "🍚"), ("기타 식당", "etc", "🍴"),
]
CAT_SLUG = {c: (s, i) for c, s, i in CATS}

RX = {
    "치킨": re.compile(r"치킨|통닭|닭강정|후라이드|BBQ|BHC|bhc|교촌|굽네|페리카나|네네|처갓집|노랑통닭|멕시카나|호식이|지코바|60계|오븐에"),
    "피자": re.compile(r"피자|도미노|파파존스|피자헛|PIZZA|Pizza"),
    "족발·보쌈": re.compile(r"족발|보쌈"),
    "국밥·탕": re.compile(r"국밥|해장국|설렁탕|곰탕|순대국|감자탕|삼계탕|추어탕|갈비탕|뼈해장|내장탕|곱도리탕|매운탕|닭한마리|백숙|대구탕|아구탕"),
    "국수·냉면": re.compile(r"칼국수|국수|냉면|막국수|우동|수제비|라면|라멘|쌀국수|밀면|소바|칼제비"),
    "고깃집": re.compile(r"고기|갈비|삼겹|구이|한우|오겹|막창|곱창|대창|양대창|숯불|소고기|돼지|목살|생고기|불고기|육회|등심|꽃등심"),
    "중국집": re.compile(r"짜장|짬뽕|반점|중화|중국|차이|마라|탕수육|딤섬|훠궈|양꼬치"),
    "일식": re.compile(r"초밥|스시|돈까스|돈가스|이자카야|오마카세|사시미|가츠|덮밥|규동|일식|텐동|카츠|라멘"),
    "횟집·해산물": re.compile(r"횟집|활어|물회|복어|대게|조개|장어|해물|꽃게|아구|전복|생선|해산물|회센터|수산"),
    "분식": re.compile(r"김밥|떡볶이|분식|순대|튀김|도시락|토스트|핫도그|만두"),
    "양식": re.compile(r"파스타|스테이크|레스토랑|브런치|이탈리|양식|샌드위치|비스트로"),
    "뷔페": re.compile(r"뷔페|부페"),
    "패스트푸드": re.compile(r"맥도날드|롯데리아|버거킹|KFC|맘스터치|프랭크|써브웨이|서브웨이|버거|햄버거"),
}
UPTAE_CAT = {
    "호프/통닭": "호프·술집", "통닭(치킨)": "치킨", "식육(숯불구이)": "고깃집", "중국식": "중국집", "일식": "일식", "횟집": "횟집·해산물",
    "복어취급": "횟집·해산물", "분식": "분식", "김밥(도시락)": "분식", "경양식": "양식", "외국음식전문점(인도,태국등)": "양식",
    "패밀리레스트랑": "양식", "뷔페식": "뷔페", "패스트푸드": "패스트푸드", "정종/대포집/소주방": "호프·술집", "감성주점": "호프·술집",
    "냉면집": "국수·냉면", "탕류(보신용)": "국밥·탕", "까페": "카페", "라이브카페": "카페", "키즈카페": "카페", "한식": "한식", "기타": "기타 식당",
}
CAFE_UPTAE = {"커피숍": "카페", "다방": "카페", "전통찻집": "카페", "떡카페": "카페", "키즈카페": "카페", "아이스크림": "카페", "패스트푸드": "패스트푸드", "과자점": "베이커리"}
SKIP_UPTAE = {"편의점", "백화점", "고속도로", "철도역구내", "유원지", "극장", "관광호텔", "공항", "푸드트럭", "출장조리", "일반조리판매", "기타 휴게음식점", ""}
ORDER = ["치킨", "피자", "족발·보쌈", "국밥·탕", "국수·냉면", "고깃집", "중국집", "일식", "횟집·해산물", "분식", "양식", "뷔페", "패스트푸드"]


def classify(src, uptae, name):
    if src == "bakeries":
        return "베이커리" if uptae in ("제과점영업", "과자점") else None
    if src == "rest_cafes":
        if uptae in SKIP_UPTAE:
            return None
        return CAFE_UPTAE.get(uptae)
    # general_restaurants
    if uptae in ("출장조리", "푸드트럭"):
        return None
    base = UPTAE_CAT.get(uptae)
    if base in ("카페", "뷔페"):
        return base
    for cat in ORDER:
        if RX[cat].search(name):
            return cat
    return base


def road_name(road):
    m = re.search(r"([가-힣0-9]+(?:로|길))\s*\d", road or "")
    return m.group(1) if m else None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--raw", default=str(ROOT / "data" / "raw"))
    args = ap.parse_args()
    raw = Path(args.raw)

    combos = defaultdict(list)       # (do, sg, dong, cat) -> rows
    roads = defaultdict(Counter)     # (do, sg, dong) -> road Counter
    seen = set()
    stat = Counter()
    for src in ("general_restaurants", "rest_cafes", "bakeries"):
        p = raw / f"{src}.csv"
        for r in read_csv_rows(p):
            if clean(r.get("영업상태명")) != "영업/정상":
                continue
            name = clean(r.get("사업장명"))
            uptae = clean(r.get("업태구분명"))
            cat = classify(src, uptae, name)
            if not cat or not name:
                stat["skip_cat"] += 1
                continue
            road, lot = clean(r.get("도로명주소")), clean(r.get("지번주소"))
            addr = road or lot
            if not addr:
                stat["no_addr"] += 1
                continue
            do, sg, dong = region_of(lot, road)
            if not do or dong == "기타":
                stat["bad_region"] += 1
                continue
            key = (name, addr)
            if key in seen:
                stat["dup"] += 1
                continue
            seen.add(key)
            permit = clean(r.get("인허가일자"))
            py = int(permit[:4]) if re.match(r"(19[5-9]\d|20\d\d)", permit) and int(permit[:4]) <= YEAR else 0
            area = num(r.get("시설총규모")) or num(r.get("소재지면적"))
            combos[(do, sg, dong, cat)].append((py or 9999, name, addr, fmt_tel(r.get("전화번호")), int(area), uptae))
            rn = road_name(road)
            if rn:
                roads[(do, sg, dong)][rn] += 1
            stat["ok"] += 1
        print(f"[{src}] 누적 {stat['ok']:,}", flush=True)

    # 동 단위 레코드
    dongs = {}
    for (do, sg, dong, cat), rows in combos.items():
        rows.sort(key=lambda x: (x[0], x[1], x[2]))
        n = len(rows)
        dated = [x for x in rows if x[0] != 9999]
        areas = [x[4] for x in rows if x[4] > 0]
        cap = CAP_ROWS if n >= MIN_PAGE else HUB_ROWS
        rec = {
            "cat": cat, "n": n, "tel": sum(1 for x in rows if x[3]),
            "avgAge": round(sum(YEAR - x[0] for x in dated) / len(dated), 1) if dated else 0,
            "oldest": [dated[0][1], dated[0][0]] if dated else None,
            "new3": sum(1 for x in dated if x[0] >= YEAR - 3),
            "avgArea": int(sum(areas) / len(areas)) if areas else 0,
            "big": sum(1 for a in areas if a >= 100),
            "rows": [[x[1], x[2], x[3], (x[0] if x[0] != 9999 else 0), x[4], x[5]] for x in rows[:cap]],
        }
        d = dongs.setdefault((do, sg, dong), {"do": do, "sg": sg, "sgSlug": sg.replace(" ", "-"), "dong": dong, "total": 0, "cats": []})
        d["total"] += n
        d["cats"].append(rec)
    out_dir = ROOT / "_rawdata"
    out_dir.mkdir(exist_ok=True)
    for old in out_dir.glob("fd_*.json"):
        old.unlink()
    by_do = defaultdict(list)
    dropped = [k for k, d in dongs.items() if d["total"] < MIN_DONG]
    for k in dropped:
        del dongs[k]
    print(f"업소 {MIN_DONG}곳 미만 동 {len(dropped)}개 제외")
    for key, d in dongs.items():
        d["roads"] = [[n, c] for n, c in roads[key].most_common(3)]
        order = {c: i for i, (c, _, _) in enumerate(CATS)}
        d["cats"].sort(key=lambda c: order[c["cat"]])
        by_do[d["do"]].append(d)
    for do, lst in by_do.items():
        lst.sort(key=lambda d: (d["sg"], d["dong"]))
        (out_dir / f"fd_{do}.json").write_text(json.dumps(lst, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")

    # 검색 인덱스(동·시군구)
    index = []
    sg_tot = Counter()
    for d in dongs.values():
        sg_tot[(d["do"], d["sg"], d["sgSlug"])] += d["total"]
        index.append({"t": f"{d['sg']} {d['dong']}", "do": d["do"], "sg": d["sgSlug"], "dg": d["dong"], "n": d["total"]})
    for (do, sg, slug), n in sg_tot.items():
        index.append({"t": sg, "do": do, "sg": slug, "dg": "", "n": n})
    (ROOT / "search_index.json").write_text(json.dumps(index, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")

    cat_n = Counter()
    page_n = 0
    for (do, sg, dong, cat), rows in combos.items():
        cat_n[cat] += len(rows)
        if len(rows) >= MIN_PAGE:
            page_n += 1
    print(f"총 {stat['ok']:,}곳 / 동 {len(dongs):,}개 / 시군구 {len(sg_tot):,}개 / 동×종류 {len(combos):,}개 (목록 페이지 {page_n:,}개)")
    print("제외:", {k: v for k, v in stat.items() if k != "ok"})
    print("종류별:", dict(cat_n.most_common()))
    sz = sum(f.stat().st_size for f in out_dir.glob("fd_*.json"))
    print(f"_rawdata {sz / 1e6:.1f}MB")


if __name__ == "__main__":
    main()
