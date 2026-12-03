"""보유 종목 시세 API (#63 GET /prices).

앱이 보유 종목 코드를 보내면 → stock_prices에 이번 장 마감 뒤 가져온 값이 있으면 그대로,
없으면 네이버 증권에서 가져와 저장하고 돌려준다. 그래서 종목 하나당 하루 1번만 가져간다.

- 국내 종목(6자리 코드)만. 해외 종목은 앱이 캡처 값을 그대로 쓴다
- 가져오기 실패 → 예전 값이 있으면 그 값, 없으면 missing
- 로그인한 사용자만 (공개 API로 풀지 않기)
"""
import re
from datetime import datetime, time, timedelta, timezone

import requests
from fastapi import APIRouter, Depends, HTTPException, Query
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from api.auth import CurrentUser, get_current_user
from db.database import get_db
from db.models import StockPrice

router = APIRouter()

KST = timezone(timedelta(hours=9))
CLOSE_AT = time(16, 0)  # 15:30 장 마감 + 시간외 단일가 끝난 뒤
MAX_CODES = 50
CODE_RE = re.compile(r"[0-9A-Z]{6}")  # 005930, 신규 상장 0001A0 같은 영문 포함 코드
SOURCE = "naver"
# shortcut: robots.txt가 모든 봇을 막는 출처 (PM 결정, 2026-12-03). 허락받은 출처가 생기면 fetch_price만 바꾸기
NAVER_URL = "https://m.stock.naver.com/api/stock/{code}/basic"
FALLING = {"4", "5"}  # compareToPreviousPrice.code: 4 하한, 5 하락


def fetch_price(code: str) -> dict | None:
    """종목 1개 시세. 없는 코드·오류면 None. 테스트에서는 이 함수를 가짜로 바꿔 끼운다"""
    try:
        r = requests.get(NAVER_URL.format(code=code), timeout=5, headers={"User-Agent": "Mozilla/5.0"})
        if r.status_code != 200:
            return None
        d = r.json()
        rate = abs(float(d["fluctuationsRatio"]))
        return {
            "name": d["stockName"],
            "price": int(d["closePrice"].replace(",", "")),
            "change_rate": -rate if d["compareToPreviousPrice"]["code"] in FALLING else rate,
            "as_of": d["localTradedAt"],
        }
    except (requests.RequestException, ValueError, KeyError, TypeError) as e:
        print("시세 가져오기 실패:", code, type(e).__name__)
        return None


def last_close(now: datetime) -> datetime:
    """now 직전의 장 마감 시각. 주말은 건너뛰고 공휴일은 모름 (공휴일엔 1번 더 가져올 뿐)"""
    day = now.date() if now.time() >= CLOSE_AT else now.date() - timedelta(days=1)
    while day.weekday() >= 5:
        day -= timedelta(days=1)
    return datetime.combine(day, CLOSE_AT, KST)


def _out(row: StockPrice) -> dict:
    return {"code": row.code, "name": row.name, "price": row.price, "change_rate": row.change_rate,
            "currency": "KRW", "as_of": row.as_of, "source": row.source}


@router.get("/prices")
def get_prices(
    codes: str = Query(..., description="쉼표로 구분한 종목 코드, 최대 50개"),
    db: Session = Depends(get_db),
    user: CurrentUser = Depends(get_current_user),
):
    wanted = list(dict.fromkeys(c.strip().upper() for c in codes.split(",") if c.strip()))
    if not wanted or len(wanted) > MAX_CODES:
        raise HTTPException(status_code=400, detail=f"종목 코드를 1~{MAX_CODES}개 보내 주세요")

    now = datetime.now(KST).replace(microsecond=0)
    fresh_after = last_close(now).isoformat()
    prices, missing = [], []
    for code in wanted:
        row = db.get(StockPrice, code) if CODE_RE.fullmatch(code) else None
        if row is None or row.fetched_at < fresh_after:  # 같은 +09:00 형식이라 문자열 비교 = 시각 비교
            got = fetch_price(code) if CODE_RE.fullmatch(code) else None
            if got:
                row = db.merge(StockPrice(code=code, source=SOURCE, fetched_at=now.isoformat(), **got))
        if row is None:
            missing.append(code)
        else:
            prices.append(_out(row))

    try:
        db.commit()
    except IntegrityError:  # 같은 종목을 동시에 처음 요청 → 먼저 저장한 쪽 값이 남음. 응답은 그대로
        db.rollback()
    return {"prices": prices, "missing": missing}
