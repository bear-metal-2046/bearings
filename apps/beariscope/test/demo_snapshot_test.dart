import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:beariscope/providers/demo_sandbox_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final jsonBytes = utf8.encode('{"eventKey":"2026newton","season":2026}');

  test('keeps already-decompressed snapshot bytes', () {
    final decoded = decodeDemoSnapshotBytes(jsonBytes);

    expect(utf8.decode(decoded), utf8.decode(jsonBytes));
  });

  test('unzips a gzipped snapshot', () {
    final gzipped = GZipEncoder().encode(jsonBytes)!;

    expect(gzipped.sublist(0, 2), [0x1f, 0x8b]);
    expect(
      utf8.decode(decodeDemoSnapshotBytes(gzipped)),
      utf8.decode(jsonBytes),
    );
  });
}
