import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../core/debug/log.dart';
import 'model_manifest.dart';

/// Download state of a single file.
class FileProgress {
  const FileProgress({
    required this.name,
    required this.received,
    required this.total,
    this.done = false,
    this.failed,
  });

  final String name;
  final int received;
  final int total;
  final bool done;
  final String? failed;

  double get fraction => total == 0 ? 0 : (received / total).clamp(0.0, 1.0);
}

/// Aggregate download state for one pack.
class PackProgress {
  const PackProgress({
    required this.packId,
    required this.packTitle,
    required this.totalBytes,
    required this.receivedBytes,
    required this.files,
    this.bytesPerSecond = 0,
    this.finished = false,
    this.failed,
  });

  final String packId;
  final String packTitle;
  final int totalBytes;
  final int receivedBytes;
  final List<FileProgress> files;
  final double bytesPerSecond;
  final bool finished;
  final String? failed;

  double get fraction =>
      totalBytes == 0 ? 0 : (receivedBytes / totalBytes).clamp(0.0, 1.0);

  Duration? get eta {
    if (bytesPerSecond <= 0 || totalBytes <= receivedBytes) return null;
    final seconds = (totalBytes - receivedBytes) / bytesPerSecond;
    return Duration(seconds: seconds.round());
  }

  FileProgress? get currentFile {
    for (final file in files) {
      if (!file.done && file.failed == null) return file;
    }
    return null;
  }
}

/// Downloads and verifies model packs into ApplicationSupport.
///
/// One file at a time, each piece verified before it counts. Downloads are
/// foreground-only in this milestone: they are cancellable and resumable at
/// file granularity (a verified file is never fetched twice).
class ModelDownloader {
  ModelDownloader({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final _controller = StreamController<PackProgress>.broadcast();
  bool _cancelled = false;

  Stream<PackProgress> get progress => _controller.stream;

  void cancel() {
    _cancelled = true;
  }

  Future<Directory> _modelsRoot() async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}/models');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<Directory> packDirectory(String packId) async {
    final root = await _modelsRoot();
    return Directory('${root.path}/$packId');
  }

  /// True when every file of [pack] exists with the manifest's byte size.
  Future<bool> isInstalled(ModelPack pack) async {
    final dir = await packDirectory(pack.id);
    if (!await dir.exists()) return false;
    for (final file in pack.files) {
      final target = File('${dir.path}/${file.name}');
      if (!await target.exists()) return false;
      if (await target.length() != file.bytes) return false;
    }
    return true;
  }

