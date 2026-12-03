import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/auth.dart';
import 'api_config.dart';

/// 종목 시세 하나. 서버 `GET /prices` 응답의 prices 항목.
typedef Quote = ({String code, double price, double changeRate, DateTime asOf});

/// 국내 종목 코드들의 시세 (`GET /prices`, 로그인 필요, #63).
/// 서버가 못 가져온 종목은 결과에 없다 (캡처 값을 그대로 쓰면 됨).
Future<List<Quote>> fetchPrices(
  List<String> codes, {
  http.Client? client,
}) async {
  final c = client ?? http.Client();
  try {
    final res = await c
        .get(
          Uri.parse('$apiBaseUrl/prices')
              .replace(queryParameters: {'codes': codes.join(',')}),
          headers: await authHeaders(),
        )
        .timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) {
      throw Exception('시세 응답 ${res.statusCode}');
    }
    final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    return [
      for (final p in json['prices'] as List)
        (
          code: p['code'] as String,
          price: (p['price'] as num).toDouble(),
          changeRate: (p['change_rate'] as num).toDouble(),
          asOf: DateTime.parse(p['as_of'] as String),
        ),
    ];
  } finally {
    if (client == null) c.close();
  }
}
