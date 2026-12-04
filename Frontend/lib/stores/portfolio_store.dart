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
  bool _pricesLoading = false;
  String? _pricesMessage;
  int _priceRequest = 0;

  List<Holding> get holdings => List.unmodifiable(_holdings);
  DateTime? get updatedAt => _updatedAt;
  bool get isEmpty => _holdings.isEmpty;
  bool get pricesLoading => _pricesLoading;
  String? get pricesMessage => _pricesMessage;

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
    _pricesMessage = null;
    notifyListeners();
    refreshPrices();
  }

  /// 국내 종목의 현재가를 서버(`GET /prices`)에서 받아 평가금액을 다시 계산한다 (#63).
  /// 로그인 전이거나 실패하면 그대로 둔다 (캡처 값 유지).
  Future<void> refreshPrices({
    Future<List<Quote>> Function(List<String> codes) fetch = fetchPrices,
    Future<Map<String, String>> Function(List<String> names) resolve = resolveStockCodes,
  }) async {
    final request = ++_priceRequest;
    _pricesMessage = null;
    if (!loggedIn.value || _holdings.isEmpty) {
      _pricesLoading = false;
      if (_holdings.isNotEmpty) _pricesMessage = '로그인하면 국내 종목 시세를 조회할 수 있어요.';
      notifyListeners();
      return;
    }
    _pricesLoading = true;
    notifyListeners();
    try {
      final names = {
        for (final h in _holdings)
          if (h.currency == 'KRW' && (h.stockCode?.trim().isEmpty ?? true)) h.stockName,
      }.toList();
      if (names.isNotEmpty) {
        try {
          final resolved = await resolve(names);
          if (request != _priceRequest || !loggedIn.value) return;
          _holdings = [
            for (final h in _holdings)
              if (h.currency == 'KRW' &&
                  (h.stockCode?.trim().isEmpty ?? true) &&
                  resolved[h.stockName] != null)
                h.withStockCode(resolved[h.stockName]!)
              else
                h,
          ];
        } catch (e) {
          if (request != _priceRequest) return;
          debugPrint('종목명 조회 실패: $e');
          _pricesMessage = '종목명 조회에 실패했어요. 서버 연결을 확인하고 다시 시도해 주세요.';
        }
      }
      if (request != _priceRequest || !loggedIn.value) return;
      final codes = {
        for (final h in _holdings)
          if (h.currency == 'KRW' && (h.stockCode?.isNotEmpty ?? false)) h.stockCode!,
      }.toList();
      final quotes = <Quote>[];
      for (var start = 0; start < codes.length; start += 50) {
        final end = start + 50 < codes.length ? start + 50 : codes.length;
        quotes.addAll(await fetch(codes.sublist(start, end)));
        if (request != _priceRequest || !loggedIn.value) return;
      }
      final byCode = {for (final q in quotes) q.code: q};
      _holdings = [
        for (final h in _holdings)
          if (h.currency == 'KRW' && byCode[h.stockCode] != null)
            h.withPrice(byCode[h.stockCode]!.price, byCode[h.stockCode]!.changeRate)
          else
            h,
      ];
      if (quotes.isNotEmpty) {
        _pricesAsOf = quotes.map((q) => q.asOf).reduce((a, b) => a.isBefore(b) ? a : b);
      }
      final unresolved = _holdings.where((h) => h.currency == 'KRW' &&
          (h.stockCode?.trim().isEmpty ?? true)).length;
      if (_pricesMessage == null) {
        if (unresolved > 0) {
          _pricesMessage = '$unresolved개 종목의 코드를 찾지 못했어요. 종목명을 확인해 주세요.';
        } else if (codes.any((code) => !byCode.containsKey(code))) {
          _pricesMessage = '일부 종목의 시세를 받지 못했어요. 이전 금액을 유지합니다.';
        } else if (codes.isEmpty) {
          _pricesMessage = '현재 시세 조회는 국내 종목만 지원해요.';
        }
      }
    } catch (e) {
      if (request != _priceRequest) return;
      debugPrint('시세 갱신 실패: $e');
      _pricesMessage = '시세 조회에 실패했어요. 이전 금액을 유지합니다. 다시 시도해 주세요.';
    } finally {
      if (request == _priceRequest) {
        _pricesLoading = false;
        notifyListeners();
      }
    }
  }

  /// 예시 포트폴리오로 채운다 ('mock 데이터로 계속하기').
  void useSample() {
    setHoldings(samplePortfolio);
    _isSample = true;
    notifyListeners();
  }

  @visibleForTesting
  void clear() {
    _priceRequest++;
    _pricesLoading = false;
    _pricesMessage = null;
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
