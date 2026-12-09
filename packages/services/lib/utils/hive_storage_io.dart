import 'dart:io';

import 'package:hive_ce_flutter/adapters.dart';
import 'package:path_provider/path_provider.dart';

/// Initializes Hive in private, app-specific support storage.
///
/// When [migrateLegacyDocuments] is `true`, `.hive` and `.lock` files from the
/// application documents directory are moved once to support storage.
Future<void> initializeHiveStorage({
  bool migrateLegacyDocuments = false,
}) async {
  final support = await getApplicationSupportDirectory();
  await support.create(recursive: true);

  if (migrateLegacyDocuments) {
    // Migration is optional. For example, Linux may not have an XDG documents
    // directory configured at all, and an unreadable legacy file should not
    // prevent the app from opening its new storage location.
    try {
      final documents = await getApplicationDocumentsDirectory();
      if (support.path != documents.path && await documents.exists()) {
        await for (final entity in documents.list()) {
          if (entity is! File ||
              (!entity.path.endsWith('.hive') &&
                  !entity.path.endsWith('.lock'))) {
            continue;
          }

          final name = entity.uri.pathSegments.last;
          final destination = File(
            '${support.path}${Platform.pathSeparator}$name',
          );
          if (!await destination.exists()) {
            await entity.copy(destination.path);
            await entity.delete();
          }
        }
      }
    } on FileSystemException catch (error) {
      stderr.writeln('Skipping legacy Hive migration: $error');
    } on MissingPlatformDirectoryException catch (error) {
      stderr.writeln('Skipping legacy Hive migration: $error');
    }
  }

  _initializeHiveAt(support.path);
}

/// Unlike `initFlutter`, this treats [path] as Hive's complete home path rather
/// than appending it to the application documents directory.
void _initializeHiveAt(String path) {
  Hive.init(path);

  final colorAdapter = ColorAdapter();
  if (!Hive.isAdapterRegistered(colorAdapter.typeId)) {
    Hive.registerAdapter(colorAdapter);
  }

  const timeOfDayAdapter = TimeOfDayAdapter();
  if (!Hive.isAdapterRegistered(timeOfDayAdapter.typeId)) {
    Hive.registerAdapter(timeOfDayAdapter);
  }
}
