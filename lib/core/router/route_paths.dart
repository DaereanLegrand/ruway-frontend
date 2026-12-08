abstract final class RoutePaths {
  static const library = '/';
  static const settings = '/settings';
  static const diagnostics = '/settings/diagnostics';
  static const licenses = '/settings/licenses';

  /// Settings, remembering the route to return to when its back arrow is used.
  static String settingsFrom(String from) =>
      from == library ? settings : '$settings?from=${Uri.encodeComponent(from)}';

  static String play(String id) => '/play/$id';

  /// The single reading / rehearsal screen. One screen, many modes.
  /// [cue] optionally opens it parked on that act/scene header.
  static String script(String id, {String? cue}) =>
      cue == null ? '/play/$id/script' : '/play/$id/script?cue=$cue';
}
