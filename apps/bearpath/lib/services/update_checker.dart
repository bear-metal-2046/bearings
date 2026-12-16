import 'dart:convert';

import 'package:file/file.dart';
import 'package:path/path.dart';
import 'package:bearpath/services/log.dart';
import 'package:version/version.dart';
import 'package:http/http.dart' as http;

class UpdateChecker {
  static const String _jsonURL =
      'https://3015rangerrobotics.github.io/pathplannerlib/PathplannerLib.json';

  Future<bool> isPPLibUpdateAvailable({
    required Directory projectDir,
    required FileSystem fs,
  }) async {
    File vendorDepFile = fs.file(
      join(projectDir.path, 'vendordeps', 'PathplannerLib.json'),
    );

    if (await vendorDepFile.exists()) {
      String fileContent = await vendorDepFile.readAsString();
      Map<String, dynamic> localJson = jsonDecode(fileContent);

      try {
        String remote = await http.read(Uri.parse(_jsonURL));
        Map<String, dynamic> remoteJson = jsonDecode(remote);

        String localVersion = localJson['version'];
        String remoteVersion = remoteJson['version'];

        Log.verbose(
          'Current PPLib Version: $localVersion, Latest Release: $remoteVersion',
        );

        if (Version.parse(remoteVersion) > Version.parse(localVersion)) {
          return true;
        }
      } catch (e) {
        // Can't get file. Probably not connected to internet
      }
    }

    return false;
  }
}
