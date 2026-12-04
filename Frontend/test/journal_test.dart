import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneul_economy/screens/journal_screens.dart';

void main() {
  testWidgets('일지를 쓰고 기록하기를 누르면 일지 탭 지난 기록에 남는다', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: JournalTabScreen()));
    final before = journalEntryCount;
    expect(find.text('$before ENTRIES'), findsOneWidget);

    await tester.tap(find.text('기록하기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '오늘 처음 써 보는 테스트 일지');
    await tester.pump();
    await tester.tap(find.text('기록하기'));
    await tester.pumpAndSettle();
    expect(find.byType(JournalCompleteScreen), findsOneWidget);
    expect(find.text('JOURNAL · ${before + 1}번째 기록'), findsOneWidget);

    await tester.tap(find.byTooltip('닫기'));
    await tester.pumpAndSettle();
    expect(journalEntryCount, before + 1);
    expect(find.text('${before + 1} ENTRIES'), findsOneWidget);
    expect(find.text('오늘 처음 써 보는 테스트 일지'), findsOneWidget); // 최신순이라 맨 앞
  });
}
