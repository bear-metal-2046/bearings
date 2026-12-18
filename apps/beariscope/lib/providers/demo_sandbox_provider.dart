import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:services/providers/demo_mode_provider.dart';

const newtonDemoSnapshotAsset = 'assets/demo/newton_grove_snapshot.json.gz';

DemoGroveSnapshot? _cachedSnapshot;

/// Returns the JSON bytes, unzipping only if the asset is still compressed.
///
/// Web hosts may serve the .gz file with Content-Encoding: gzip, which makes
/// the browser hand us the decompressed JSON instead of gzip bytes.
List<int> decodeDemoSnapshotBytes(List<int> bytes) {
  final isGzip = bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b;
  return isGzip ? GZipDecoder().decodeBytes(bytes) : bytes;
}

/// Loads and caches the bundled Newton Grove snapshot from app assets.
Future<DemoGroveSnapshot> loadBundledDemoSnapshot() async {
  final existing = _cachedSnapshot;
  if (existing != null) return existing;

  final data = await rootBundle.load(newtonDemoSnapshotAsset);
  final raw = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  final decompressed = decodeDemoSnapshotBytes(raw);
  final decoded = jsonDecode(utf8.decode(decompressed)) as Map<String, dynamic>;
  final snapshot = DemoGroveSnapshot.fromJson(decoded);
  _cachedSnapshot = snapshot;
  return snapshot;
}

/// Enters Beariscope's local interactive demo sandbox backed by the bundled
/// 2026 Newton Division Grove snapshot.
Future<void> enterDemoSandbox(WidgetRef ref) async {
  final snapshot = await loadBundledDemoSnapshot();
  ref.read(demoModeProvider.notifier).enter(snapshot);
}
