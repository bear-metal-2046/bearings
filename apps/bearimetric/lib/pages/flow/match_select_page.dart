import 'package:material_ui/material_ui.dart';
import 'package:core/core.dart';
import 'package:services/providers/gamepack_provider.dart';
import 'package:services/providers/permissions_provider.dart';
import 'package:bearimetric/models/scouting_session.dart' show practiceEventKey;
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:bearimetric/custom_widgets/upload_status_indicator.dart';
import 'package:bearimetric/providers/scouting_providers.dart';
import 'package:ui/widgets/bearings_spinner.dart';

class MatchSelectPage extends ConsumerStatefulWidget {
  const MatchSelectPage({super.key});

  @override
  ConsumerState<MatchSelectPage> createState() => _MatchSelectPageState();
}

class _MatchSelectPageState extends ConsumerState<MatchSelectPage> {
  // Keep a page-local choice so browsing matches does not change the session yet.
  String? _selectedId;
  // Reuse the input controller while the scout jumps to a qualification match.
  final _jumpController = TextEditingController();

  @override
  void dispose() {
    // Release the controller when this page leaves the widget tree.
    _jumpController.dispose();
    super.dispose();
  }

  void _jumpToMatch(List<CompetitionMatch> matches, String raw) {
    // Ignore invalid input, then find the matching qualification match number.
    final number = int.tryParse(raw);
    if (number == null || number < 1) {
      setState(() {});
      return;
    }
    final target = matches
        .where((m) => m.level == 'qm' && m.matchNumber == number)
        .firstOrNull;
    if (target != null) {
      // Update the preview; the session is committed only after pressing Go.
      _selectMatch(target);
    } else {
      setState(() {});
    }
  }

