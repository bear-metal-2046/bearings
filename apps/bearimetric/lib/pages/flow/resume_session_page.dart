import 'package:core/core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:bearimetric/data/resume_session_store.dart';
import 'package:bearimetric/providers/scouting_providers.dart';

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
      final scouts = await ref.read(scoutsProvider.future);
      final scoutIsAvailable =
          snapshot.scout.uuid == 'guest' ||
          scouts.any((scout) => scout.uuid == snapshot.scout.uuid);
      if (!scoutIsAvailable) {
        await _showUnavailable(
          'The scout saved with this session is no longer available.',
        );
        return;
      }

      final matches = await ref.read(
        matchesProvider(snapshot.event.key).future,
      );
      if (!mounted) return;
      final match = _findMatch(matches, snapshot.matchNumber);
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
              Text('Match: ${snapshot.matchNumber}'),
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
        if (mounted) context.go(snapshot.phasePath);
      } else {
        await store.clear();
        if (mounted) context.go('/config');
      }
    } on Object catch (error) {
      await _showUnavailable('The saved session could not be verified. $error');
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

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}

ScoutingMatch? _findMatch(List<ScoutingMatch> matches, int matchNumber) {
  for (final match in matches) {
    if (match.compLevel == 'qm' && match.matchNumber == matchNumber) {
      return match;
    }
  }
  for (final match in matches) {
    if (match.matchNumber == matchNumber) return match;
  }
  return null;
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
