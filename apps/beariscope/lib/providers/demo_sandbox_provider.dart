import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:services/providers/demo_mode_provider.dart';

const newtonDemoSnapshotAsset = 'assets/demo/newton_grove_snapshot.json.gz';

DemoGroveSnapshot? _cachedSnapshot;

/// Loads and caches the bundled Newton Grove snapshot from app assets.
Future<DemoGroveSnapshot> loadBundledDemoSnapshot() async {
  final existing = _cachedSnapshot;
  if (existing != null) return existing;

  final data = await rootBundle.load(newtonDemoSnapshotAsset);
  final compressed = data.buffer.asUint8List(
    data.offsetInBytes,
    data.lengthInBytes,
  );
  final decompressed = GZipDecoder().decodeBytes(compressed);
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
