"""캡처·직접 입력의 종목명을 국내 종목코드로 연결한다.

한국투자증권 공개 코스피/코스닥 마스터의 코드·한글명 필드를 사용한다.
목록은 첫 요청에 읽고 하루 동안 재사용한다. 비슷한 이름으로 추측하지 않는다.
형식 참고: https://github.com/koreainvestment/open-trading-api/blob/main/backtester/backend/routes/symbols.py
"""
from io import BytesIO
import logging
import re
from threading import Lock
from time import monotonic
import unicodedata
from zipfile import BadZipFile, ZipFile

import requests
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field

from api.auth import CurrentUser, get_current_user

router = APIRouter()
logger = logging.getLogger(__name__)
MASTER_URL = "https://new.real.download.dws.co.kr/common/master/{market}_code.mst.zip"
_catalog: dict[str, set[str]] = {}
_expires = 0.0
_lock = Lock()


def normalize_name(name: str) -> str:
    return re.sub(r"\s+", "", unicodedata.normalize("NFKC", name)).casefold()


def load_catalog() -> dict[str, set[str]]:
    global _catalog, _expires
    with _lock:
        if monotonic() < _expires:
            return _catalog
        try:
            catalog: dict[str, set[str]] = {}
            for market in ("kospi", "kosdaq"):
                response = requests.get(MASTER_URL.format(market=market), timeout=10)
                response.raise_for_status()
                with ZipFile(BytesIO(response.content)) as archive:
                    data = archive.read(f"{market}_code.mst")
                count = 0
                for line in data.splitlines():
                    if len(line) < 61:
                        continue
                    code = line[:9].decode("cp949").strip()
                    if len(code) > 6:
                        code = code[-6:]
                    name = line[21:61].decode("cp949").strip()
                    if re.fullmatch(r"[0-9A-Z]{6}", code) and name:
                        catalog.setdefault(normalize_name(name), set()).add(code)
                        count += 1
                if not count:
                    raise ValueError("empty stock master")
            # 한글로 입력하는 공식 영문명. 부분 검색·보통주/우선주 추측은 하지 않는다.
            if "naver" in catalog:
                catalog[normalize_name("네이버")] = set(catalog["naver"])
            _catalog = catalog
            _expires = monotonic() + 86400
        except (requests.RequestException, BadZipFile, KeyError, ValueError, OSError) as exc:
            logger.warning("종목 목록 갱신 실패: %s", type(exc).__name__)
            _expires = monotonic() + 60  # 장애 때 요청마다 전체 목록을 다시 받지 않는다.
        return _catalog


class ResolveStocks(BaseModel):
    names: list[str] = Field(min_length=1, max_length=50)


@router.post("/stocks/resolve")
def resolve_stocks(body: ResolveStocks, user: CurrentUser = Depends(get_current_user)):
    if any(not name.strip() or len(name) > 100 for name in body.names):
        raise HTTPException(status_code=400, detail="종목명은 1~100자로 보내 주세요")
    catalog = load_catalog()
    if not catalog:
        raise HTTPException(status_code=503, detail="종목 목록을 불러오지 못했습니다")
    matches, missing = [], []
    for name in dict.fromkeys(body.names):
        codes = catalog.get(normalize_name(name), set())
        if len(codes) == 1:
            matches.append({"name": name, "code": next(iter(codes))})
        else:
            missing.append(name)
    return {"matches": matches, "missing": missing}
