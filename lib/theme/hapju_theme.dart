import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Hapju 색 토큰. 디자인 캔버스 C안(박자가 화면 전체)과 같은 값.
class HapjuColors {
  HapjuColors._();

  static const bg = Color(0xFF050505);
  static const surface = Color(0xFF121212);
  static const surface2 = Color(0xFF1C1C1C);
  static const surface3 = Color(0xFF2A2A2A);
  static const line = Color(0xFF1F1F1F);
  static const lineStrong = Color(0xFF3A3A3A);
  static const text = Color(0xFFFFFFFF);
  static const textSub = Color(0xFFB5B5B5);
  static const textMuted = Color(0xFF8C8C8C);

  static const beatOn = Color(0xFFEDEDED);
  static const beatOff = Color(0xFF121212);

  /// 합주 = 블루
  static const ensemble = Color(0xFF3D7CFF);

  /// 개인 연습 초급(연속 0~2일) = 밝은 회색
  static const soloBeginner = Color(0xFFD9D9D9);

  /// 개인 연습 3일 연속 = 라임
  static const soloStreak = Color(0xFFC6F432);

  static const ok = Color(0xFF3DDC84);
  static const waiting = Color(0xFFFFC24B);

  /// 지우기처럼 되돌릴 수 없는 동작
  static const danger = Color(0xFFFF5A5F);

  /// 포인트 색 위에 올리는 글자색
  static const onAccent = Color(0xFF050505);

  /// 연속 연습 일수에 따른 개인 연습 포인트 색
  static Color soloAccent(int streakDays) =>
      streakDays >= 3 ? soloStreak : soloBeginner;
}

/// 숫자·영문용 서체 (Inter Tight)
TextStyle numStyle(
  double size, {
  FontWeight weight = FontWeight.w800,
  Color color = HapjuColors.text,
  double letterSpacing = -0.04,
  double? height,
}) {
  return GoogleFonts.interTight(
    fontSize: size,
    fontWeight: weight,
    color: color,
    letterSpacing: size * letterSpacing,
    height: height,
  );
}

/// 한글 본문 서체 (Noto Sans KR)
TextStyle krStyle(
  double size, {
  FontWeight weight = FontWeight.w400,
  Color color = HapjuColors.text,
  double? height,
  double letterSpacing = 0,
}) {
  return GoogleFonts.notoSansKr(
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: height,
    letterSpacing: size * letterSpacing,
  );
}

ThemeData buildHapjuTheme() {
  final base = ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    scaffoldBackgroundColor: HapjuColors.bg,
    colorScheme: const ColorScheme.dark(
      primary: HapjuColors.ensemble,
      surface: HapjuColors.bg,
      onPrimary: HapjuColors.onAccent,
    ),
    splashFactory: InkSparkle.splashFactory,
  );
  return base.copyWith(
    textTheme: GoogleFonts.notoSansKrTextTheme(base.textTheme).apply(
      bodyColor: HapjuColors.text,
      displayColor: HapjuColors.text,
    ),
    dividerTheme: const DividerThemeData(
      color: HapjuColors.line,
      thickness: 1,
      space: 1,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: HapjuColors.surface2,
      contentTextStyle: krStyle(14),
      behavior: SnackBarBehavior.floating,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: HapjuColors.surface,
      showDragHandle: true,
    ),
  );
}
