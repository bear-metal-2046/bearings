import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

Future<void> saveOrShareExcel(
  BuildContext context,
  List<int> bytes,
  String filename,
) => _saveOrShareFile(
  context,
  bytes,
  filename,
  mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  dialogTitle: 'Save Excel file',
  extension: 'xlsx',
);

Future<void> saveOrShareJson(
  BuildContext context,
  List<int> bytes,
  String filename,
) => _saveOrShareFile(
  context,
  bytes,
  filename,
  mimeType: 'application/json',
  dialogTitle: 'Export GamePack',
  extension: 'json',
);

Future<void> _saveOrShareFile(
  BuildContext context,
  List<int> bytes,
  String filename, {
  required String mimeType,
  required String dialogTitle,
  required String extension,
}) async {
  if (Platform.isIOS || Platform.isAndroid) {
    final shareOrigin = _getShareOrigin(context);
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$filename');
    await file.writeAsBytes(bytes, flush: true);

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: mimeType, name: filename)],
        subject: filename,
        sharePositionOrigin: shareOrigin,
      ),
    );
    return;
  }

  final uri = await FilePicker.saveFile(
    dialogTitle: dialogTitle,
    fileName: filename,
    type: FileType.custom,
    allowedExtensions: [extension],
    bytes: Uint8List.fromList(bytes),
  );
  if (uri == null || uri.scheme != 'file') return;

  final path = uri.toFilePath();
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Saved $filename'),
        action: SnackBarAction(
          label: 'Show in Folder',
          onPressed: () async {
            final file = File(path);

            if (Platform.isWindows) {
              await Process.run('explorer', ['/select,', file.path]);
            } else if (Platform.isMacOS) {
              await Process.run('open', ['-R', file.path]);
            } else if (Platform.isLinux) {
              await Process.run('xdg-open', [file.parent.path]);
            }
          },
        ),
      ),
    );
  }
}

Rect _getShareOrigin(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  if (box == null) return Rect.zero;
  return box.localToGlobal(Offset.zero) & box.size;
}
