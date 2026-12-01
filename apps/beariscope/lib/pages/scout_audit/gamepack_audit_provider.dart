import 'package:beariscope/pages/scout_audit/gamepack_audit_logic.dart';
import 'package:beariscope/pages/scout_audit/scout_audit_preferences_provider.dart';
import 'package:core/core.dart' show Scout;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:services/providers/gamepack_analysis_provider.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:services/providers/permissions_provider.dart';

final gamePackAuditSnapshotProvider = Provider.autoDispose
    .family<AsyncValue<GamePackAuditSnapshot?>, String>((ref, event) {
      final canRead =
          ref.watch(permissionCheckerProvider)?.canReadGamePackAnalysis == true;
      if (!canRead) return const AsyncData(null);
      final threshold = ref.watch(scoutAuditIncorrectThresholdProvider);
      final scouts = ref.watch(scoutRosterProvider).value ?? const <Scout>[];
      final scoutNames = {for (final s in scouts) s.uuid: s.name};
      final analysisAsync = ref.watch(gamePackEventAnalysisProvider(event));
      return analysisAsync.whenData(
        (analysis) => analysis == null
            ? null
            : buildGamePackAuditSnapshot(
                analysis,
                threshold: threshold,
                scoutNames: scoutNames,
              ),
      );
    });

final gamePackAuditIssueCountProvider = Provider.autoDispose
    .family<int, String>(
      (ref, event) =>
          ref.watch(gamePackAuditSnapshotProvider(event)).value?.totalCount ??
          0,
    );
