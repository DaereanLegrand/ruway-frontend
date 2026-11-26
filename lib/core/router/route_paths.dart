abstract final class RoutePaths {
  static const library = '/';
  static const settings = '/settings';
  static const diagnostics = '/settings/diagnostics';
  static String play(String id) => '/play/$id';

  /// The single reading / rehearsal screen. One screen, many modes.
  static String script(String id) => '/play/$id/script';
}
