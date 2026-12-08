import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/debug/log.dart';

/// The most automatic hand-off the OS offers: the native share sheet.
///
/// Files are shared as concrete files with a real MIME/extension, so the
/// receiving app (Files, Mail, AirDrop, Drive, a chat app) opens them natively.
/// For the custom `.ruway.json` project we also send a descriptive text so the
/// receiver knows what it is even if they cannot open the extension.
class ShareService {
  const ShareService();

  /// Shares one or more files. [origin] anchors the iPad popover.
  Future<void> shareFiles({
    required List<File> files,
    String? subject,
    String? text,
    Rect? origin,
  }) async {
    final xfiles = <XFile>[
      for (final f in files)
        if (f.existsSync()) XFile(f.path),
    ];
    if (xfiles.isEmpty) return;
    dlog('share', 'sharing ${xfiles.map((f) => f.path).toList()}');
    await SharePlus.instance.share(
      ShareParams(
        files: xfiles,
        subject: subject,
        text: text,
        sharePositionOrigin: origin,
      ),
    );
  }

  Future<void> shareFile(
    File file, {
    String? subject,
    String? text,
    Rect? origin,
  }) => shareFiles(
    files: [file],
    subject: subject,
    text: text,
    origin: origin,
  );
}
