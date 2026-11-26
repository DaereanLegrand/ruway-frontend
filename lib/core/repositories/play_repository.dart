import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../features/script/domain/script_model.dart';

/// Plays as JSON files under Documents/plays.
///
/// There is no database and no server: one play is one file, written
/// atomically so an interrupted save cannot corrupt the library.
class PlayRepository {
  PlayRepository({Future<Directory> Function()? root}) : _rootOverride = root;

  final Future<Directory> Function()? _rootOverride;

  Future<Directory> _playsDir() async {
    final root = _rootOverride != null
        ? await _rootOverride()
        : await getApplicationDocumentsDirectory();
    final dir = Directory('${root.path}/plays');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<List<Play>> loadAll() async {
    final dir = await _playsDir();
    final entries = await dir
        .list()
        .where((e) => e is File && e.path.endsWith('.json'))
        .toList();
    final plays = <Play>[];
    for (final entry in entries) {
      try {
        final raw = await File(entry.path).readAsString();
        plays.add(Play.fromJson(jsonDecode(raw) as Map<String, Object?>));
      } on Object {
        // A single bad file must not take the library down; it is skipped and
        // the next save of that play rewrites it.
      }
    }
    plays.sort((a, b) {
      final left = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final right = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return right.compareTo(left);
    });
    return plays;
  }

  Future<File> save(Play play) async {
    final dir = await _playsDir();
    final target = File('${dir.path}/${play.id}.json');
    final temp = File('${target.path}.tmp');
    await temp.writeAsString(jsonEncode(play.toJson()), flush: true);
    return temp.rename(target.path);
  }

  Future<void> delete(String playId) async {
    final dir = await _playsDir();
    final target = File('${dir.path}/$playId.json');
    if (await target.exists()) await target.delete();
  }

  Future<bool> exists(String playId) async {
    final dir = await _playsDir();
    return File('${dir.path}/$playId.json').exists();
  }
}
