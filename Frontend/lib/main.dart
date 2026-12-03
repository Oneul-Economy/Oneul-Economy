import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'auth/auth.dart';
import 'firebase_options.dart';
import 'screens/main_shell.dart';
import 'stores/portfolio_store.dart';
import 'theme/app_colors.dart';
import 'theme/app_fonts.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    startAuth();
    // 로그인하면 보유 종목 현재가를 받아 옴 (#63)
    loggedIn.addListener(() {
      if (loggedIn.value) portfolioStore.refreshPrices();
    });
  } catch (e) {
    // 설정 전이어도 기사·퀴즈는 볼 수 있게 앱은 켠다 (로그인만 안 됨)
    debugPrint('Firebase 연결 안 됨: $e');
  }
  runApp(const OneulEconomyApp());
}

class OneulEconomyApp extends StatelessWidget {
  const OneulEconomyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '오늘의 경제',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.ink,
          surface: AppColors.paper,
        ),
        scaffoldBackgroundColor: AppColors.paper,
        fontFamily: AppFonts.sans,
        useMaterial3: true,
      ),
      home: const MainShell(),
    );
  }
}