  void _selectMatch(CompetitionMatch match) {
    // Keep the match number field in sync with every match selection control.
    setState(() {
      _selectedId = match.id;
      final number = match.matchNumber.toString();
      if (_jumpController.text != number) {
        _jumpController.text = number;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // Watch the current scouting setup so this page reacts to session changes.
    final session = ref.watch(scoutingSessionProvider);

    // A match cannot be chosen until the event, position, and scout are set.
    if (session.event == null ||
        session.position == null ||
        session.scout == null) {
      // Return the user to setup after this frame, then show a loading state.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.go('/config');
      });
      return const Scaffold(body: Center(child: BearingsSpinner()));
    }

    final position = session.position!;
    final eventKey = session.event!.key;
    final permissions = ref.watch(permissionCheckerProvider);
    // Practice sessions use a locally assigned schedule; other sessions use the event key.
    final practice = eventKey == practiceEventKey;
    final source = practice
        ? ref.watch(practiceScheduleProvider).value
        : eventKey;
    // Reading is required for every pack; submitting is also required for event scouting.
    final canOpen =
        permissions?.hasPermission(gamePackReadPermission) == true &&
        (practice ||
            permissions?.hasPermission(gamePackSubmitPermission) == true);
    final pack = source != null && canOpen
        ? ref.watch(
            practice
                ? practiceGamePackProvider(source)
                : eventGamePackProvider(source),
          )
        : null;
    // Strategy positions need the strategy form; all other positions use the match form.
    final form = position.isStrategy
        ? GamePackFormKind.strategy
        : GamePackFormKind.match;
    GamePackDefinition? definition;
    var packMalformed = false;
    try {
      // Reading the definition can fail when the downloaded pack has invalid data.
      definition = pack?.value?.definition;
    } on FormatException {
      packMalformed = true;
    }
    final packReady = definition?.formFor(form) != null;
    // Pick the most useful status message for the current schedule, permissions, and pack state.
    final packStatus = switch (pack) {
      _ when source == null => 'No event schedule is available for practice.',
      _ when !canOpen => 'This device needs GamePack scouting access.',
      AsyncError() => 'Could not load the assigned GamePack.',
      _ when packMalformed => 'The assigned GamePack could not be read.',
      AsyncLoading() when !packReady => 'Loading the assigned GamePack…',
      _ when definition == null =>
        practice
            ? 'Assign a practice GamePack in Beariscope.'
            : 'Assign a GamePack to the event in Beariscope.',
      _ when !packReady =>
        'The assigned GamePack has no ${form.label.toLowerCase()} form.',
      _ => null,
    };

    // Keep only matches this scout can handle, in the order used by the match controls.
    final schedule = ref.watch(matchesProvider(eventKey));
    // Use the schedule's highest qualification number as the jump field's upper limit.
    final maxQualificationMatchNumber = (schedule.value ?? [])
        .where((match) => match.level == 'qm')
        .map((match) => match.matchNumber)
        .fold<int?>(
          null,
          (largest, number) =>
              largest == null || number > largest ? number : largest,
        );
    final matches =
        (schedule.value ?? [])
            .where((match) => canScoutMatch(match, position))
            .toList()
          ..sort(compareScoutingMatches);
    // Keep the Go action disabled until the entered number is a usable match number.
    String? matchNumberError;
    if (matches.length > 1) {
      final rawNumber = _jumpController.text;
      final number = int.tryParse(rawNumber);
      if (rawNumber.isEmpty) {
        matchNumberError = 'Enter a match number.';
      } else if (!RegExp(r'^[0-9]+$').hasMatch(rawNumber)) {
        matchNumberError = 'Use numerals only.';
      } else if (number == null) {
        matchNumberError = 'Enter a valid match number.';
      } else if (number < 1) {
        matchNumberError = 'Match number must be at least 1.';
      } else if (maxQualificationMatchNumber == null ||
          maxQualificationMatchNumber < 1) {
        matchNumberError = 'No qualification matches are available.';
      } else if (number > maxQualificationMatchNumber) {
        matchNumberError =
            'Match number cannot exceed $maxQualificationMatchNumber.';
      } else if (!matches.any(
        (match) => match.level == 'qm' && match.matchNumber == number,
      )) {
        matchNumberError = 'That qualification match is unavailable.';
      }
    }
    // Prefer the page's temporary selection, then the session selection, then the first match.
    final requestedId = _selectedId ?? session.matchId;
    final selected = matches
        .where((match) => match.id == requestedId)
        .firstOrNull;
    final index = selected == null ? 0 : matches.indexOf(selected);
    final preview = matches.isEmpty ? null : matches[index];
    final chosen = selected ?? (requestedId == null ? preview : null);
    // Seed the jump field with the initial preview after the first frame.
    if (preview != null && _jumpController.text.isEmpty) {
      final initialMatchNumber = preview.matchNumber.toString();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _jumpController.text.isEmpty) {
          setState(() => _jumpController.text = initialMatchNumber);
        }
      });
    }
    // Show the scout's assigned team, or the full alliance for strategy scouting.
    final team = preview?.teamNumberAt(position);
    final allianceTeams =
        (position.isRed ? preview?.red : preview?.blue)?.teams ?? const [];

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(LucideIcons.arrowLeft),
          onPressed: () => context.go('/scout'),
        ),
        title: const Text('Select Match'),
        actionsPadding: EdgeInsets.only(right: 16),
        actions: const [UploadStatusIndicator()],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            children: [
              // The scrollable area contains the session summary and match picker.
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(32.0),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Introduce the event, the scout's position, and their name.
                      Text(
                            session.event?.name ?? '',
                            style: Theme.of(context).textTheme.headlineMedium,
                            textAlign: TextAlign.center,
                          )
                          .animate()
                          .fadeIn(duration: 500.ms)
                          .slideY(
                            begin: -0.3,
                            end: 0,
                            duration: 500.ms,
                            curve: Curves.easeOut,
                          ),
                      const SizedBox(height: 8),
                      Text(
                            'Position: ${position.displayName}',
                            style: TextStyle(
                              color: Colors.black54,
                              fontSize: 25,
                            ),
                          )
                          .animate()
                          .fadeIn(delay: 100.ms, duration: 500.ms)
                          .slideY(
                            begin: -0.2,
                            end: 0,
                            delay: 100.ms,
                            duration: 500.ms,
                            curve: Curves.easeOut,
                          ),
                      Text(
                            'Scout: ${session.scout?.name ?? "—"}',
                            style: TextStyle(
                              color: Colors.black54,
                              fontSize: 25,
                            ), //Theme.of(context).textTheme.headlineSmall,
                          )
                          .animate()
                          .fadeIn(delay: 150.ms, duration: 500.ms)
                          .slideY(
                            begin: -0.2,
                            end: 0,
                            delay: 150.ms,
                            duration: 500.ms,
                            curve: Curves.easeOut,
                          ),

                      const SizedBox(height: 16),
                      // Explain why the assigned GamePack cannot currently be used, when applicable.
                      if (packStatus != null)
                        Text(packStatus, textAlign: TextAlign.center),
                      const SizedBox(height: 32),
                      // Show schedule state and team details for the current selection.
                      if (schedule.isLoading && matches.isEmpty)
                        const BearingsSpinner()
                      else if (matches.isEmpty)
                        const Text('No downloaded matches for this position.')
                      else ...[
                        if (chosen == null)
                          const Text(
                            'The selected match is unavailable. Choose another match.',
                          ),
                        if (team != null)
                          Text('Team $team')
                        else if (position.isStrategy &&
                            allianceTeams.isNotEmpty)
                          Text(
                            'Teams ${allianceTeams.map((t) => t.id.replaceFirst('frc', '')).join(' · ')}',
                          ),
                        if (matches.length > 1) ...[
                          const SizedBox(height: 16),
                          // Let the scout move one match at a time or jump by qualification number.
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            spacing: 12,
                            children: [
                              IconButton.outlined(
                                tooltip: 'Previous match',
                                onPressed: index > 0
                                    ? () => _selectMatch(matches[index - 1])
                                    : null,
                                icon: const Icon(LucideIcons.minus),
                              ),
                              SizedBox(
                                width: 120,
                                child: TextField(
                                  controller: _jumpController,
                                  keyboardType: TextInputType.number,
                                  textAlign: TextAlign.center,
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                  onChanged: (value) =>
                                      _jumpToMatch(matches, value),
                                ),
                              ),
                              IconButton.outlined(
                                tooltip: 'Next match',
                                onPressed: index + 1 < matches.length
                                    ? () => _selectMatch(matches[index + 1])
                                    : null,
                                icon: const Icon(LucideIcons.plus),
                              ),
                            ],
                          ),
                          if (matchNumberError != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                matchNumberError,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          const SizedBox(height: 8),
                          // The slider selects any match in the filtered schedule.
                          Slider(
                            value: index.toDouble(),
                            max: (matches.length - 1).toDouble(),
                            divisions: matches.length - 1,
                            label: scoutingMatchLabel(preview!),
                            semanticFormatterCallback: (value) =>
                                scoutingMatchLabel(matches[value.round()]),
                            onChanged: (value) =>
                                _selectMatch(matches[value.round()]),
                          ),
                        ],
                        if (chosen == null)
                          // Restore a sensible choice if the prior selection is no longer available.
                          TextButton(
                            onPressed: () => _selectMatch(preview),
                            child: Text(
                              'Select ${scoutingMatchLabel(preview!)}',
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
              // Commit the selected match to the session and open its GamePack form.
              Padding(
                padding: const EdgeInsets.all(32.0),
                child:
                    SizedBox(
                          width: double.infinity,
                          height: 56,
                          child: FilledButton.icon(
                            onPressed:
                                chosen != null &&
                                    packReady &&
                                    matchNumberError == null
                                ? () {
                                    ref
                                        .read(scoutingSessionProvider.notifier)
                                        .selectMatch(chosen);
                                    context.go('/gamepack-match');
                                  }
                                : null,
                            icon: const Icon(LucideIcons.play),
                            label: const Text('Go'),
                          ),
                        )
                        .animate()
                        .fadeIn(delay: 600.ms, duration: 500.ms)
                        .slideY(
                          begin: 0.3,
                          end: 0,
                          delay: 600.ms,
                          duration: 500.ms,
                          curve: Curves.easeOut,
                        )
                        .shimmer(
                          delay: 1200.ms,
                          duration: 1500.ms,
                          color: Colors.white24,
                        ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