  /// Downloads and verifies every file of [pack].
  ///
  /// Files that already exist at the right size are skipped. Each new file is
  /// streamed to `<name>.part`, hashed, and only then renamed into place, so a
  /// crash never leaves a half model that looks complete.
  Future<bool> download(ModelPack pack) async {
    final packTimer = dtimer('download.${pack.id}');
    _cancelled = false;
    final dir = await packDirectory(pack.id);
    dlog('download', 'pack ${pack.id} → ${dir.path} (cancelled=$_cancelled)');
    if (!await dir.exists()) await dir.create(recursive: true);

    final fileStates = <String, FileProgress>{
      for (final file in pack.files)
        file.name: FileProgress(
          name: file.name,
          received: 0,
          total: file.bytes,
        ),
    };
    var receivedTotal = 0;

    void emit({bool finished = false, String? failed}) {
      _controller.add(
        PackProgress(
          packId: pack.id,
          packTitle: pack.title,
          totalBytes: pack.bytes,
          receivedBytes: receivedTotal,
          files: fileStates.values.toList(growable: false),
          finished: finished,
          failed: failed,
        ),
      );
    }

    emit();

    for (final file in pack.files) {
      if (_cancelled) return false;
      final target = File('${dir.path}/${file.name}');
      if (await target.exists() && await target.length() == file.bytes) {
        dlog('download', 'skip ${file.name} (already ${file.bytes} bytes)');
        receivedTotal += file.bytes;
        fileStates[file.name] = FileProgress(
          name: file.name,
          received: file.bytes,
          total: file.bytes,
          done: true,
        );
        emit();
        continue;
      }
      final partial = File('${dir.path}/${file.name}.part');
      if (await partial.exists()) await partial.delete();

      dlog('download', 'GET ${file.name} (${file.bytes} bytes) ${file.url}');
      final request = http.Request('GET', Uri.parse(file.url));
      final response = await _client.send(request);
      dlog('download', '${file.name} HTTP ${response.statusCode}');
      if (response.statusCode != 200) {
        fileStates[file.name] = FileProgress(
          name: file.name,
          received: 0,
          total: file.bytes,
          failed: 'HTTP ${response.statusCode}',
        );
        emit(failed: 'HTTP ${response.statusCode}');
        return false;
      }

      final sink = partial.openWrite();
      final digestSink = _DigestSink();
      final hasher = sha256.startChunkedConversion(digestSink);
      var received = 0;
      final stopwatch = Stopwatch()..start();
      var lastEmit = Duration.zero;

      await for (final chunk in response.stream) {
        if (_cancelled) {
          await sink.close();
          if (await partial.exists()) await partial.delete();
          return false;
        }
        hasher.add(chunk);
        sink.add(chunk);
        received += chunk.length;
        receivedTotal += chunk.length;
        fileStates[file.name] = FileProgress(
          name: file.name,
          received: received,
          total: file.bytes,
        );
        if (stopwatch.elapsed - lastEmit > const Duration(milliseconds: 120)) {
          lastEmit = stopwatch.elapsed;
          final bps = received / (stopwatch.elapsedMilliseconds / 1000);
          _controller.add(
            PackProgress(
              packId: pack.id,
              packTitle: pack.title,
              totalBytes: pack.bytes,
              receivedBytes: receivedTotal,
              files: fileStates.values.toList(growable: false),
              bytesPerSecond: bps,
            ),
          );
        }
      }
      await sink.close();
      hasher.close();
      dlog('download', '${file.name} received $received bytes');

      final actual = digestSink.value.toString();
      if (actual != file.sha256) {
        await partial.delete();
        fileStates[file.name] = FileProgress(
          name: file.name,
          received: 0,
          total: file.bytes,
          failed: 'sha256',
        );
        emit(failed: 'sha256: ${file.name}');
        return false;
      }

      await partial.rename(target.path);
      dlog('download', '${file.name} verified + renamed');
      fileStates[file.name] = FileProgress(
        name: file.name,
        received: file.bytes,
        total: file.bytes,
        done: true,
      );
      emit();
    }

    emit(finished: true);
    packTimer('pack ${pack.id} complete (cancelled=$_cancelled)');
    return true;
  }

  void dispose() {
    _controller.close();
    _client.close();
  }
}

/// Collects the bytes fed to `sha256.startChunkedConversion`.
class _DigestSink implements Sink<Digest> {
  Digest? _digest;

  Digest get value => _digest!;

  @override
  void add(Digest data) {
    _digest = data;
  }

  @override
  void close() {}
}

/// Convenience for the debug screen: where the models live.
Future<String> modelsRootPath() async {
  final support = await getApplicationSupportDirectory();
  final dir = Directory('${support.path}/models');
  if (!await dir.exists()) await dir.create(recursive: true);
  return dir.path;
}

/// Serializes a pack for the diagnostics screen.
String describePack(ModelPack pack) {
  final buffer = StringBuffer()
    ..writeln('${pack.title} (${pack.id})')
    ..writeln('  tipo: ${pack.kind.name} · motor: ${pack.engine}')
    ..writeln('  parámetros: ${pack.params}')
    ..writeln('  idiomas: ${pack.languages.join(', ')}')
    ..writeln('  licencia: ${pack.license}')
    ..writeln(
      '  descarga: ${formatBytes(pack.bytes)} en ${pack.files.length} archivo(s)',
    )
    ..writeln(
      '  sample rate: ${pack.sampleRate} Hz · hilos: ${pack.numThreads}',
    );
  if (pack.voices.isNotEmpty) {
    buffer.writeln('  voces: ${pack.voices.length}');
    for (final voice in pack.voices) {
      buffer.writeln(
        '   sid ${voice.sid.toString().padLeft(2)} · '
        '${voice.label.padRight(6)} · '
        '${voice.gender == 'f' ? 'femenina' : 'masculina'} · ${voice.hint}',
      );
    }
  }
  return buffer.toString();
}

/// True on platforms where the speech engines are available today.
bool get speechPlatformSupported =>
    !kIsWeb && (Platform.isIOS || Platform.isAndroid);
