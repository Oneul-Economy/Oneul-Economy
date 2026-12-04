import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// 로그인 (Firebase Auth, #59).
///
/// 흐름: 로그인·가입 화면 → [signInWithEmail] / [signUpWithEmail] → Firebase
/// → Firebase가 로그인 상태를 알려 주면 [loggedIn]이 바뀜 → MY 화면이 다시 그려짐.
/// 서버의 회원 전용 API는 [authHeaders]로 ID 토큰을 실어 보낸다 (서버 확인은 #47).
///
/// Firebase가 켜지지 않았으면(테스트, `flutterfire configure` 전) 늘 로그아웃 상태이고,
/// 로그인을 누르면 "로그인 설정이 아직 안 됐어요"가 나온다.

/// 지금 로그인했는지. 화면은 이 값만 본다.
final loggedIn = ValueNotifier<bool>(false);

/// 로그인 계정의 프로필. 이름을 아직 입력하지 않았으면 이메일 앞부분을 표시한다.
class AccountProfile {
  const AccountProfile({this.name = '', this.email = ''});

  final String name;
  final String email;

  String get label {
    if (name.trim().isNotEmpty) return name.trim();
    final localPart = email.split('@').first.trim();
    return localPart.isEmpty ? '회원' : localPart;
  }
}

final accountProfile = ValueNotifier<AccountProfile>(const AccountProfile());

void _updateAccount(User? user) {
  accountProfile.value = AccountProfile(
    name: user?.displayName ?? '',
    email: user?.email ?? '',
  );
  loggedIn.value = user != null;
}

bool _firebaseReady = false;

/// main()에서 Firebase.initializeApp이 성공한 뒤 한 번 부른다.
void startAuth() {
  _firebaseReady = true;
  _updateAccount(FirebaseAuth.instance.currentUser);
  FirebaseAuth.instance.userChanges().listen(_updateAccount);
}

/// 화면에 그대로 보여 줄 한국어 오류.
class AuthFailure implements Exception {
  const AuthFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

/// 로그인·가입 화면이 받는 함수 모양. 테스트에서는 가짜 함수를 넣는다.
typedef EmailAuth = Future<void> Function(String email, String password);

Future<void> signInWithEmail(String email, String password) => _run(
  () => FirebaseAuth.instance.signInWithEmailAndPassword(email: email, password: password),
);

Future<void> signUpWithEmail(String email, String password) => _run(
  () => FirebaseAuth.instance.createUserWithEmailAndPassword(email: email, password: password),
);

Future<void> signOut() async {
  if (_firebaseReady) await FirebaseAuth.instance.signOut();
  _updateAccount(null);
}

Future<void> saveAccountName(String name) async {
  final trimmed = name.trim();
  if (trimmed.isEmpty) throw const AuthFailure('이름을 입력해 주세요');
  await _run(() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw const AuthFailure('다시 로그인해 주세요');
    await user.updateDisplayName(trimmed);
    _updateAccount(FirebaseAuth.instance.currentUser);
    return null;
  });
}

/// 회원 전용 서버 API에 붙일 헤더. 로그인 안 했으면 빈 Map.
Future<Map<String, String>> authHeaders() async {
  if (!_firebaseReady) return {};
  final token = await FirebaseAuth.instance.currentUser?.getIdToken();
  return token == null ? {} : {'Authorization': 'Bearer $token'};
}

Future<void> _run(Future<Object?> Function() call) async {
  if (!_firebaseReady) throw const AuthFailure('로그인 설정이 아직 안 됐어요');
  try {
    await call();
  } on FirebaseAuthException catch (e) {
    throw AuthFailure(authErrorMessage(e.code));
  }
}

/// Firebase 오류 코드 → 한국어 문구.
String authErrorMessage(String code) => switch (code) {
  // 이메일 열거 보호가 켜진 프로젝트는 틀린 비밀번호·없는 계정 모두 invalid-credential로 온다
  'invalid-credential' || 'wrong-password' || 'user-not-found' => '이메일 또는 비밀번호가 맞지 않아요',
  'email-already-in-use' => '이미 가입된 이메일이에요',
  'invalid-email' => '이메일 형식을 확인해 주세요 (예: name@gmail.com)',
  'weak-password' => '비밀번호가 너무 쉬워요. 더 길게 만들어 주세요',
  'user-disabled' => '사용이 중지된 계정이에요',
  'too-many-requests' => '시도가 너무 많아요. 잠시 후 다시 해 주세요',
  'network-request-failed' => '인터넷 연결을 확인해 주세요',
  _ => '잠시 후 다시 해 주세요 ($code)',
};
