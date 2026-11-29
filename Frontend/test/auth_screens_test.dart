import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneul_economy/auth/auth.dart';
import 'package:oneul_economy/screens/onboarding_auth_screens.dart';

bool _enabled(WidgetTester tester, String label) =>
    tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, label)).onPressed != null;

void main() {
  testWidgets('로그인: 빈칸이면 버튼이 꺼져 있고, 이메일 형식이 틀리면 오류가 보인다', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: EmailLoginScreen()));
    expect(_enabled(tester, '로그인'), isFalse);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'not-an-email');
    await tester.enterText(fields.at(1), 'pw');
    await tester.pump();
    expect(_enabled(tester, '로그인'), isTrue);

    await tester.tap(find.widgetWithText(ElevatedButton, '로그인'));
    await tester.pump();
    expect(find.textContaining('이메일 형식을 확인해 주세요'), findsOneWidget);
  });

  testWidgets('회원가입: 규칙·일치·필수 약관을 모두 채워야 버튼이 켜진다', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SignUpScreen()));
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'jimin@gmail.com');
    await tester.enterText(fields.at(1), 'abcdefgh'); // 숫자 없음
    await tester.enterText(fields.at(2), 'abcdefgh');
    await tester.pump();
    expect(_enabled(tester, '가입하고 계속하기'), isFalse);

    await tester.enterText(fields.at(1), 'abcd1234');
    await tester.pump();
    expect(find.text('비밀번호가 일치하지 않아요'), findsOneWidget);

    await tester.enterText(fields.at(2), 'abcd1234');
    await tester.pump();
    expect(find.text('비밀번호가 일치해요'), findsOneWidget);
    expect(_enabled(tester, '가입하고 계속하기'), isFalse); // 약관 동의 전

    await tester.ensureVisible(find.text('전체 동의'));
    await tester.tap(find.text('전체 동의'));
    await tester.pump();
    expect(_enabled(tester, '가입하고 계속하기'), isTrue);
  });

  testWidgets('로그인: Firebase가 거절하면 그 이유가 보이고, 성공하면 true로 닫힌다', (tester) async {
    final tried = <String>[];
    var accept = false;
    Future<void> fakeSignIn(String email, String password) async {
      tried.add(email);
      if (!accept) throw const AuthFailure('이메일 또는 비밀번호가 맞지 않아요');
    }

    bool? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await Navigator.push<bool>(
            context,
            MaterialPageRoute(builder: (_) => EmailLoginScreen(signIn: fakeSignIn)),
          ),
          child: const Text('열기'),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '  jimin@gmail.com ');
    await tester.enterText(fields.at(1), 'wrong');
    await tester.pump(); // 입력이 반영돼야 버튼이 켜짐
    await tester.tap(find.widgetWithText(ElevatedButton, '로그인'));
    await tester.pumpAndSettle();
    expect(find.text('이메일 또는 비밀번호가 맞지 않아요'), findsOneWidget);
    expect(tried, ['jimin@gmail.com']); // 앞뒤 공백은 빼고 보냄

    accept = true;
    await tester.tap(find.widgetWithText(ElevatedButton, '로그인'));
    await tester.pumpAndSettle();
    expect(find.byType(EmailLoginScreen), findsNothing);
    expect(result, isTrue);
  });

  testWidgets('회원가입: 이미 가입된 이메일이면 버튼 아래에 이유가 보이고 다음 화면으로 안 넘어간다', (tester) async {
    Future<void> fakeSignUp(String email, String password) async =>
        throw const AuthFailure('이미 가입된 이메일이에요');
    await tester.pumpWidget(MaterialApp(home: SignUpScreen(signUp: fakeSignUp)));
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'jimin@gmail.com');
    await tester.enterText(fields.at(1), 'abcd1234');
    await tester.enterText(fields.at(2), 'abcd1234');
    await tester.ensureVisible(find.text('전체 동의'));
    await tester.tap(find.text('전체 동의'));
    await tester.pump();

    await tester.tap(find.widgetWithText(ElevatedButton, '가입하고 계속하기'));
    await tester.pumpAndSettle();
    expect(find.text('이미 가입된 이메일이에요'), findsOneWidget);
    expect(find.byType(SignUpScreen), findsOneWidget);
  });

  test('Firebase 설정 전에 로그인하면 안내 문구로 실패한다 (앱이 죽지 않음)', () async {
    await expectLater(
      signInWithEmail('jimin@gmail.com', 'abcd1234'),
      throwsA(isA<AuthFailure>().having((e) => e.message, 'message', '로그인 설정이 아직 안 됐어요')),
    );
    expect(await authHeaders(), isEmpty);
  });

  test('Firebase 오류 코드를 한국어로 바꾼다', () {
    expect(authErrorMessage('invalid-credential'), '이메일 또는 비밀번호가 맞지 않아요');
    expect(authErrorMessage('email-already-in-use'), '이미 가입된 이메일이에요');
    expect(authErrorMessage('something-new'), contains('something-new'));
  });
}
