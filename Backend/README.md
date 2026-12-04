# Backend

뉴스 크롤러, 서버 DB, 앱이 부르는 API가 들어 있는 폴더입니다.

```
pipeline/output/raw-article.json (크롤러 결과)
   │  python -m pipeline.load_raw      JSON → DB (raw_articles, 원문)
AI/results/*-v2.json (첨삭 결과)
   │  python -m pipeline.load_news     JSON → DB (news, news_terms)
   ▼
data/oneul.db
   │  uvicorn api.main:app             DB → JSON
   ▼
GET /news, GET /news/{id}  →  Flutter 앱
```

앱에는 첨삭 결과(`news`)만 나갑니다. 원문(`raw_articles`)은 API로 보이지 않습니다.

| 폴더 | 내용 |
| --- | --- |
| `pipeline/` | 뉴스 크롤러(`crawl_news.py`, 실행 방법은 [`pipeline/README.md`](pipeline/README.md)), 원문 넣기(`load_raw.py`), 첨삭 결과 넣기(`load_news.py`) |
| `db/` | DB 연결(`database.py`), 테이블 정의(`models.py`), 테이블 만들기(`init_db.py`) |
| `api/` | API 주소와 처리 함수(`main.py`), 응답 형식(`schemas.py`), 로그인 토큰 확인(`auth.py`), 캡처 인식(`portfolio.py`) |
| `tests/` | API 테스트 (`pytest`) |
| `data/` | SQLite DB 파일(`oneul.db`)이 생기는 곳. git에 올리지 않음 |

## 처음 세팅

**모든 명령은 `Backend` 폴더에서 실행합니다.**

### 1. 가상환경 만들기

```bash
python -m venv .venv
```

- Mac/Linux에서 `python`이 없으면 `python3`을 쓰세요.
- 가상환경 폴더 이름은 처음부터 `.venv`로 만드세요. 만든 뒤에 이름을 바꾸면 동작하지 않습니다. 이름이 틀렸다면 지우고 다시 만드세요.

### 2. 가상환경 켜기

```bash
# Mac/Linux
source .venv/bin/activate

# Windows (PowerShell)
.venv\Scripts\Activate.ps1
```

프롬프트 앞에 `(.venv)`가 붙으면 성공입니다. 터미널을 새로 열 때마다 다시 켜야 합니다.

### 3. 라이브러리 설치

```bash
pip install -r requirements.txt
```

크롤러와 서버가 같은 `requirements.txt`를 씁니다.

### 4. DB 만들기

```bash
python -m db.init_db
```

아래처럼 나오면 성공입니다. `data/oneul.db`가 생깁니다.

```
테이블: ['news', 'news_terms', 'raw_articles']
```

- **꼭 `Backend` 폴더에서 `-m`으로 실행하세요.** `python db/init_db.py`로 실행하거나 다른 폴더에서 실행하면 `No module named 'db'` 오류가 납니다.
- 여러 번 실행해도 됩니다. 없는 테이블만 새로 만들고, 있는 테이블과 데이터는 그대로 둡니다.

### 5. 샘플 데이터 넣기 (앱 화면 확인용)

