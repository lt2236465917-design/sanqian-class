/// 视觉规范常量：字号、间距、圆角统一从这里取值。
abstract final class DesignTokens {
  // 字号阶梯（6 档；caption 仅用于 7 列网格内部）
  static const double fontDisplay = 28.0;
  static const double fontTitle = 20.0;
  static const double fontHeadline = 17.0;
  static const double fontBody = 15.0;
  static const double fontMeta = 13.0;
  static const double fontCaption = 12.0;

  // 间距（4/8 网格）
  static const double spaceXs = 4.0;
  static const double spaceSm = 8.0;
  static const double spaceMd = 12.0;
  static const double spaceLg = 16.0;
  static const double spaceXl = 24.0;
  static const double spaceXxl = 32.0;
  static const double spaceXxxl = 48.0;
  static const double pageHorizontal = 20.0;

  // 圆角（3 档）
  static const double radiusSmall = 8.0;
  static const double radiusMedium = 16.0;
  static const double radiusLarge = 28.0;
}
