"""포트폴리오 캡처 인식 API 테스트. 진짜 AI 대신 run_scan을, 진짜 Firebase 대신 verify_token을 가짜로 바꿔 끼운다."""
import pytest
from fastapi.testclient import TestClient

from api import auth, portfolio
from api.main import app

client = TestClient(app)


@pytest.fixture(autouse=True)
def logged_in(monkeypatch):
    """기본은 로그인한 상태. 로그인 테스트에서만 따로 바꾼다"""
    monkeypatch.setattr(auth, "verify_token", lambda token: {"uid": "test-uid"})

PNG = b"\x89PNG\r\n\x1a\n" + b"0" * 32
RESULT = {"holdings": [{
    "stock_name": "삼성전자", "stock_code": None, "quantity": 3.0,
    "avg_price": 71000.0, "market_value": 225000.0, "currency": "KRW",
}]}


def post(data=PNG, content_type="image/png", headers={"Authorization": "Bearer good"}):
    return client.post("/portfolio/scan", files={"image": ("cap.png", data, content_type)}, headers=headers)


def test_scan_without_token_401(monkeypatch):
    """토큰 없이 부르면 AI를 부르지 않고 401"""
    called = []
    monkeypatch.setattr(portfolio, "run_scan", lambda image, media_type: called.append(1))
    r = post(headers={})
    assert r.status_code == 401
    assert r.json() == {"detail": "로그인한 뒤에 사진으로 불러올 수 있어요"}
    assert called == []


def test_scan_invalid_token_401(monkeypatch):
    """가짜 토큰이면 401"""
    def fake_verify(token):
        raise ValueError("bad token")
    monkeypatch.setattr(auth, "verify_token", fake_verify)
    monkeypatch.setattr(portfolio, "run_scan", lambda image, media_type: RESULT)
    assert post().status_code == 401


def test_scan_ok(monkeypatch):
    got = {}

    def fake(image, media_type):
        got["args"] = (image, media_type)
        return RESULT
    monkeypatch.setattr(portfolio, "run_scan", fake)

    r = post()
    assert r.status_code == 200
    assert r.json() == RESULT
    assert got["args"] == (PNG, "image/png")


def test_scan_jpg_alias(monkeypatch):
    monkeypatch.setattr(portfolio, "run_scan", lambda image, media_type: {"holdings": [], "t": media_type})
    assert post(content_type="image/jpg").json()["t"] == "image/jpeg"


def test_scan_wrong_type_415():
    assert post(content_type="application/pdf").status_code == 415


def test_scan_empty_400():
    assert post(data=b"").status_code == 400


def test_scan_too_big_413(monkeypatch):
    monkeypatch.setattr(portfolio, "MAX_BYTES", 10)
    assert post().status_code == 413


def test_scan_error_422(monkeypatch):
    def fake(image, media_type):
        raise portfolio.portfolio_scan.ScanError("x")
    monkeypatch.setattr(portfolio, "run_scan", fake)
    assert post().status_code == 422


def test_scan_ai_failure_502(monkeypatch):
    def fake(image, media_type):
        raise RuntimeError("network")
    monkeypatch.setattr(portfolio, "run_scan", fake)
    assert post().status_code == 502


def test_run_scan_uses_claude_even_if_llm_provider_is_gemini(monkeypatch):
    """AI/.env의 LLM_PROVIDER=gemini(첨삭용)를 따라가면 서버에 없는 라이브러리를 불러 502가 난다."""
    got = {}
    monkeypatch.setenv("LLM_PROVIDER", "gemini")
    monkeypatch.setattr(portfolio.portfolio_scan, "scan", lambda image, media_type, provider: got.setdefault("p", provider))
    portfolio.run_scan(PNG, "image/png")
    assert got["p"] == "claude"