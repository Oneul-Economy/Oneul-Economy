// 자리표시 파일 (#59). Firebase 프로젝트 권한을 받은 뒤 Frontend 폴더에서
//   flutterfire configure
// 를 실행하면 이 파일이 진짜 설정으로 덮어써진다. 그 전까지 앱은 로그아웃 상태로 동작한다.
import 'package:firebase_core/firebase_core.dart';

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform =>
      throw UnsupportedError('Firebase 설정 전: Frontend에서 flutterfire configure를 실행하세요');
}
