import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:oneul_economy/api/portfolio_api.dart';
import 'package:oneul_economy/api/prices_api.dart';
import 'package:oneul_economy/auth/auth.dart';
import 'package:oneul_economy/models/holding.dart';
import 'package:oneul_economy/stores/portfolio_store.dart';
import 'package:oneul_economy/utils/number_format.dart';

void main() {
  test('숫자 표시와 입력 해석', () {
    expect(formatNumber(1234567), '1,234,567');
    expect(formatNumber(0.5), '0.5');
    expect(formatNumber(1200.0), '1,200');
    expect(formatMoney(71000, 'KRW'), '71,000원');
    expect(formatMoney(12.5, 'USD'), '\$12.5');
    expect(parseNumber('1,234원'), 1234);
    expect(parseNumber(''), isNull);
  });

  test('서버 응답을 Holding으로 읽고, null은 그대로 둔다', () {
    final h = Holding.fromJson({
      'stock_name': '삼성전자',
      'stock_code': null,
      'quantity': 3,
      'avg_price': 71000,
      'market_value': null,
      'currency': 'KRW',
    });
    expect(h.quantity, 3.0);
    expect(h.marketValue, isNull);
    expect(h.value, 213000); // 평가금액이 없으면 수량 × 단가
  });

  test('수량을 고치면 캡처의 평가금액은 버린다', () {
    const base = Holding(
      stockName: '카카오',
      quantity: 10,
      avgPrice: 52300,
      marketValue: 398000,
    );
    final same = Holding.edited(
      base,
      stockName: '카카오',
      quantity: 10,
      avgPrice: 52300,
    );
    expect(same.marketValue, 398000);
    final changed = Holding.edited(
      base,
      stockName: '카카오',
      quantity: 11,
      avgPrice: 52300,
    );
    expect(changed.marketValue, isNull);
  });

  test('포트폴리오 저장소: 종목 이름과 원화 합계', () {
    final store = PortfolioStore()
      ..setHoldings(const [
        Holding(stockName: 'A', marketValue: 100),
        Holding(stockName: 'B', marketValue: 50),
        Holding(stockName: 'AAPL', marketValue: 10, currency: 'USD'),
      ]);
    expect(store.stockNames, ['A', 'B', 'AAPL']);
    expect(store.totalKrw, 150);
  });

  test('확장자로 이미지 형식 판단', () {
    expect(imageMediaType('a.JPG'), 'image/jpeg');
    expect(imageMediaType('a.png'), 'image/png');
    expect(imageMediaType('a.heic'), isNull);
  });

  test('GET /prices 응답을 시세 목록으로 읽는다', () async {
    late Uri called;
    final client = MockClient((req) async {
      called = req.url;
      return http.Response(
        jsonEncode({
          'prices': [
            {
              'code': '005930',
              'name': 'x',
              'price': 200000,
              'change_rate': -1.5,
              'currency': 'KRW',
              'as_of': '2026-12-03T15:30:00+09:00',
              'source': 'naver',
            },
          ],
          'missing': ['000660'],
        }),
        200,
      );
    });
    final quotes = await fetchPrices(['005930', '000660'], client: client);
    expect(called.path, '/prices');
    expect(called.queryParameters['codes'], '005930,000660');
    expect(quotes.single.price, 200000);
    expect(quotes.single.changeRate, -1.5);
    expect(quotes.single.asOf, DateTime.utc(2026, 12, 3, 6, 30));
  });

  group('현재가 갱신', () {
    tearDown(() => loggedIn.value = false);

    test('국내 코드만 요청하고, 받은 종목만 수량 × 현재가로 바꾼다', () async {
      final store = PortfolioStore()
        ..setHoldings(const [
          Holding(
            stockName: '삼성전자',
            stockCode: '005930',
            quantity: 2,
            marketValue: 100,
          ),
          Holding(
            stockName: 'SK하이닉스',
            stockCode: '000660',
            quantity: 1,
            marketValue: 50,
          ),
          Holding(
            stockName: 'AAPL',
            stockCode: 'AAPL',
            quantity: 1,
            marketValue: 10,
            currency: 'USD',
          ),
          Holding(stockName: '코드 없음', marketValue: 7),
        ]);
      loggedIn.value = true;
      List<String>? asked;
      final asOf = DateTime.utc(2026, 12, 3, 6, 30);
      await store.refreshPrices(
        fetch: (codes) async {
          asked = codes;
          return [(code: '005930', price: 1000.0, changeRate: 2.0, asOf: asOf)];
        },
      );

      expect(asked, ['005930', '000660']);
      expect(store.holdings[0].value, 2000); // 2주 × 1,000원
      expect(store.holdings[0].changeRate, 2.0);
      expect(store.holdings[1].value, 50); // 못 받은 종목은 캡처 값
      expect(store.totalKrw, 2000 + 50 + 7);
      expect(store.pricesAsOf, asOf);
      expect(store.hasStalePrices, isTrue);
    });

    test('로그인 전이거나 실패하면 그대로 둔다', () async {
      final store = PortfolioStore()
        ..setHoldings(const [
          Holding(
            stockName: '삼성전자',
            stockCode: '005930',
            quantity: 2,
            marketValue: 100,
          ),
        ]);
      var calls = 0;
      await store.refreshPrices(
        fetch: (_) async {
          calls++;
          return [];
        },
      );
      expect(calls, 0);

      loggedIn.value = true;
      await store.refreshPrices(fetch: (_) async => throw Exception('401'));
      expect(store.holdings.single.value, 100);
      expect(store.pricesAsOf, isNull);
    });
  });

  test('현재가가 있어도 수량을 고치면 새 수량 × 현재가', () {
    final base = const Holding(
      stockName: '삼성전자',
      stockCode: '005930',
      quantity: 2,
      marketValue: 100,
    ).withPrice(1000, 1.0);
    final edited = Holding.edited(
      base,
      stockName: '삼성전자',
      quantity: 3,
      avgPrice: null,
    );
    expect(edited.value, 3000);
  });
}
