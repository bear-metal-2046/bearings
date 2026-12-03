import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:bearimetric/data/resume_session_store.dart';
import 'package:bearimetric/providers/scouting_providers.dart';
import 'package:services/providers/grove_provider.dart';

class ResumeSessionPage extends ConsumerStatefulWidget {
  const ResumeSessionPage({super.key});

  @override
  ConsumerState<ResumeSessionPage> createState() => _ResumeSessionPageState();
}

class _ResumeSessionPageState extends ConsumerState<ResumeSessionPage> {
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkForSession());
  }

  Future<void> _checkForSession() async {
    if (_checking) return;
    _checking = true;

    final store = ref.read(resumeSessionStoreProvider);
    final snapshot = await store.load();
    if (!mounted) return;
    if (snapshot == null) {
      context.go('/config');
      return;
    }

    final now = DateTime.now();
    if (!ResumeSessionStore.isWithinResumeWindow(
      snapshot.lastActiveAt,
      now: now,
    )) {
      await store.clear();
      if (mounted) context.go('/config');
      return;
    }

    try {
      final grove = ref.read(bearingsGroveProvider);
      final scouts = (await scoutRosterQuery(
        grove,
      ).result()).requireAvailable().items;
      final scoutIsAvailable =
          snapshot.scout.uuid == 'guest' ||
          scouts.any((scout) => scout.uuid == snapshot.scout.uuid);
      if (!scoutIsAvailable) {
        await _showUnavailable(
          'The scout saved with this session is no longer available.',
        );
        return;
      }

      final matches = ref.read(matchesProvider(snapshot.event.key)).value;
      if (matches == null) {
        throw StateError('The event schedule is still loading.');
      }
      if (!mounted) return;
      final match = matches
          .where((match) => match.id == snapshot.matchId)
          .firstOrNull;
      if (match == null) {
        await _showUnavailable(
          'That match is no longer available in the event schedule.',
        );
        return;
      }

      final teamNumber = match.teamNumberAt(snapshot.position);
      final shouldResume = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('Resume last scouting session?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Competition: ${snapshot.event.name}'),
              Text('Position: ${snapshot.position.displayName}'),
              Text('Scout: ${snapshot.scout.name}'),
              Text('Match: ${scoutingMatchLabel(match)}'),
              Text(
                'Team: ${teamNumber == '???' ? 'Not assigned' : teamNumber}',
              ),
              const SizedBox(height: 8),
              Text(_closedAgo(now.difference(snapshot.lastActiveAt))),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Discard'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Resume'),
            ),
          ],
        ),
      );
      if (!mounted) return;

      if (shouldResume == true) {
        await ref.read(scoutingSessionProvider.notifier).restore(snapshot);
        if (mounted) context.go('/gamepack-match');
      } else {
        await store.clear();
        if (mounted) context.go('/config');
      }
    } on Object {
      // A failed lookup does not prove that the saved scout or match is gone.
      // In particular, a tablet may restart before its Grove data reconnects.
      // Keep the marker so it can be verified and resumed after reconnecting.
      await _showTemporaryFailure();
    }
  }

  Future<void> _showUnavailable(String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Can’t resume scouting session'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    await ref.read(resumeSessionStoreProvider).clear();
    if (mounted) context.go('/config');
  }

  Future<void> _showTemporaryFailure() async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Can’t verify scouting session yet'),
        content: const Text(
          'The saved session was kept. Connect to the internet and reopen '
          'Bearimetric to resume it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (mounted) context.go('/config');
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}

String _closedAgo(Duration elapsed) {
  if (elapsed.inMinutes < 1) return 'Closed just now';
  if (elapsed.inHours < 1) {
    final minutes = elapsed.inMinutes;
    return 'Closed $minutes minute${minutes == 1 ? '' : 's'} ago';
  }

  final hours = elapsed.inHours;
  final minutes = elapsed.inMinutes.remainder(60);
  final hourText = '$hours hour${hours == 1 ? '' : 's'}';
  if (minutes == 0) return 'Closed $hourText ago';
  return 'Closed $hourText $minutes minute${minutes == 1 ? '' : 's'} ago';
}
