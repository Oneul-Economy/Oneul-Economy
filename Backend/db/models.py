from sqlalchemy import ForeignKey, JSON, Text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from db.database import Base


class News(Base):
    __tablename__ = "news"

    id: Mapped[str] = mapped_column(primary_key=True)
    stock_name: Mapped[str]
    title: Mapped[str]
    summary: Mapped[str]
    read_minutes: Mapped[int]
    body: Mapped[list[str]] = mapped_column(JSON)
    source_press: Mapped[str]
    source_url: Mapped[str]
    published_at: Mapped[str]
    loaded_from: Mapped[str]

    terms: Mapped[list["NewsTerm"]] = relationship(
        back_populates="news",
        order_by="NewsTerm.position",
        cascade="all, delete-orphan",
    )


class NewsTerm(Base):
    __tablename__ = "news_terms"

    news_id: Mapped[str] = mapped_column(ForeignKey("news.id"), primary_key=True)
    position: Mapped[int] = mapped_column(primary_key=True)
    word: Mapped[str]
    meaning: Mapped[str]

    news: Mapped["News"] = relationship(back_populates="terms")

class RawArticle(Base):
    __tablename__ = "raw_articles"

    id: Mapped[str] = mapped_column(primary_key=True)
    stock_code: Mapped[str]
    stock_name: Mapped[str]
    press: Mapped[str]
    title: Mapped[str]
    content: Mapped[str] = mapped_column(Text)
    url: Mapped[str]
    published_at: Mapped[str]
    crawled_at: Mapped[str]


class StockPrice(Base):
    """종목 시세 캐시 (#63). 종목 하나당 1행, 장 마감 뒤 처음 요청 때 다시 가져온다"""
    __tablename__ = "stock_prices"

    code: Mapped[str] = mapped_column(primary_key=True)  # 국내 6자리 (예: 005930)
    name: Mapped[str]
    price: Mapped[int]          # 원
    change_rate: Mapped[float]  # 전일 대비 %, 하락이면 음수
    as_of: Mapped[str]          # 시세 시각 (+09:00 문자열)
    source: Mapped[str]
    fetched_at: Mapped[str]     # 우리가 가져온 시각 (+09:00 문자열)
