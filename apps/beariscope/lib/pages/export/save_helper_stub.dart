import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

Future<void> saveOrShareExcel(_, List<int> bytes, String filename) =>
    _shareFile(
      bytes,
      filename,
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );

Future<void> saveOrShareJson(_, List<int> bytes, String filename) =>
    _shareFile(bytes, filename, 'application/json');

Future<void> _shareFile(
  List<int> bytes,
  String filename,
  String mimeType,
) async {
  await SharePlus.instance.share(
    ShareParams(
      files: [
        XFile.fromData(
          Uint8List.fromList(bytes),
          name: filename,
          mimeType: mimeType,
        ),
      ],
    ),
  );
}
