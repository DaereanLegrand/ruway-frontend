import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/services/share_service.dart';
import '../domain/script_exporter.dart';

final scriptExporterProvider = Provider<ScriptExporter>(
  (ref) => ScriptExporter(),
);

final shareServiceProvider = Provider<ShareService>(
  (ref) => const ShareService(),
);
