import 'dart:async';
import 'dart:convert';

import 'package:core/core.dart';
import 'package:http/http.dart' as http;

/// Fetches and caches FRC team colors from the public FRC Colors API.
class FrcColorsClient {
  /// Creates a client backed by [client] (or a new default [http.Client]).
  FrcColorsClient({
    http.Client? client,
    DateTime Function()? now,
    this.batchSize = 100,
    this.cacheTtl = const Duration(hours: 24),
    this.missTtl = const Duration(hours: 1),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       _now = now ?? DateTime.now;

  final http.Client _client;
  final bool _ownsClient;
  final DateTime Function() _now;
  final int batchSize;
  final Duration cacheTtl;
  final Duration missTtl;
  final _cache = <int, ({DateTime expires, CompetitionTeamColors? colors})>{};
  bool _closed = false;

  /// Closes the underlying HTTP client when owned by this instance.
  void close() {
    _closed = true;
    if (_ownsClient) _client.close();
  }

  /// Best-effort lookup of colors for [teamNumbers].
  ///
  /// Missing teams, network errors, and malformed payloads are omitted rather
  /// than throwing so competition sync never fails because of team colors.
  Future<Map<int, CompetitionTeamColors>> fetchTeams(
    Iterable<int> teamNumbers,
  ) async {
    if (_closed) return const {};
    final now = _now().toUtc();
    final result = <int, CompetitionTeamColors>{};
    final missing = <int>[];
    final seen = <int>{};

    for (final number in teamNumbers) {
      if (number <= 0 || !seen.add(number)) continue;
      final cached = _cache[number];
      if (cached != null && cached.expires.isAfter(now)) {
        if (cached.colors case final colors?) result[number] = colors;
      } else {
        missing.add(number);
      }
    }

    for (
      var start = 0;
      start < missing.length && !_closed;
      start += batchSize
    ) {
      final end = start + batchSize < missing.length
          ? start + batchSize
          : missing.length;
      final batch = missing.sublist(start, end);
      final fetched = await _fetchBatch(batch, now);
      if (fetched == null) continue;
      for (final number in batch) {
        final colors = fetched[number];
        _cache[number] = (
          expires: now.add(colors == null ? missTtl : cacheTtl),
          colors: colors,
        );
        if (colors != null) result[number] = colors;
      }
    }

    return result;
  }

  Future<Map<int, CompetitionTeamColors>?> _fetchBatch(
    List<int> batch,
    DateTime now,
  ) async {
    final abort = Completer<void>();
    final timeout = Timer(const Duration(seconds: 8), abort.complete);
    try {
      final uri = Uri.https('api.frc-colors.com', '/v1/team', {
        'team': [for (final number in batch) '$number'],
      });
      final request = http.AbortableRequest(
        'GET',
        uri,
        abortTrigger: abort.future,
      );
      final response = await _client
          .send(request)
          .then(http.Response.fromStream);
      if (_closed || response.statusCode != 200) return null;
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) return null;
      final teams = decoded['teams'];
      if (teams is! Map) return null;

      final parsed = <int, CompetitionTeamColors>{};
      for (final entry in teams.entries) {
        final number = int.tryParse('${entry.key}');
        final teamObj = entry.value;
        if (number == null || teamObj is! Map) continue;
        final colors = _parseColors(teamObj['colors']);
        if (colors != null) parsed[number] = colors;
      }
      return parsed;
    } on Object {
      return null;
    } finally {
      timeout.cancel();
    }
  }

  static CompetitionTeamColors? _parseColors(Object? raw) {
    if (raw is! Map) return null;
    final primary = _normalizeHex(raw['primaryHex']);
    if (primary == null) return null;
    return CompetitionTeamColors(
      primaryHex: primary,
      secondaryHex: _normalizeHex(raw['secondaryHex']),
      verified: raw['verified'] == true,
    );
  }

  static String? _normalizeHex(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    final bare = trimmed.replaceFirst(RegExp(r'^#'), '');
    if (!RegExp(r'^(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})$').hasMatch(bare)) {
      return null;
    }
    return '#$bare';
  }
}
