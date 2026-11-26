abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;

  static const double screenHorizontal = lg;
  static const double cardPadding = md;
  static const double sectionGap = lg;
  static const double listGap = sm;
}

abstract final class AppRadius {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 18;
  static const double pill = 999;

  /// Cards are slightly rounded; the ticket stub uses [lg].
  static const double card = md;
}

abstract final class AppDurations {
  static const Duration instant = Duration(milliseconds: 50);
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration normal = Duration(milliseconds: 280);
  static const Duration slow = Duration(milliseconds: 480);

  /// Curtain wipe on act changes.
  static const Duration curtain = Duration(milliseconds: 620);
}
