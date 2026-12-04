import json
from pathlib import Path

from fastapi import Depends, FastAPI, HTTPException, Query
from fastapi.middleware.cors import CORSMiddleware # 다른 출처의 요청을 허용한다는데... 어려움(Fluttter의 chrome 요청에서 출처 오류 방지용)
from sqlalchemy import select
from sqlalchemy.orm import Session, selectinload

from api.auth import router as auth_router
from api.portfolio import router as portfolio_router
from api.prices import router as prices_router
from api.stocks import router as stocks_router
from api.schemas import NewsOut, to_out
from db.database import get_db
from db.models import News

app = FastAPI(title="오늘의 경제 API")
app.add_middleware(
    CORSMiddleware,
    allow_origin_regex=r"http://(localhost|127\.0\.0\.1)(:\d+)?",
    allow_methods=["GET", "POST"],
    allow_headers=["Authorization"],
)
app.include_router(auth_router)
app.include_router(portfolio_router)
app.include_router(prices_router)
app.include_router(stocks_router)

@app.get("/news", response_model=list[NewsOut])
def list_news(
    limit: int = Query(20, ge=1, le=100),
    offset: int = Query(0, ge=0),
    db: Session = Depends(get_db),
):
    stmt = (
        select(News)
        .options(selectinload(News.terms))
        .order_by(News.published_at.desc())
        .limit(limit)
        .offset(offset)
    )
    return [to_out(n) for n in db.scalars(stmt)]


@app.get("/news/{news_id}", response_model=NewsOut)
def get_news(news_id: str, db: Session = Depends(get_db)):
    # TODO 4:
    #  - db.get(News, news_id)로 PK 조회 (SELECT ... WHERE id = ?)
    #  - 없으면 raise HTTPException(status_code=404, detail="news not found")
    #  - 있으면 to_out(news) 반환

    news = db.get(News, news_id)
    if news is None:
        raise HTTPException(status_code=404, detail="news not found")
    return to_out(news)


# 퀴즈는 DB에 넣지 않고 AI가 만든 파일을 그대로 준다 (#31 간단 버전)
# shortcut: 파일을 요청마다 읽음, 기사·사용자가 많아지면 news_quizzes 테이블로 (#31 원안)
AI_RESULTS = Path(__file__).resolve().parents[2] / "AI" / "results"


def read_quiz(news_id: str, kind: str) -> dict | None:
    """AI/results/{kind}/{news_id}-{kind}-*.json 중 마지막 파일. kind: quiz(용어) | ox"""
    files = sorted((AI_RESULTS / kind).glob(f"{news_id}-{kind}-*.json"))
    return json.loads(files[-1].read_text(encoding="utf-8")) if files else None


def _quiz_or_404(news_id: str, kind: str, db: Session) -> dict:
    if db.get(News, news_id) is None:  # DB에 있는 id만 파일 이름에 쓰임
        raise HTTPException(status_code=404, detail="news not found")
    quiz = read_quiz(news_id, kind)
    if quiz is None:
        raise HTTPException(status_code=404, detail="quiz not found")
    return quiz


@app.get("/news/{news_id}/quiz")
def get_quiz(news_id: str, db: Session = Depends(get_db)):
    """용어 퀴즈 (quiz.py 결과, #30 형식)"""
    return _quiz_or_404(news_id, "quiz", db)


@app.get("/news/{news_id}/ox-quiz")
def get_ox_quiz(news_id: str, db: Session = Depends(get_db)):
    """OX 퀴즈 (ox_quiz.py 결과)"""
    return _quiz_or_404(news_id, "ox", db)
