import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/debug/log.dart';
import '../model_downloader.dart';
import '../model_manifest.dart';

/// The parsed manifest shipped in assets.
final modelManifestProvider = FutureProvider<ModelManifest>((ref) async {
  final t = dtimer('manifest.load');
  final raw = await rootBundle.loadString('assets/models/manifest.json');
  final parsed = ModelManifest.fromJson(
    jsonDecode(raw) as Map<String, Object?>,
  );
  t('manifest parsed (${parsed.packs.length} pack(s))');
  return parsed;
});

final modelPackStoreProvider = Provider<ModelPackStore>(
  (ref) => ModelPackStore(),
);

/// The bundled voice pack's license/attribution text (CC BY 4.0).
final licenseTextProvider = FutureProvider<String>((ref) async {
  return rootBundle.loadString('assets/licenses/pocket-tts-CC-BY-4.0.txt');
});

/// The voice pack, materialized into ApplicationSupport and ready to speak.
///
/// The pack ships bundled, so "installed" means its files are on disk. The
/// provider copies the assets once (idempotent) and returns the pack.
final ttsPackProvider = FutureProvider<ModelPack?>((ref) async {
  final manifest = await ref.watch(modelManifestProvider.future);
  final pack = manifest.byKind(ModelKind.tts);
  if (pack == null) return null;
  await ref.watch(modelPackStoreProvider).materialize(pack);
  return pack;
});
