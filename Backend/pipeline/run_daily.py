"""매일 실행: 크롤링 → 원문 적재 → (새 기사만) 첨삭 → 검사 → 첨삭 결과 적재.

Backend 폴더에서 Backend 가상환경으로 실행한다.
    python -m pipeline.run_daily                 # 첨삭은 Claude
    python -m pipeline.run_daily --provider gemini

- 크롤링·적재는 Backend/.venv, 첨삭·검사는 AI/.venv의 파이썬으로 각각 실행한다.
- 이미 news에 있는 기사는 다시 첨삭하지 않는다 (AI 비용 절약).
- check.py를 통과한 결과만 load_news로 넣는다.
- 첨삭용 키는 PIPELINE_ENV 파일(기본 ~/pipeline.env)이 있으면 거기서 읽는다.
  API 서버가 읽지 않는 파일이라, 서버의 캡처 인식은 이 키로 켜지지 않는다.
- 한 단계라도 실패가 있으면 마지막에 종료 코드 1 (cron 로그에서 알아채기 위함).
"""
import argparse
import json
import os
import subprocess
import sys
import tempfile
from datetime import datetime, timedelta, timezone
from pathlib import Path

from dotenv import dotenv_values

from db.database import SessionLocal
from db.models import News

KST = timezone(timedelta(hours=9))
BACKEND = Path(__file__).resolve().parent.parent
REPO = BACKEND.parent
AI = REPO / "AI"
RAW_PATH = BACKEND / "pipeline" / "output" / "raw-article.json"


def log(msg):
    print(f"[{datetime.now(KST):%Y-%m-%d %H:%M:%S}] {msg}", flush=True)


def venv_python(folder: Path) -> str:
    """folder/.venv의 파이썬 경로 (Windows·Linux 모두)"""
    win = folder / ".venv" / "Scripts" / "python.exe"
    return str(win if win.exists() else folder / ".venv" / "bin" / "python")


def run(cmd, cwd, env=None) -> int:
    log("실행: " + " ".join(str(c) for c in cmd))
    return subprocess.run(cmd, cwd=cwd, env=env).returncode


def ai_env():
    """첨삭용 환경 변수: 지금 환경 + PIPELINE_ENV 파일 (파일 값이 우선)"""
    env = dict(os.environ)
    env_file = Path(os.getenv("PIPELINE_ENV", "~/pipeline.env")).expanduser()
    if env_file.exists():
        env.update({k: v for k, v in dotenv_values(env_file).items() if v})
        log(f"첨삭 키 파일 사용: {env_file}")
    return env


def main(provider: str) -> int:
    problems = []
    backend_py = venv_python(BACKEND)
    ai_py = venv_python(AI)

    # 1) 크롤링
    if run([backend_py, "pipeline/crawl_news.py"], BACKEND) != 0:
        log("크롤링 실패 → 중단")
        return 1
    raw = json.loads(RAW_PATH.read_text(encoding="utf-8"))
    log(f"크롤링 {len(raw)}개")
    if not raw:
        log("새로 수집한 기사가 없음 → 끝")
        return 0

    # 2) 원문 적재
    if run([backend_py, "-m", "pipeline.load_raw", str(RAW_PATH)], BACKEND) != 0:
        problems.append("load_raw")

    # 3) 아직 첨삭하지 않은 기사만 고르기
    with SessionLocal() as session:
        done = {row[0] for row in session.query(News.id).all()}
    new = [a for a in raw if a["id"] not in done]
    log(f"새 기사 {len(new)}개 (이미 첨삭한 기사 {len(raw) - len(new)}개는 건너뜀)")
    if not new:
        return 1 if problems else 0

    with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False, encoding="utf-8") as f:
        json.dump(new, f, ensure_ascii=False)
        new_path = f.name

    try:
        # 4) 첨삭
        if run([ai_py, "rewrite.py", new_path, "--provider", provider], AI, env=ai_env()) != 0:
            problems.append("rewrite (일부 실패)")
    finally:
        os.unlink(new_path)

    # 5) 검사: 기사마다 check.py를 돌려 통과한 결과만 남김
    passed = []
    for a in new:
        result = AI / "results" / f"{a['id']}-{provider}-v2.json"
        if not result.exists():
            log(f"첨삭 결과 없음: {a['id']}")
            continue
        if run([ai_py, "check.py", str(result.relative_to(AI))], AI) == 0:
            passed.append(result)
        else:
            log(f"검사 실패, 넣지 않음: {result.name}")
            problems.append(f"check {a['id']}")

    # 6) 첨삭 결과 적재
    if passed:
        if run([backend_py, "-m", "pipeline.load_news", *map(str, passed)], BACKEND) != 0:
            problems.append("load_news")

    log(f"끝: 크롤링 {len(raw)}, 새 기사 {len(new)}, 적재 {len(passed)}")
    if problems:
        log("실패: " + ", ".join(problems))
        return 1
    return 0


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="매일 크롤링 → 첨삭 → 적재")
    parser.add_argument("--provider", default="claude", help="첨삭 모델 (기본 claude)")
    sys.exit(main(parser.parse_args().provider))