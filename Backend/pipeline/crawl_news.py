import json
import os
import re
import time
import sys
from datetime import datetime, timedelta, timezone
from email.utils import parsedate_to_datetime

import requests
from bs4 import BeautifulSoup
from dotenv import load_dotenv
from pathlib import Path
HERE = Path(__file__).parent
load_dotenv(HERE / ".env")
OUTPUT_PATH = HERE / "output" / "raw-article.json"

KST = timezone(timedelta(hours=9))

# 매일 크롤링할 종목. code는 문자열(앞의 0 유지), query는 검색하고 기사 제목에서 찾을 단어
STOCKS = [
    {"code": "005930", "name": "삼성전자", "query": "삼성전자"},
    {"code": "000660", "name": "SK하이닉스", "query": "SK하이닉스"},
    {"code": "005380", "name": "현대차", "query": "현대차"},
    {"code": "035420", "name": "NAVER", "query": "네이버"},
    {"code": "035720", "name": "카카오", "query": "카카오"},
]
MAX_ARTICLES = 5  # 종목당

HEADERS = {"User-Agent": "Mozilla/5.0"}

TIMEOUT = 10 # timeout 추가


# ---------- 기사 목록 가져오기 (NAVER API HUB) ----------
def fetch_news_list(query):
    NAVER_CLIENT_ID = os.getenv("NAVER_CLIENT_ID")
    NAVER_CLIENT_SECRET = os.getenv("NAVER_CLIENT_SECRET")
    if not NAVER_CLIENT_ID:
        sys.exit(".env에 NAVER_CLIENT_ID가 없습니다")
    if not NAVER_CLIENT_SECRET:
        sys.exit(".env에 NAVER_CLIENT_SECRET이 없습니다") # 시작할 때 키 확인

    res = requests.get(
        "https://naverapihub.apigw.ntruss.com/search/v1/news",

        params={"query": query, "display": 100, "sort": "date"},
        headers={
            "X-NCP-APIGW-API-KEY-ID": NAVER_CLIENT_ID,
            "X-NCP-APIGW-API-KEY": NAVER_CLIENT_SECRET,
        },
        timeout = TIMEOUT
    )
    res.raise_for_status()

    articles = []
    for item in res.json()["items"]:
        title = BeautifulSoup(item["title"], "html.parser").get_text()
        if query not in title:  # 제목에 검색어(종목명)가 있는 기사만
            continue
        if "n.news.naver.com" not in item["link"]:  # 네이버 뉴스 링크만
            continue
        item["title"] = title #item에 title 추가함
        articles.append(item)
        if len(articles) >= MAX_ARTICLES:
            break
    return articles


# ---------- 본문 추출 ----------
def clean_body(body_tag):
    # 사진, 사진 설명, 스크립트 등 본문이 아닌 태그 제거
    for tag in body_tag.select("span.end_photo_org, em.img_desc, script, style, table"):
        tag.decompose()

    # <br>은 줄바꿈으로, 부제목·블록 태그 뒤에도 줄바꿈
    for br in body_tag.find_all("br"):
        br.replace_with("\n")
    for tag in body_tag.find_all(["b", "strong", "h2", "h3", "h4", "div"]):
        tag.insert_after("\n")
    text = body_tag.get_text()

    text = re.sub(r"\[[^\]]*기자[^\]]*\]", "", text)  # [홍길동 기자 abc@x.com] 형태 바이라인
    text = re.sub(r"[\w.+-]+@[\w-]+\.[\w.]+", "", text)  # 남은 이메일

    lines = []
    for line in text.split("\n"):
        line = line.strip()
        if not line:
            continue
        if any(w in line for w in ("ⓒ", "©", "무단전재", "재배포 금지", "재배포금지")):
            continue  # 저작권 문구 줄 제거
        lines.append(line)
    return "\n".join(lines)


def extract_press(soup):
    # 상단 로고의 alt → 없으면 메타 태그
    logo = soup.select_one(".media_end_head_top_logo img")
    if logo and logo.get("alt"):
        return logo["alt"].strip()
    meta = soup.select_one('meta[property="og:article:author"]')
    if meta and meta.get("content"):
        return meta["content"].split("|")[0].strip()
    return None


def fetch_article(url):
    res = requests.get(url, headers=HEADERS, timeout=TIMEOUT)
    res.raise_for_status()
    soup = BeautifulSoup(res.text, "html.parser")

    body_tag = soup.select_one("#dic_area")
    if body_tag is None:
        return None  # 구조가 다른 페이지면 건너뜀

    title_tag = soup.select_one("#title_area")
    return {
        "title": title_tag.get_text(strip=True) if title_tag else None,
        "body": clean_body(body_tag),
        "press": extract_press(soup),
    }

def naver_article_key(url):
    # https://n.news.naver.com/mnews/article/050/0000112859?sid=101 → "050-0000112859" (언론사번호-기사번호)
    m = re.search(r"/article/(\d+)/(\d+)", url)
    return f"{m.group(1)}-{m.group(2)}" if m else None

# ---------- RawArticle 변환 / 저장 ----------
def to_raw_article(item, article, key, stock):
    published = parsedate_to_datetime(item["pubDate"]).astimezone(KST)
    return {
        "id": f"{published:%Y%m%d}-{stock['code']}-{key}",
        "stock_code": stock["code"],
        "stock_name": stock["name"],
        "press": article["press"],
        "title": article["title"],
        "content": article["body"],
        "url": item["link"],  # 실제로 크롤링한 기사 링크
        "published_at": published.isoformat(),
        "crawled_at": datetime.now(KST).isoformat(timespec="seconds"),
    }


def save_json(data, path=OUTPUT_PATH):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
    print(f"\n저장 완료: {path} ({len(data)}개)")

# ---------- 실행 ----------
if __name__ == "__main__":
    raw_articles = []
    seen = set()    # (종목코드, 기사번호): 같은 실행 안에서 같은 기사를 두 번 넣지 않기
    fetched = {}    # 기사번호 → 본문. 두 종목에 같은 기사가 걸리면 다시 요청하지 않기
    failed = []     # 실패한 링크 저장

    try:
        for stock in STOCKS:
            articles = fetch_news_list(stock["query"])
            print(f"\n[{stock['name']}] 목록 {len(articles)}개 선택됨")

            for item in articles:
                link = item["link"]

                key = naver_article_key(link)  # "050-0000112859"
                if key is None:
                    print(f"기사 번호 없음: {link}")
                    failed.append(link)
                    continue
                if (stock["code"], key) in seen:
                    print(f"중복 기사 건너뜀: {link}")
                    continue
                seen.add((stock["code"], key))

                if key in fetched:
                    article = fetched[key]
                else:
                    time.sleep(1)  # 요청 사이 1초 쉬기
                    try:
                        article = fetch_article(link)
                    except requests.RequestException as e:
                        print(f"기사 가져오기 실패: {link} ({e})")
                        failed.append(link)
                        continue
                    fetched[key] = article

                if article is None:
                    print(f"본문 없음(구조 다름): {link}")
                    failed.append(link)
                    continue

                if not article["press"]:
                    print(f"언론사 정보 없음: {link}")
                    failed.append(link)
                    continue

                if not article["title"]:
                    article = {**article, "title": item["title"]}  # 제목이 없으면 검색 결과 제목

                raw_articles.append(to_raw_article(item, article, key, stock))
                print("수집:", stock["name"], "|", article["press"], "|", article["title"])

    finally:  # 항상 실행됨
        save_json(raw_articles)
        if failed:
            print(f"실패 {len(failed)}개: " + ", ".join(failed))