"""시세 API 테스트 (#63). 네이버 대신 fetch_price를 가짜로, 로그인은 가짜 사용자로 바꿔 끼운다."""
from datetime import datetime

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from api import prices
from api.auth import CurrentUser, get_current_user
from api.main import app
from db.database import Base, get_db
from db.models import StockPrice

SAMSUNG = {"name": "삼성전자", "price": 200000, "change_rate": 2.3, "as_of": "2026-12-03T20:20:24+09:00"}


@pytest.fixture
def db():
    engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
    Base.metadata.create_all(engine)
    return sessionmaker(bind=engine)


@pytest.fixture
def client(db):
    def override_get_db():
        with db() as s:
            yield s

    app.dependency_overrides[get_db] = override_get_db
    app.dependency_overrides[get_current_user] = lambda: CurrentUser(uid="u1")
    with TestClient(app) as c:
        yield c
    app.dependency_overrides.clear()


@pytest.fixture
def calls(monkeypatch):
    """fetch_price가 불린 코드 목록. 005930만 값이 있고 나머지는 없는 종목"""
    got = []

    def fake(code):
        got.append(code)
        return dict(SAMSUNG) if code == "005930" else None
    monkeypatch.setattr(prices, "fetch_price", fake)
    return got


def test_fetch_once_then_reuse(client, calls):
    """처음엔 가져와서 저장, 같은 장 마감 안에 다시 요청하면 가져오지 않는다."""
    first = client.get("/prices?codes=005930").json()
    second = client.get("/prices?codes=005930").json()
    assert calls == ["005930"]
    assert first == second == {"prices": [{**SAMSUNG, "code": "005930", "currency": "KRW", "source": "naver"}],
                               "missing": []}


def test_stale_refetch_and_fallback(client, calls, db, monkeypatch):
    """지난 마감 전에 가져온 값은 다시 가져오고, 실패하면 예전 값을 그대로 준다."""
    with db() as s:
        s.add(StockPrice(code="000660", name="SK하이닉스", price=1, change_rate=0.0,
                         as_of="2020-01-01T15:30:00+09:00", source="naver", fetched_at="2020-01-01T17:00:00+09:00"))
        s.commit()
    body = client.get("/prices?codes=000660").json()
    assert calls == ["000660"]                     # 오래돼서 다시 시도
    assert body["prices"][0]["price"] == 1         # 실패 → 예전 값
    assert body["missing"] == []


def test_missing_and_bad_codes(client, calls):
    body = client.get("/prices?codes=999999, AAPL ,005930,005930").json()
    assert calls == ["999999", "005930"]           # 형식이 틀린 AAPL은 가져오지 않음, 중복은 1번
    assert [p["code"] for p in body["prices"]] == ["005930"]
    assert body["missing"] == ["999999", "AAPL"]


def test_code_count_limit(client, calls):
    assert client.get("/prices?codes=" + ",".join(f"{i:06d}" for i in range(51))).status_code == 400
    assert client.get("/prices?codes=,").status_code == 400
    assert calls == []


def test_login_required():
    assert TestClient(app).get("/prices?codes=005930").status_code == 401


@pytest.mark.parametrize("now, expected", [
    ("2026-12-03T17:00:00", "2026-12-03T16:00:00"),  # 목 마감 후 → 오늘
    ("2026-12-03T10:00:00", "2026-12-02T16:00:00"),  # 목 장중 → 어제
    ("2026-12-07T10:00:00", "2026-12-04T16:00:00"),  # 월 장중 → 금
    ("2026-12-06T12:00:00", "2026-12-04T16:00:00"),  # 일 → 금
])
def test_last_close(now, expected):
    got = prices.last_close(datetime.fromisoformat(now + "+09:00"))
    assert got.isoformat() == expected + "+09:00"


def test_fetch_price_parses_naver(monkeypatch):
    class Resp:
        status_code = 200

        def json(self):
            return {"stockName": "카카오", "closePrice": "31,650", "fluctuationsRatio": "0.96",
                    "compareToPreviousPrice": {"code": "5"}, "localTradedAt": "2026-12-03T20:20:27+09:00"}
    monkeypatch.setattr(prices.requests, "get", lambda *a, **k: Resp())
    assert prices.fetch_price("035720") == {
        "name": "카카오", "price": 31650, "change_rate": -0.96, "as_of": "2026-12-03T20:20:27+09:00"}
