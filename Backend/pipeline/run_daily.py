"""매일 실행: 크롤링 → 원문 적재 → (새 기사만) 첨삭 → 검사 → 첨삭 결과 적재.
Backend 폴더에서 Backend 가상환경으로 실행한다.
    python -m pipeline.run_daily                 # 첨삭은 Claude
    python -m pipeline.run_daily --provider gemini
    python -m pipeline.run_daily --skip-crawl    # 크롤링 없이 기존 raw-article.json으로 (테스트용)

- 단계가 실패하면 그 자리에서 멈추고 어느 단계인지 로그에 남긴다.
- 검사(check.py)에 떨어진 기사는 1번 다시 첨삭하고, 그래도 떨어지면 그 기사만 빼고 계속한다.
- load_news에는 이번에 크롤링한 기사의 결과만 넣는다.
- 로그는 화면과 Backend/data/logs/YYYY-MM-DD.log에 함께 남는다 (git 제외).
"""
import argparse
import json
import os
import subprocess
import sys
import tempfile
import traceback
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
LOG_DIR = BACKEND / "data" / "logs"

log_file = None


class StepFailed(Exception):
    """어느 단계에서 멈췄는지 담는 예외."""


def log(msg):
    line = f"[{datetime.now(KST):%Y-%m-%d %H:%M:%S}] {msg}"
    print(line, flush=True)
    if log_file:
        log_file.write(line + "\n")
        log_file.flush()


def venv_python(folder):
    win = folder / ".venv" / "Scripts" / "python.exe"
    return str(win if win.exists() else folder / ".venv" / "bin" / "python")


def child_env(extra=None):
    env = dict(os.environ)
    env["PYTHONIOENCODING"] = "utf-8"  # 자식 프로세스 출력을 utf-8로 받기 (Windows 한글 깨짐 방지)
    env["PYTHONUNBUFFERED"] = "1"  
    if extra:
        env.update(extra)
    return env


def ai_env():
    """AI 스크립트용 환경 변수. PIPELINE_ENV 파일(기본 ~/pipeline.env)이 있으면 그 값을 우선한다."""
    path = Path(os.environ.get("PIPELINE_ENV", Path.home() / "pipeline.env"))
    extra = {}
    if path.exists():
        extra = {k: v for k, v in dotenv_values(path).items() if v is not None}
    return child_env(extra)


def run(cmd, cwd, env=None):
    """명령을 실행하고, 출력을 한 줄씩 화면과 로그 파일에 남긴다. 종료 코드를 돌려준다."""
    log("실행: " + " ".join(str(c) for c in cmd))
    proc = subprocess.Popen(
        cmd, cwd=cwd, env=env or child_env(),
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        text=True, encoding="utf-8", errors="replace",
    )
    for line in proc.stdout:
        print("    " + line.rstrip(), flush=True)
        if log_file:
            log_file.write("    " + line.rstrip() + "\n")
    return proc.wait()


def step(name, cmd, cwd, env=None):
    """실패하면 멈추는 단계."""
    log(f"== {name} ==")
    code = run(cmd, cwd, env)
    if code != 0:
        raise StepFailed(f"{name} (종료 코드 {code})")


def result_path(article, provider):
    return AI / "results" / f"{article['id']}-{provider}-v2.json"


def rewrite(articles, provider, ai_py, force=False):
    with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False, encoding="utf-8") as f:
        json.dump(articles, f, ensure_ascii=False, indent=2)
        path = f.name
    cmd = [ai_py, "rewrite.py", path, "--provider", provider]
    if force:
        cmd.append("--force")
    try:
        return run(cmd, AI, env=ai_env())
    finally:
        os.unlink(path)


def check(path, ai_py):
    return path.exists() and run([ai_py, "check.py", str(path)], AI) == 0


