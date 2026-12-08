import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

import '../../core/debug/log.dart';
import 'model_manifest.dart';

/// Where a model pack lives, and how its bundled assets get there.
///
/// The voice pack ships **bundled** in the app, but sherpa-onnx opens real
/// filesystem paths (Flutter assets are not files on iOS/Android), so the
/// assets are copied once into ApplicationSupport. There is no network path:
/// nothing here downloads.
class ModelPackStore {
  ModelPackStore();

  Future<Directory> packDirectory(String packId) async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}/models/$packId');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Copies a bundled pack's asset files into its pack directory, once.
  ///
  /// Idempotent: a file already present at the manifest's byte size is skipped.
  /// No-op for a pack that is not bundled.
  Future<void> materialize(ModelPack pack) async {
    final assetDir = pack.assetDir;
    if (!pack.bundled || assetDir == null) return;
    final dir = await packDirectory(pack.id);
    final timer = dtimer('materialize.${pack.id}');
    var copied = 0;
    for (final file in pack.files) {
      final target = File('${dir.path}/${file.name}');
      if (await target.exists() && await target.length() == file.bytes) {
        continue;
      }
      final data = await rootBundle.load('$assetDir/${file.name}');
      await target.parent.create(recursive: true);
      await target.writeAsBytes(data.buffer.asUint8List(), flush: true);
      copied++;
    }
    if (copied > 0) {
      dlog('materialize', '${pack.id}: copied $copied file(s) → ${dir.path}');
    }
    timer('${pack.id} materialized (copied=$copied)');
  }
}

/// True on platforms where the speech engines are available today.
bool get speechPlatformSupported =>
    !kIsWeb && (Platform.isIOS || Platform.isAndroid);
