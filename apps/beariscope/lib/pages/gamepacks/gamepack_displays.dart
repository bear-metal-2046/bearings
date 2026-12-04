import 'dart:convert';

import 'package:core/core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/widgets/bearings_modal.dart';
import 'package:services/providers/gamepack_analysis_provider.dart';

Future<void> showGamePackEvidence(
  BuildContext context,
  GamePackEventAnalysis analysis,
  GamePackEvidenceRef source,
) {
  final document = analysis.evidenceDocument(source);
  final title = source.type == gamePackReportEntity.type
      ? 'Scouting report'
      : source.type == tbaMatchRevisionEntity.type
      ? 'TBA match revision'
      : 'Source record';
  return BearingsModal.show<void>(
    context,
    builder: (_) => BearingsModal(
      title: title,
      actions: const [],
      size: BearingsModalSize.tall,
      content: SelectableText(
        document == null
            ? 'Source record unavailable.'
            : const JsonEncoder.withIndent('  ').convert(document),
      ),
    ),
  );
}

String formatGamePackValue(GamePackValue value) => switch (value.state) {
  GamePackValueState.missing => 'Missing',
  GamePackValueState.unknown => 'Unknown',
  GamePackValueState.notApplicable => 'Not applicable',
  GamePackValueState.known => switch (value.data) {
    true => 'Yes',
    false => 'No',
    final double number => number.toString().replaceFirst(RegExp(r'\.0$'), ''),
    _ => value.toString(),
  },
};

String formatGamePackMatchKey(String matchKey) {
  final parts = matchKey.split('_');
  final code = parts.length > 1 ? parts.last : matchKey;
  final qual = RegExp(r'^qm(\d+)$').firstMatch(code);
  if (qual != null) return 'Qual ${qual.group(1)}';
  final sf = RegExp(r'^sf(\d+)m(\d+)$').firstMatch(code);
  if (sf != null) return 'SF ${sf.group(1)}-${sf.group(2)}';
  final fin = RegExp(r'^f(\d+)m(\d+)$').firstMatch(code);
  if (fin != null) {
    return fin.group(1) == '1'
        ? 'Final ${fin.group(2)}'
        : 'Final ${fin.group(1)}-${fin.group(2)}';
  }
  return code;
}
