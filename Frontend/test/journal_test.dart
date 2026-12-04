import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneul_economy/models/news.dart';
import 'package:oneul_economy/screens/journal_screens.dart';
import 'package:oneul_economy/screens/main_shell.dart';
import 'package:oneul_economy/screens/news_detail_screen.dart';

Future<void> writeAndSave(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump();
  await tester.tap(find.text('기록하기'));
  await tester.pumpAndSettle();
  expect(find.byType(JournalCompleteScreen), findsOneWidget);
}

void main() {
  tearDown(() => MainShell.tab.value = MainShell.home);

  testWidgets('일지를 쓰고 기록하기를 누르면 일지 탭 지난 기록에 남는다', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: JournalTabScreen()));
    final before = journalEntryCount;
    expect(find.text('$before ENTRIES'), findsOneWidget);

    await tester.tap(find.text('기록하기'));
    await tester.pumpAndSettle();
    await writeAndSave(tester, '오늘 처음 써 보는 테스트 일지');
    expect(find.text('JOURNAL · ${before + 1}번째 기록'), findsOneWidget);

    await tester.tap(find.byTooltip('닫기'));
    await tester.pumpAndSettle();
    expect(journalEntryCount, before + 1);
    expect(find.text('${before + 1} ENTRIES'), findsOneWidget);
    expect(find.text('오늘 처음 써 보는 테스트 일지'), findsOneWidget); // 최신순이라 맨 앞
  });

  testWidgets('기사에서 쓴 일지도 일지에서 보기를 누르면 일지 탭으로 간다', (tester) async {
    final news = News.fromJson({
      'id': 'test-001',
      'stock_name': '테스트전자',
      'title': '테스트 기사',
      'summary': '요약',
      'read_minutes': 3,
      'body': ['문단'],
      'terms': <Map<String, dynamic>>[],
      'source': {
        'press': '테스트일보',
        'url': 'https://example.com',
        'published_at': '2026-11-05T09:00:00+09:00',
      },
    });
    await tester.pumpWidget(const MaterialApp(home: MainShell()));
    await tester.pumpAndSettle();

    // 기사 탭 → 본문 → 생각 남기기로 일지 쓰기를 연 상황
    MainShell.tab.value = MainShell.articles;
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push(MaterialPageRoute(builder: (_) => NewsDetailScreen(news: news)));
    nav.push(MaterialPageRoute(builder: (_) => JournalWriteScreen(news: news)));
    await tester.pumpAndSettle();
    await writeAndSave(tester, '기사 보고 남기는 일지');

    await tester.tap(find.text('일지에서 보기'));
    await tester.pumpAndSettle();
    expect(find.byType(JournalCompleteScreen), findsNothing);
    expect(find.byType(NewsDetailScreen), findsNothing);
    expect(MainShell.tab.value, MainShell.journal);
    expect(find.text('기사 보고 남기는 일지'), findsOneWidget);
  });
}
