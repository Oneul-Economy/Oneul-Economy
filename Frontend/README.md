# 오늘의 경제 — Flutter 앱

## Android APK 배포

- 다운로드 페이지: https://oneul-economy.web.app (https://oneul-economy.firebaseapp.com 도 같은 사이트)
- Firebase 프로젝트: `oneul-economy`
- API 서버: https://136-66-83-153.sslip.io

웹에서 앱을 실행하는 방식이 아니라, 다운로드 페이지에서 APK를 받아 Android 폰에 설치하는 방식입니다.
`Frontend/`에서 다음 명령으로 업데이트합니다 (JDK·Android SDK·Flutter 및 Firebase 배포 권한 필요).
JDK는 `bin/jlink.exe`가 포함된 전체 JDK를 사용하세요. IDE 실행용 JBR만으로는 Android 빌드가 실패할 수 있습니다.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tool/build-android-release.ps1 -JavaHome "JDK 설치 경로"
node tool/publish-android-release.cjs
firebase deploy --only hosting --project oneul-economy
```

빌드 스크립트는 APK와 파일 해시·버전 정보를 `hosting/downloads/`에 준비합니다.
Firebase Spark 요금제에서는 APK 업로드가 차단됩니다. APK는 기존 공개 GitHub 저장소의 Releases에 올리고,
`firebase.json`은 다운로드 페이지·메타데이터와 GitHub 파일로 이동하는 링크만 배포합니다.
APK 게시에는 기존 GitHub Git 로그인(또는 `GITHUB_TOKEN`)과 저장소 쓰기 권한이 필요합니다.
게시 스크립트는 서명 키나 서버 `.env`를 업로드하지 않으며, 인증 정보도 출력하지 않습니다.

- 첫 배포에서만 빌드 명령에 `-InitializeSigningKey`를 붙이면 `android/release-keystore.jks`와 `android/key.properties`를 생성합니다. Git에서 제외되어 있습니다.
  두 파일은 별도로 안전하게 백업하고 다음 업데이트에도 같은 키를 사용하세요. 사이트에 올리지 않습니다.
- 다른 PC에서는 기존 서명 파일을 복원해야 합니다. 업데이트용 빌드에서 새 키를 만들지 마세요.
- 업데이트할 때 `pubspec.yaml`의 버전·빌드 번호를 올리고 다시 빌드·배포하세요.
- `build/app/outputs/flutter-apk/app-release.apk`가 원본, `hosting/downloads/oneul-economy.apk`가 배포용 복사본입니다.
- Android 앱의 API 요청에는 브라우저 CORS가 적용되지 않습니다. 다운로드 페이지용 CORS 추가는 필요 없습니다.
- 이 APK는 Android 7.0 이상용이며 iPhone에는 설치할 수 없습니다.

## 실행 방법

```bash
cd Frontend
flutter pub get
flutter run -d chrome
```

- Flutter **3.47.9** 이상이 필요해요 (`flutter --version`으로 확인).
- 폰트(Noto Sans KR / Noto Serif KR)는 `assets/fonts/`에 넣어 둬서 인터넷 없이도 떠요. 원본이 너무 커서(굵기당 6~14MB) 자주 쓰는 한글 2,350자 + 영문·숫자·기호만 남긴 파일이에요. 목록에 없는 글자는 기본 폰트로 보여요.

### 오류가 수백 개 뜨거나 `version solving failed`가 나오면

Flutter 버전이 낮은 경우예요. 코드 문제가 아니니 아래 명령을 실행해 주세요.

```bash
flutter upgrade
cd Frontend
flutter pub get
```

그래도 빨간 줄이 남아 있으면 VS Code에서 `Dart: Restart Analysis Server`를 실행해 주세요.

새로 clone하거나 worktree를 만들 때마다 `flutter pub get`도 다시 실행해야 해요.

## CI

`Frontend/`를 수정한 PR을 `develop`·`main`에 올리면 GitHub Actions가 `flutter analyze`와 `flutter test`를 자동으로 돌려요. 올리기 전에 로컬에서 같은 명령으로 미리 확인할 수 있어요.

Flutter 버전을 올릴 때는 `.github/workflows/frontend-ci.yml`의 `flutter-version`과 이 문서의 버전도 같이 바꿔 주세요.

## 폴더 구조

```
Frontend/
├── pubspec.yaml               패키지·assets 등록
├── assets/mock/news.json      샘플 뉴스 (#3 News 형식, 서버 연결 전 임시)
└── lib/
    ├── main.dart              앱 시작점
    ├── models/news.dart       News · Term · NewsSource 데이터 클래스
    ├── theme/app_colors.dart  Figma 색상
    ├── screens/
    │   ├── home_screen.dart         홈 (샘플 JSON 로드 → 카드 표시)
    │   └── news_detail_screen.dart  본문 (#5에서 구현)
    └── widgets/news_card.dart       홈 뉴스 카드
```

## 로그인 (Firebase, #59)

로그인·회원가입은 Firebase Auth(이메일/비밀번호)로 합니다. 로그인 코드는 `lib/auth/auth.dart` 한 곳에 있습니다.

**처음 한 번만** (Firebase 프로젝트 편집자 권한이 있어야 함, 권한은 형유진에게 요청):

```bash
npm install -g firebase-tools        # Firebase CLI
firebase login
dart pub global activate flutterfire_cli
cd Frontend
flutterfire configure                # 프로젝트 선택, 플랫폼은 web·android·ios
```

- `lib/firebase_options.dart`(지금은 자리표시)가 진짜 설정으로 덮어써지고, `android/app/google-services.json`, `ios/Runner/GoogleService-Info.plist`가 생깁니다. **세 파일 모두 커밋합니다.** 안의 API 키는 비밀번호가 아니라 앱 식별용이고, 보안은 Firestore 보안 규칙이 맡습니다.
- 서버용 서비스 계정 키(`firebase-service-account.json`)는 앱에 필요 없고 **절대 커밋하지 않습니다.**
- 설정 전에도 앱은 켜집니다. 로그아웃 상태로 기사·퀴즈를 볼 수 있고, 로그인을 누르면 "로그인 설정이 아직 안 됐어요"가 나옵니다.
- 테스트(`flutter test`)는 Firebase 없이 돌아갑니다. 로그인·가입 화면은 `signIn:` / `signUp:`으로 가짜 함수를 받습니다.

## 디자인

[Figma — 오늘의 경제 홈 화면](https://www.figma.com/design/rOHMIiwk4vIGPQspseCEp1/?node-id=15-2)