def pipeline(provider, skip_crawl):
    backend_py = venv_python(BACKEND)
    ai_py = venv_python(AI)

    # 1) 크롤링
    if skip_crawl:
        log("== 크롤링 == 건너뜀 (--skip-crawl, 기존 raw-article.json 사용)")
    else:
        step("크롤링", [backend_py, "pipeline/crawl_news.py"], BACKEND)

    raw = json.loads(RAW_PATH.read_text(encoding="utf-8"))
    if not raw:
        log("크롤링된 기사가 없어서 끝냅니다.")
        return 0

    # 2) 원문 적재
    step("원문 적재", [backend_py, "-m", "pipeline.load_raw", str(RAW_PATH)], BACKEND)

    # 3) 새 기사 고르기 (이미 news에 있는 기사는 건너뜀)
    with SessionLocal() as session:
        done = {news_id for (news_id,) in session.query(News.id)}
    new = [a for a in raw if a["id"] not in done]
    log(f"새 기사 {len(new)}개 (이미 첨삭한 기사 {len(raw) - len(new)}개는 건너뜀)")
    if not new:
        log(f"끝: 크롤링 {len(raw)}, 새 기사 0, 적재 0")
        return 0

    # 4) 첨삭
    log("== 첨삭 ==")
    code = rewrite(new, provider, ai_py)
    if code != 0 and not any(result_path(a, provider).exists() for a in new):
        raise StepFailed(f"첨삭 (종료 코드 {code}, 결과 파일 없음)")

    # 5) 검사 → 떨어진 기사는 1번 다시 첨삭
    log("== 검사 ==")
    passed, retry, dropped = [], [], []
    for a in new:
        if check(result_path(a, provider), ai_py):
            passed.append(a)
        else:
            log(f"검사 실패 또는 결과 없음: {a['id']}")
            retry.append(a)

    if retry:
        log(f"== 다시 첨삭 ({len(retry)}개) ==")
        rewrite(retry, provider, ai_py, force=True)
        for a in retry:
            if check(result_path(a, provider), ai_py):
                passed.append(a)
            else:
                log(f"제외: {a['id']} (다시 첨삭해도 검사 실패)")
                dropped.append(a)

    # 6) 첨삭 결과 적재 (이번 기사 결과만)
    if passed:
        files = [str(result_path(a, provider)) for a in passed]
        step("결과 적재", [backend_py, "-m", "pipeline.load_news", *files], BACKEND)

        # 7) 퀴즈 만들기 (API가 AI/results/quiz·ox 파일을 그대로 줌). 실패해도 기사는 그대로, 앱은 "준비 중"
        for script in ("quiz.py", "ox_quiz.py"):
            log(f"== 퀴즈: {script} ==")
            if run([ai_py, script, *files, "--provider", provider], AI, env=ai_env()) != 0:
                log(f"퀴즈 만들기 실패: {script} (기사는 적재됨)")

    log(f"끝: 크롤링 {len(raw)}, 새 기사 {len(new)}, 적재 {len(passed)}, 제외 {len(dropped)}")
    return 0


def main(provider, skip_crawl):
    global log_file
    LOG_DIR.mkdir(parents=True, exist_ok=True)
    log_file = open(LOG_DIR / f"{datetime.now(KST):%Y-%m-%d}.log", "a", encoding="utf-8")
    try:
        log(f"시작 (provider={provider})")
        return pipeline(provider, skip_crawl)
    except StepFailed as e:
        log(f"중단: {e} 단계에서 실패")
        return 1
    except Exception:
        log("중단: 예상하지 못한 오류\n" + traceback.format_exc())
        return 1
    finally:
        log_file.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="매일 크롤링 → 첨삭 → 적재")
    parser.add_argument("--provider", default="claude", choices=["claude", "gemini"])
    parser.add_argument("--skip-crawl", action="store_true",
                        help="크롤링 없이 기존 raw-article.json으로 진행 (테스트용)")
    args = parser.parse_args()
    sys.exit(main(args.provider, args.skip_crawl))