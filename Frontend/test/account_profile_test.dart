import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneul_economy/auth/auth.dart';
import 'package:oneul_economy/screens/my_profile_screens.dart';
import 'package:oneul_economy/screens/onboarding_auth_screens.dart';
import 'package:oneul_economy/screens/onboarding_portfolio_screens.dart';

void main() {
  tearDown(() {
    loggedIn.value = false;
    accountProfile.value = const AccountProfile();
  });

  testWidgets('MY는 계정 이름과 변경 사항을 표시하고 다른 계정의 이름을 남기지 않는다', (tester) async {
    loggedIn.value = true;
    accountProfile.value = const AccountProfile(name: '수연', email: 'su@example.com');
    await tester.pumpWidget(const MaterialApp(home: MyTabScreen()));
    expect(find.text('수연'), findsOneWidget);
    expect(find.text('수'), findsOneWidget);
    expect(find.text('김지민'), findsNothing);

    accountProfile.value = const AccountProfile(name: '하늘', email: 'su@example.com');
    await tester.pump();
    expect(find.text('하늘'), findsOneWidget);
    expect(find.text('수연'), findsNothing);

    accountProfile.value = const AccountProfile(email: 'newuser@example.com');
    await tester.pump();
    expect(find.text('newuser'), findsOneWidget);
    expect(find.text('하늘'), findsNothing);

    await signOut();
    await tester.pump();
    expect(find.text('newuser'), findsNothing);
    expect(accountProfile.value.email, isEmpty);
  });

  testWidgets('프로필 편집은 실제 이름과 이메일로 시작한다', (tester) async {
    accountProfile.value = const AccountProfile(name: '수연', email: 'su@example.com');
    await tester.pumpWidget(const MaterialApp(home: ProfileEditScreen()));
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, '수연');
    expect(find.text('su@example.com'), findsOneWidget);
    expect(find.textContaining('jimin@gmail.com'), findsNothing);
  });

  testWidgets('이름을 등록하지 않은 계정의 온보딩에는 샘플 이름이 채워지지 않는다', (tester) async {
    accountProfile.value = const AccountProfile(email: 'newuser@example.com');
    await tester.pumpWidget(const MaterialApp(home: OnboardingBasicInfoScreen()));
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, isEmpty);
    await tester.tap(find.widgetWithText(ElevatedButton, '다음'));
    await tester.pumpAndSettle();
    expect(find.text('이름을 입력해 주세요'), findsOneWidget);
    expect(find.byType(OnboardingBasicInfoScreen), findsOneWidget);
  });

  testWidgets('온보딩 완료 인사에도 현재 계정 이름을 쓴다', (tester) async {
    accountProfile.value = const AccountProfile(name: '수연', email: 'su@example.com');
    await tester.pumpWidget(const MaterialApp(home: OnboardingCompleteScreen()));
    expect(find.text('준비가 끝났어요,\n수연님'), findsOneWidget);
  });
}