이미 저장소에 있는 첨삭 결과와 목업으로 DB를 빨리 채웁니다. 크롤링부터 직접 돌리려면 아래 [전체 실행 순서](#전체-실행-순서-크롤링--첨삭--적재--api)를 따르세요.

```bash
python -m pipeline.load_news "../AI/results/*-v2.json" ../docs/mock/news.json
```

- 원문을 넣지 않았기 때문에 기사마다 `원문 없음: {id}` 경고가 나옵니다. 이 경우에는 정상입니다.
- 넣을 파일을 인자로 직접 지정합니다. `*`가 들어간 패턴은 따옴표로 감싸세요 (Windows PowerShell은 `*`를 펼쳐 주지 않음).
- 정식 첨삭 결과는 **v2만** 넣습니다. v1과 v2는 id가 같아서, 같이 지정하면 그 기사는 건너뛰고 경고가 나옵니다.
- 같은 파일을 다시 넣으면 새로 추가되지 않고 갱신됩니다 (upsert). 용어 목록도 새 파일 내용으로 바뀝니다.
- 마지막에 `넣음 N개, 건너뜀 M개, 실패 K개`가 나옵니다. 깨진 파일이 있으면 그 파일만 빼고 넣은 뒤 **종료 코드 1**로 끝납니다.

### 6. 서버 켜기

```bash
uvicorn api.main:app --reload
```

- 브라우저에서 http://127.0.0.1:8000/docs 를 열면 API 목록이 나옵니다. 각 API를 펼쳐 **Try it out → Execute**로 바로 요청해 볼 수 있습니다.
- `--reload`: 코드를 저장하면 서버가 자동으로 다시 켜집니다.
- 끌 때는 `Ctrl+C`.
- `GET`은 명령어가 아닙니다. 터미널에서 요청하려면 다른 창에서 `curl http://127.0.0.1:8000/news`를 쓰세요.

| 요청 | 응답 |
| --- | --- |
| `GET /news?limit=20&offset=0` | News 배열, 최신순. `limit`은 1~100 |
| `GET /news/{id}` | News 하나. 없으면 `404` + `{"detail": "news not found"}` |
| `GET /news/{id}/quiz` | 용어 퀴즈. `AI/results/quiz/{id}-quiz-*.json`을 그대로 응답. 파일이 없으면 `404` + `quiz not found` (#31 간단 버전) |
| `GET /news/{id}/ox-quiz` | OX 퀴즈. `AI/results/ox/{id}-ox-*.json`을 그대로 응답. 없으면 `404` |
| `GET /me` | 로그인한 사용자 `{"uid", "email"}`. 아래 [로그인](#로그인-firebase) 참고 |
| `POST /portfolio/scan` | 보유 종목 캡처 이미지(`image`) → `{"holdings": [...]}`. 아래 [캡처 인식](#캡처-인식-post-portfolioscan) 참고 |
| `GET /prices?codes=005930,000660` | 로그인 필요. 국내 종목 시세 `{"prices": [{code, name, price, change_rate, currency, as_of, source}], "missing": [...]}`. 코드 최대 50개. 종목마다 장 마감(16:00) 뒤 처음 요청 때만 네이버 증권에서 가져오고 나머지는 저장한 값 (#63) |

응답 형식은 `docs/data-format.md`의 `News`(#3)와 같습니다.

### 7. 앱에서 접속할 주소

| 앱 실행 환경 | 서버 주소 |
| --- | --- |
| Chrome (`flutter run -d chrome`), iOS 시뮬레이터 | `http://localhost:8000` (앱 기본값, `Frontend/lib/api/api_config.dart`) |
| Android 에뮬레이터 | `http://10.0.2.2:8000` (에뮬레이터 안에서 `127.0.0.1`은 에뮬레이터 자신을 가리킴) |
| 실제 휴대폰 | 같은 Wi-Fi에서 `http://<컴퓨터 IP>:8000`. 서버를 `uvicorn api.main:app --host 0.0.0.0`으로 켜야 함 |

- 기본값이 아닌 주소는 `flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000`처럼 지정합니다.
- Chrome에서 실행한 앱은 다른 포트에서 요청하기 때문에 CORS 설정이 필요합니다. `api/main.py`에서 `localhost`, `127.0.0.1`(포트 무관)의 GET·POST 요청과 `Authorization` 헤더를 허용해 두었습니다.

### 8. 테스트

```bash
pytest
```

- 진짜 DB(`data/oneul.db`)는 건드리지 않습니다. 테스트마다 메모리 DB를 새로 만들어 씁니다.
- `StarletteDeprecationWarning ... httpx2` 경고가 하나 나오는데, 결과와는 상관없습니다.

## 전체 실행 순서 (크롤링 → 첨삭 → 적재 → API)

기사 하나가 같은 id(`{발행일}-{종목코드}-{언론사번호}-{기사번호}`)로 끝까지 이어집니다.

```
1. crawl_news.py   네이버 뉴스 → pipeline/output/raw-article.json (RawArticle 배열)
2. load_raw        raw-article.json → DB raw_articles
3. rewrite.py      raw-article.json → AI/results/{id}-{모델}-v2.json (News)
4. check.py        첨삭 결과 검사. 실패한 결과는 DB에 넣지 않음
5. load_news       첨삭 결과 → DB news, news_terms
6. 서버            GET /news, GET /news/{id}
```

- 1·2·5·6은 `Backend` 가상환경, 3·4는 `AI` 가상환경에서 실행합니다 (AI 세팅은 [`AI/README.md`](../AI/README.md)).
- 지금은 단계마다 직접 실행합니다. 한 번에 돌리는 스크립트는 자동 실행(스케줄러) 단계에서 만듭니다.

### 1. 크롤링 (Backend)

```bash
cd Backend
python pipeline/crawl_news.py
```

`저장 완료: ... (N개)`가 나오면 성공입니다. 키 설정은 [`pipeline/README.md`](pipeline/README.md) 참고.

### 2. 원문 넣기 (Backend)

```bash
python -m pipeline.load_raw pipeline/output/raw-article.json
```

- `원문 N개 (새로 M개, 갱신 K개)`가 나옵니다. 같은 기사를 다시 넣으면 새로 추가되지 않고 갱신됩니다 (upsert).
- 같은 실행 안에 같은 id가 두 번 있으면 처음 것만 넣고 경고합니다.
- 필드가 빠졌거나 값이 문자열이 아닌 기사는 그 기사만 빼고 넣은 뒤 **종료 코드 1**로 끝납니다.

### 3. 첨삭 (AI)

```bash
deactivate
cd ../AI

# Mac/Linux
source .venv/bin/activate
# Windows (PowerShell)
.venv\Scripts\Activate.ps1

python rewrite.py ../Backend/pipeline/output/raw-article.json
```

- 결과: `AI/results/{기사 id}-{모델}-v2.json`. 기사 하나가 실패해도 나머지는 계속하고, 마지막에 실패 id를 출력합니다 (종료 코드 1).
- 이미 첨삭한 기사(결과 파일이 있는 기사)는 AI를 부르지 않고 건너뜁니다. 마지막에 `첨삭 N개, 건너뜀 M개, 실패 K개`가 나옵니다.
- 다시 첨삭하려면 `--force`를 붙입니다. 다시 첨삭하면 내용이 바뀌므로 그 기사의 퀴즈도 다시 만듭니다 (`AI/README.md` 참고).

### 4. 결과 검사 (AI)

이번에 크롤링한 기사의 결과만 검사합니다.

```bash
# Mac/Linux
IDS=$(python -c "import json; print(' '.join(a['id'] for a in json.load(open('../Backend/pipeline/output/raw-article.json', encoding='utf-8'))))")
python check.py $(for i in $IDS; do echo "results/$i-*-v2.json"; done)

# Windows (PowerShell)
$ids = (Get-Content ..\Backend\pipeline\output\raw-article.json -Raw -Encoding UTF8 | ConvertFrom-Json).id
python check.py ($ids | ForEach-Object { "results/$_-*-v2.json" })
```

- 종료 코드 `0`이면 통과입니다 (`echo $?`, PowerShell은 `echo $LASTEXITCODE`).
- 실패한 기사(예: 본문에 없는 용어)는 그 결과 파일을 지우고 3단계를 다시 실행합니다. 파일이 없는 그 기사만 다시 첨삭되고 나머지는 건너뜁니다. 그다음 다시 검사합니다. 계속 실패하면 그 기사는 5단계에서 빼고 넣습니다.

### 5. 첨삭 결과 넣기 (Backend)

4단계와 같은 id 목록으로 넣습니다.

```bash
deactivate
cd ../Backend

# Mac/Linux
source .venv/bin/activate
python -m pipeline.load_news $(for i in $IDS; do echo "../AI/results/$i-*-v2.json"; done)

# Windows (PowerShell)
.venv\Scripts\Activate.ps1
python -m pipeline.load_news ($ids | ForEach-Object { "../AI/results/$_-*-v2.json" })
```

- `넣음 N개, 건너뜀 M개, 실패 K개`가 나옵니다.
- 넣는 기사의 id가 `raw_articles`에 없으면 `원문 없음: {id}` 경고가 나옵니다 (넣는 것은 막지 않음). **2단계를 했는데 이 경고가 나오면 id 형식이 어긋난 것**입니다.
- `"../AI/results/*-v2.json"`처럼 전부 넣으면 예전에 만든 다른 기사 결과까지 들어가고, 그 기사들은 원문이 없어서 `원문 없음` 경고가 나옵니다.

### 6. 서버에서 확인 (Backend)

```bash
uvicorn api.main:app --reload
```

http://127.0.0.1:8000/docs 에서 `GET /news`로 목록을, `GET /news/{id}`로 크롤링한 기사 id 그대로 첨삭 결과를 확인합니다.

### 다시 실행할 때

1~5를 다시 돌리면 겹치는 기사는 **추가되지 않고 갱신**됩니다. 행 개수로 확인할 수 있습니다.

```bash
python -c "import sqlite3; c=sqlite3.connect('data/oneul.db'); print({t: c.execute(f'select count(*) from {t}').fetchone()[0] for t in ('raw_articles','news')})"
```

`raw_articles`와 `news`는 2단계의 "새로 M개"만큼만 늘어나야 합니다.

### 커밋하지 않는 것

테스트로 실행하면 아래 파일이 바뀌거나 생깁니다. 커밋하지 말고 되돌리세요.

| 파일 | 되돌리기 |
| --- | --- |
| `Backend/pipeline/output/raw-article.json` | `git restore Backend/pipeline/output/raw-article.json` |
| `AI/results/`의 새 결과 파일 | `git clean -n AI/results`로 목록 확인 후 `git clean -f AI/results` |
| `Backend/data/oneul.db` | `.gitignore`로 이미 제외됨 |

### 매일 자동 실행

위 순서를 `run_daily` 하나로 실행합니다. Backend 폴더에서 Backend 가상환경으로 실행합니다.

```bash
python -m pipeline.run_daily                 # 첨삭은 Claude
python -m pipeline.run_daily --skip-crawl    # 크롤링 없이 기존 raw-article.json으로 (테스트용)
```

- 실패한 단계에서 멈추고, 로그는 `Backend/data/logs/YYYY-MM-DD.log`에 남습니다.
- 검사에 떨어진 기사는 1번 다시 첨삭하고, 그래도 떨어지면 빼고 계속합니다.
- 서버에서는 cron으로 매일 07:00 KST에 실행합니다. VM 시간대가 UTC라서 22시로 적습니다.

```
0 22 * * * cd /home/prescrafttt/Oneul-Economy/Backend && flock -n /tmp/run_daily.lock .venv/bin/python -m pipeline.run_daily >> data/logs/cron.log 2>&1
```

- `flock`은 이미 실행 중이면 새 실행을 건너뛰게 합니다. 두 실행이 겹치면 `raw-article.json`을 서로 덮어써서 검사가 실패합니다.
- 서버에서 손으로 실행할 때도 `flock -n /tmp/run_daily.lock`을 붙여서 실행합니다.

SQLite가 서버 디스크에 있어서 GitHub Actions 예약 실행으로는 DB에 쓸 수 없습니다.

## 환경 변수 파일

키는 세 군데에 나눠 넣습니다. 모두 `.gitignore`로 제외되어 있으니 **절대 커밋하지 마세요.** 키 이름은 저장소 루트의 `.env.example` 참고.

| 파일 | 넣는 것 | 쓰는 곳 |
| --- | --- | --- |
| `Backend/.env` | `FIREBASE_CREDENTIALS` | 로그인 토큰 확인 (`GET /me`) |
| `Backend/pipeline/.env` | `NAVER_CLIENT_ID`, `NAVER_CLIENT_SECRET` | 크롤러 |
| `AI/.env` | `LLM_PROVIDER`, `ANTHROPIC_API_KEY` 등 | 첨삭(`rewrite.py`), 서버의 캡처 인식 |

## DB 위치 바꾸기 (선택)

기본 DB는 `Backend/data/oneul.db`입니다. 다른 DB를 쓰려면 환경 변수 `DATABASE_URL`을 지정합니다.

```bash
DATABASE_URL=sqlite:////절대/경로/test.db python -m db.init_db
```

비워 두거나 지정하지 않으면 기본값을 씁니다.

## 테이블

| 테이블 | 내용 |
| --- | --- |
| `raw_articles` | 크롤러가 모은 원문 (`RawArticle` 형식, #3) |
| `news` | AI 첨삭 결과 (`News` 형식, #3) |
| `news_terms` | 기사별 용어. `news`의 `terms`를 한 줄씩 나눠 저장 |
| `stock_prices` | 종목 시세 캐시 (`GET /prices`). 종목 하나당 1행 |

- 시간(`published_at`, `crawled_at`)은 받은 문자열 그대로 저장합니다. `DateTime`으로 바꾸면 SQLite에서 `+09:00`이 사라지기 때문입니다.
- 실제로 만들어진 테이블 구조는 `sqlite3 data/oneul.db ".schema"`로 확인할 수 있습니다.

## 테이블 구조를 바꿨을 때

이 프로젝트는 마이그레이션 도구(Alembic)를 쓰지 않습니다. `init_db`는 **이미 있는 테이블의 열을 바꾸지 않습니다.**

- 새 테이블 추가: `python -m db.init_db`만 다시 실행하면 됩니다.
- 기존 테이블의 열을 바꿈: `data/oneul.db`를 지우고 `python -m db.init_db`를 다시 실행한 뒤, 데이터를 다시 넣습니다.


## 로그인 (Firebase)

앱은 Firebase로 로그인하고, 서버는 앱이 보낸 ID 토큰만 확인합니다. 사용자 데이터(프로필, 저장, 일지)는 Firestore에 있고 서버 DB에는 저장하지 않습니다.

### 설정
1. Firebase 서비스 계정 키(JSON)를 `Backend/firebase-service-account.json`으로 저장 (**절대 커밋 금지**)
   - Firebase 프로젝트의 소유자·편집자는 콘솔 → 프로젝트 설정 → 서비스 계정 → **새 비공개 키 생성**으로 각자 만들면 됩니다. 키 파일을 채팅으로 주고받지 마세요.
   - 프로젝트 권한이 필요하면 형유진에게 요청
2. `Backend/.env`에 경로 추가
   ```
   FIREBASE_CREDENTIALS=firebase-service-account.json
   ```

키가 없어도 서버는 켜지고 `/news`는 동작합니다. 로그인이 필요한 API만 `500 firebase not configured`가 됩니다.

### API
| 요청 | 응답 |
| --- | --- |
| `GET /me` (헤더 `Authorization: Bearer <ID 토큰>`) | `{"uid": "...", "email": "..."}` |
| 토큰 없음 | `401 {"detail": "login required"}` |
| 잘못되거나 만료된 토큰 | `401 {"detail": "invalid token"}` |

로그인이 필요한 API를 새로 만들 때는 `user: CurrentUser = Depends(get_current_user)`를 붙이면 됩니다 (`api/auth.py`).

## 캡처 인식 (`POST /portfolio/scan`)

증권 앱 보유 종목 캡처를 받아 `AI/portfolio_scan.py`로 읽고 `{"holdings": [...]}`를 돌려줍니다.

- `LLM_PROVIDER`와 상관없이 **Claude**를 씁니다. `AI/.env`에 `ANTHROPIC_API_KEY`가 있어야 합니다 (서버가 `AI/portfolio_scan.py`를 불러올 때 `AI/.env`를 읽음).
- 캡처 원본은 저장하지 않습니다 (디스크·DB·로그 X).
- png·jpeg·webp·gif, 10MB까지. 형식 오류 `415`, 빈 파일 `400`, 용량 초과 `413`, 인식 실패 `422`, AI 오류 `502`.
- 로그인한 사용자만 호출할 수 있습니다 (`Depends(require_login)` → `get_current_user`).

## 종목명으로 시세 연결

캡처에 종목코드가 없어도 앱이 `POST /stocks/resolve`로 이름을 보내 코드를 확인한 뒤
기존 `GET /prices`로 시세를 요청합니다. 직접 입력하거나 종목명을 수정한 경우에도 같은 흐름을 씁니다.

- 요청: `{"names": ["삼성전자", "SK하이닉스"]}` (Firebase ID 토큰 필요, 한 번에 최대 50개)
- 응답: `{"matches": [{"name": "삼성전자", "code": "005930"}], "missing": [...]}`
- 한국투자증권 공개 코스피·코스닥 마스터를 첫 요청 때 받아 하루 동안 메모리에 캐시합니다.
  서버에서 `https://new.real.download.dws.co.kr`에 HTTPS로 접근할 수 있어야 합니다. API 키는 필요 없습니다.
- 공백·영문 대소문자를 정리한 이름이 정확히 일치하고 코드가 하나인 경우만 연결합니다.
  `네이버`는 `NAVER`와 연결합니다. 잘린 이름·중복 이름·목록에 없는 종목은 추측하지 않습니다.
- 기존 시세 조회 정책은 그대로입니다. 국내 종목만 지원하며 해외 시세는 조회하지 않습니다.
- 목록 다운로드 실패 시 기존 메모리 목록을 사용하고, 목록이 전혀 없으면 `503`을 반환합니다.
- 앱에서 **시세 새로고침**을 누르면 기존에 코드 없이 등록한 종목도 다시 확인합니다.
  배포 서버에도 이 변경을 반영하고 재시작해야 합니다. 앱만 수정하면 새 API는 `404`가 됩니다.
