abstract final class RoutePaths {
  static const library = '/';
  static const settings = '/settings';
  static const diagnostics = '/settings/diagnostics';
  static String play(String id) => '/play/$id';

  /// The single reading / rehearsal screen. One screen, many modes.
  /// [cue] optionally opens it parked on that act/scene header.
  static String script(String id, {String? cue}) =>
      cue == null ? '/play/$id/script' : '/play/$id/script?cue=$cue';
}
