import 'package:flutter/foundation.dart';

import '../api/prices_api.dart';
import '../auth/auth.dart';
import '../models/holding.dart';

/// 내 보유 종목 (포트폴리오 탭, 일지 쓰기의 연결 종목에서 함께 씀).
///
/// saved_store.dart처럼 지금은 앱이 켜져 있는 동안만 메모리에 들고 있다.
/// 서버 저장(PUT /users/{id}/holdings)이 생기면 이 클래스 안쪽만 바꾼다.
class PortfolioStore extends ChangeNotifier {
  List<Holding> _holdings = const [];
  DateTime? _updatedAt;
  bool _isSample = false;
  DateTime? _pricesAsOf;

  List<Holding> get holdings => List.unmodifiable(_holdings);
  DateTime? get updatedAt => _updatedAt;
  bool get isEmpty => _holdings.isEmpty;

  /// 서버 없이 화면을 둘러보려고 예시 포트폴리오를 넣은 상태인지.
  bool get isSample => _isSample;

  /// 현재가 기준 시각. 시세를 하나도 못 받았으면 null (평가금액은 캡처 기준).
  DateTime? get pricesAsOf => _pricesAsOf;

  /// 현재가를 못 받은 종목이 있는지 (그 종목은 캡처 기준).
  bool get hasStalePrices => _holdings.any((h) => h.price == null);

  /// 종목 이름 목록 (중복 제거, 등록 순서 유지).
  List<String> get stockNames =>
      _holdings.map((h) => h.stockName).toSet().toList();

  /// 원화 종목 평가금액 합계. 값이 하나도 없으면 null.
  double? get totalKrw {
    final values = _holdings
        .where((h) => h.currency == 'KRW')
        .map((h) => h.value)
        .whereType<double>();
    if (values.isEmpty) return null;
    return values.fold<double>(0, (a, b) => a + b);
  }

  void setHoldings(List<Holding> holdings) {
    _holdings = List.of(holdings);
    _updatedAt = DateTime.now();
    _isSample = false;
    _pricesAsOf = null;
    notifyListeners();
    refreshPrices();
  }

  /// 국내 종목의 현재가를 서버(`GET /prices`)에서 받아 평가금액을 다시 계산한다 (#63).
  /// 로그인 전이거나 실패하면 그대로 둔다 (캡처 값 유지).
  Future<void> refreshPrices({
    Future<List<Quote>> Function(List<String> codes) fetch = fetchPrices,
  }) async {
    final codes = {
      for (final h in _holdings)
        if (h.currency == 'KRW' && h.stockCode != null) h.stockCode!,
    }.toList();
    if (!loggedIn.value || codes.isEmpty) return;

    final List<Quote> quotes;
    try {
      quotes = await fetch(codes);
    } catch (e) {
      debugPrint('시세 갱신 실패: $e');
      return;
    }
    if (quotes.isEmpty) return;
    final byCode = {for (final q in quotes) q.code: q};
    // 기다리는 동안 종목이 바뀌었을 수 있어 지금 목록에 코드로 맞춰 넣는다
    _holdings = [
      for (final h in _holdings)
        if (byCode[h.stockCode] case final q?)
          h.withPrice(q.price, q.changeRate)
        else
          h,
    ];
    _pricesAsOf = quotes
        .map((q) => q.asOf)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    notifyListeners();
  }

  /// 예시 포트폴리오로 채운다 ('mock 데이터로 계속하기').
  void useSample() {
    setHoldings(samplePortfolio);
    _isSample = true;
    notifyListeners();
  }

  @visibleForTesting
  void clear() {
    _holdings = const [];
    _updatedAt = null;
    _isSample = false;
    _pricesAsOf = null;
    notifyListeners();
  }
}

/// 서버·캡처 없이 화면을 볼 때 쓰는 예시 포트폴리오 (목업은 이것 하나만 둔다).
const samplePortfolio = [
  Holding(
    stockName: '삼성전자',
    stockCode: '005930',
    quantity: 30,
    avgPrice: 152000,
    marketValue: 5190000,
  ),
  Holding(
    stockName: 'SK하이닉스',
    stockCode: '000660',
    quantity: 12,
    avgPrice: 231000,
    marketValue: 3204000,
  ),
  Holding(
    stockName: '현대차',
    stockCode: '005380',
    quantity: 10,
    avgPrice: 251000,
    marketValue: 2468000,
  ),
  Holding(
    stockName: 'NAVER',
    stockCode: '035420',
    quantity: 7,
    avgPrice: 198000,
    marketValue: 1480500,
  ),
];

/// 앱 전체에서 함께 쓰는 포트폴리오 하나.
final portfolioStore = PortfolioStore();
