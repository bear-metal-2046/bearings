import 'dart:async';

import 'package:bearimetric/custom_widgets/upload_status_indicator.dart';
import 'package:bearimetric/data/scouting_store.dart';
import 'package:bearimetric/models/scouting_session.dart' show practiceEventKey;
import 'package:bearimetric/providers/app_provider.dart';
import 'package:bearimetric/providers/scouting_providers.dart';
import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:grove/grove.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/competition_provider.dart';
import 'package:services/providers/gamepack_provider.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:ui/widgets/bearings_popup_menu.dart';
import 'package:ui/widgets/forms/gamepack_form_view.dart';

class GamePackScoutPage extends ConsumerStatefulWidget {
  const GamePackScoutPage({
    super.key,
    required this.event,
    required this.position,
    this.scoutId,
    required this.initialMatchId,
    this.overrideGamePackId,
    this.onMatchSelected,
    this.onChooseMatch,
    this.onBack,
  });

  final String event;
  final ScoutPosition position;
  final String? scoutId;
  final String initialMatchId;
  final String? overrideGamePackId;
  final ValueChanged<CompetitionMatch>? onMatchSelected;
  final VoidCallback? onBack;
  final VoidCallback? onChooseMatch;

  @override
  ConsumerState<GamePackScoutPage> createState() => _GamePackScoutPageState();
}

enum _ExitChoice { submit, saveDraft, cancel }

class _GamePackScoutPageState extends ConsumerState<GamePackScoutPage> {
  var _report = GlobalKey<_GamePackReportFormState>();
  Object? _reportIdentity;
  String? _selectedMatch;
  bool _navigating = false;

  Future<bool> _confirm(String title, String message, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _handleExit() async {
    if (_navigating || widget.onBack == null) return;
    setState(() => _navigating = true);
    try {
      final report = _report.currentState;
      if (report == null) {
        widget.onBack!();
        return;
      }
      if (report._changed || report._record?.isDraft == true) {
        final choice = await showDialog<_ExitChoice>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Submit match before exiting?'),
            content: const Text('You have unsubmitted answers for this match.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(_ExitChoice.cancel),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () =>
                    Navigator.of(context).pop(_ExitChoice.saveDraft),
                child: const Text('Save Draft'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(_ExitChoice.submit),
                child: const Text('Submit & Exit'),
              ),
            ],
          ),
        );
        if (!mounted || choice == null || choice == _ExitChoice.cancel) return;
        if (choice == _ExitChoice.submit) {
          if (await report._submit(explicit: true) && mounted) {
            widget.onBack!();
          }
          return;
        }
        if (await report._flushDraft() && mounted) {
          widget.onBack!();
        }
        return;
      }

      if (await _confirm(
            'Exit Scouting',
            'Are you sure you want to exit this match?',
            'Exit',
          ) &&
          mounted) {
        if (await report._flushDraft() && mounted) {
          widget.onBack!();
        }
      }
    } finally {
      if (mounted) setState(() => _navigating = false);
    }
  }

  Future<void> _changeMatch(CompetitionMatch match) async {
    if (_navigating) return;
    setState(() => _navigating = true);
    try {
      if (!mounted) return;
      final report = _report.currentState;
      if (report == null) {
        _select(match);
        return;
      }
      if (!report._changed && report._record?.isDraft != true) {
        if (await report._flushDraft() && mounted) {
          _select(match);
        }
        return;
      }
      if (await report._submit(explicit: true) && mounted) {
        _select(match);
        return;
      }
      if (!mounted) return;
      final leaveDraft = await _confirm(
        'Incomplete answers',
        'Fix the highlighted fields before submitting, or keep this match as a local draft and switch.',
        'Leave as Draft',
      );
      if (leaveDraft && mounted && await report._flushDraft() && mounted) {
        _select(match);
      }
    } finally {
      if (mounted) setState(() => _navigating = false);
    }
  }

  AppBar _appBar(Widget title) {
    final isDark = ref.watch(brightnessNotifierProvider) == Brightness.dark;
    final allianceColor = widget.position.isRed ? Colors.red : Colors.blue;
    return AppBar(
      backgroundColor: allianceColor.withValues(alpha: isDark ? 0.22 : 0.14),
      leading: widget.onBack == null
          ? null
          : IconButton(
              icon: const Icon(LucideIcons.x),
              tooltip: 'Exit to Scout Selection',
              onPressed: _navigating ? null : _handleExit,
            ),
      title: title,
      actionsPadding: const EdgeInsets.only(right: 4),
      actions: [
        const Padding(
          padding: EdgeInsets.only(left: 8, right: 4),
          child: UploadStatusIndicator(),
        ),
        if (!widget.position.isStrategy)
          IconButton(
            isSelected: isDark,
            tooltip: isDark ? 'Use light theme' : 'Use dark theme',
            iconSize: 18,
            icon: const Icon(LucideIcons.sun),
            selectedIcon: const Icon(LucideIcons.moon),
            onPressed: () => ref
                .read(brightnessNotifierProvider.notifier)
                .changeBrightness(!isDark),
          ),
      ],
    );
  }

  String _teamLabel(EntityRef<CompetitionTeam> team) =>
      'Team ${team.id.replaceFirst('frc', '')}';

  void _select(CompetitionMatch match) {
    setState(() => _selectedMatch = match.id);
    widget.onMatchSelected?.call(match);
  }

  @override
  Widget build(BuildContext context) {
    final practice = widget.event == practiceEventKey;
    final source = practice
        ? ref.watch(practiceScheduleProvider)
        : AsyncData<String?>(widget.event);
    final body = source.when(
      loading: _loadingScreen,
      error: (error, _) => _status('Practice schedule unavailable: $error'),
      data: (event) => event == null
          ? _status('No event schedule is available for practice.')
          : ref
                .watch(
                  widget.overrideGamePackId != null
                      ? gamePackProvider(widget.overrideGamePackId!)
                      : practice
                      ? practiceGamePackProvider(event)
                      : eventGamePackProvider(event),
                )
                .when(
                  loading: _loadingScreen,
                  error: (error, _) => _status('GamePack unavailable: $error'),
                  data: (pack) => pack == null
                      ? _status(
                          practice
                              ? 'Assign a practice GamePack in Beariscope.'
                              : 'No GamePack is assigned to $event.',
                        )
                      : _buildSchedule(pack, event, practice),
                ),
    );
    return PopScope(
      canPop: widget.onBack == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && widget.onBack != null) {
          unawaited(_handleExit());
        }
      },
      child: body,
    );
  }

  Widget _buildSchedule(GamePack pack, String event, bool practice) {
    final GamePackDefinition definition;
    try {
      definition = pack.definition;
    } on FormatException {
      return _status('The assigned GamePack could not be read.');
    }
    final form = definition.formFor(
      widget.position.isStrategy
          ? GamePackFormKind.strategy
          : GamePackFormKind.match,
    );
    if (form == null) {
      return _status(
        'This GamePack has no form for ${widget.position.displayName}.',
      );
    }
    final grove = ref.watch(bearingsGroveProvider);
    final schedule = ref.watch(competitionMatchesProvider(event));
    return schedule.when(
      loading: _loadingScreen,
      error: (error, _) => _status('Schedule unavailable: $error'),
      data: (snapshot) {
        if (!snapshot.hasSnapshot || snapshot.updateRequired) {
          return _status(
            'Open this event online to download its match schedule.',
          );
        }
        final options =
            <String, (CompetitionMatch, EntityRef<CompetitionTeam>?)>{};
        final index = widget.position.allianceIndex;
        for (final match in snapshot.items) {
          final teams = (widget.position.isRed ? match.red : match.blue)?.teams;
          if (teams == null || teams.isEmpty) continue;
          if (widget.position.isStrategy) {
            options[match.id] = (match, null);
          } else if (index >= 0 && index < teams.length) {
            options[match.id] = (match, teams[index]);
          }
        }
        if (options.isEmpty) {
          return _status(
            'No scheduled matches for ${widget.position.displayName}.',
          );
        }
        final sorted = options.values.toList()
          ..sort((a, b) => compareScoutingMatches(a.$1, b.$1));
        final requested = _selectedMatch ?? widget.initialMatchId;
        final selected = options[requested];
        if (selected == null) {
          return _shell(
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  const Text(
                    'This match is unavailable in the downloaded schedule.',
                    textAlign: TextAlign.center,
                  ),
                  if (widget.onChooseMatch != null)
                    FilledButton(
                      onPressed: widget.onChooseMatch,
                      child: const Text('Choose another match'),
                    ),
                ],
              ),
            ),
          );
        }
        final records = ref.watch(scoutingRecordsProvider).value ?? const [];
        final drafts = {
          for (final record in records)
            if (record.isDraft) record.key,
        };
        final (match, team) = selected;
        final allianceTeams =
            (widget.position.isRed ? match.red : match.blue)?.teams ?? const [];
        final identity = (
          grove,
          pack.id,
          form.id,
          match.id,
          team?.id,
          allianceTeams.map((t) => t.id).join(','),
          widget.position,
          widget.scoutId,
          practice,
        );
        if (_reportIdentity != identity) {
          _reportIdentity = identity;
          _report = GlobalKey<_GamePackReportFormState>();
        }
        final indexInSchedule = sorted.indexOf(selected);
        final previous = indexInSchedule > 0
            ? sorted[indexInSchedule - 1].$1
            : null;
        final next = indexInSchedule + 1 < sorted.length
            ? sorted[indexInSchedule + 1].$1
            : null;
        final matchTitle =
            '${scoutingMatchLabel(match)} · ${widget.position.displayName}'
            '${team == null ? '' : ' · ${_teamLabel(team)}'}';
        final title = Text(
          matchTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleLarge,
        );
        return Scaffold(
          appBar: _appBar(
            sorted.length == 1
                ? title
                : BearingsPopupMenu(
                    triggerBuilder: (context, controller, focusNode) => Tooltip(
                      message: 'Select match',
                      child: TextButton(
                        focusNode: focusNode,
                        onPressed: _navigating
                            ? null
                            : () => controller.isOpen
                                  ? controller.close()
                                  : controller.open(),
                        style: TextButton.styleFrom(
                          foregroundColor: Theme.of(context)
                              .colorScheme
                              .onSurface,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: const Size(48, 48),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(child: title),
                            const SizedBox(width: 6),
                            const Icon(Icons.expand_more, size: 20),
                          ],
                        ),
                      ),
                    ),
                    menuChildren: [
                      for (final (option, team) in sorted)
                        BearingsMenuItem(
                          selected: option.id == match.id,
                          onPressed: () {
                            if (option.id != match.id) _changeMatch(option);
                          },
                          child: Text(
                            '${scoutingMatchLabel(option)}'
                            '${team == null ? '' : ' · ${_teamLabel(team)}'}'
                            '${drafts.contains(scoutingRecordKey(practice: practice, pack: pack.id, form: form.id, match: option.id, station: widget.position.posIndex, team: team?.id, scout: widget.scoutId)) ? ' · Draft' : ''}',
                          ),
                        ),
                    ],
                  ),
          ),
          body: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: form.pages.any((page) => page.usesGrid)
                      ? double.infinity
                      : 840,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.position.isStrategy &&
                          allianceTeams.isNotEmpty)
                        Text(
                          'Alliance teams: ${allianceTeams.map((t) => t.id.replaceFirst('frc', '')).join(' · ')}',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      if (practice)
                        const Text('Practice submissions stay on this device.'),
                      if (snapshot.offline)
                        const Text('Using the downloaded schedule'),
                      Expanded(
                        child: _GamePackReportForm(
                          key: _report,
                          form: form,
                          definition: definition,
                          scoutId: widget.scoutId,
                          match: match,
                          team: team,
                          position: widget.position,
                          gamePack: pack,
                          onPreviousMatch: _navigating || previous == null
                              ? null
                              : () => _changeMatch(previous),
                          onNextMatch: _navigating || next == null
                              ? null
                              : () => _changeMatch(next),
                          practice: practice,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _loadingScreen() =>
      _shell(const Center(child: CircularProgressIndicator()));

  Widget _status(String message) => _shell(
    Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Text(message, textAlign: TextAlign.center),
      ),
    ),
  );

  Widget _shell(Widget body) => Scaffold(
    appBar: _appBar(
      Text(widget.event == practiceEventKey ? 'Practice' : 'Scouting'),
    ),
    body: body,
  );
}

class _GamePackReportForm extends ConsumerStatefulWidget {
  const _GamePackReportForm({
    required super.key,
    required this.form,
    required this.definition,
    required this.scoutId,
    required this.onPreviousMatch,
    required this.onNextMatch,
    required this.practice,
    required this.match,
    required this.team,
    required this.position,
    required this.gamePack,
  });

  final GamePackForm form;
  final GamePackDefinition definition;
  final String? scoutId;
  final VoidCallback? onPreviousMatch;
  final VoidCallback? onNextMatch;
  final bool practice;
  final CompetitionMatch match;
  final EntityRef<CompetitionTeam>? team;
  final ScoutPosition position;
  final GamePack gamePack;

  @override
  ConsumerState<_GamePackReportForm> createState() =>
      _GamePackReportFormState();
}

class _GamePackReportFormState extends ConsumerState<_GamePackReportForm> {
  final _form = GlobalKey<FormState>();
  late final _store = ref.read(scoutingStoreProvider);
  late final _draftKey = scoutingRecordKey(
    practice: widget.practice,
    pack: widget.gamePack.id,
    form: widget.form.id,
    match: widget.match.id,
    station: widget.position.posIndex,
    team: widget.team?.id,
    scout: widget.scoutId,
  );
  late final ScoutingSubject _subject = ScoutingSubject(
    event: widget.match.event.id,
    match: widget.match.id,
    team: widget.team?.id,
    gamePack: widget.gamePack.id,
    station: widget.position.posIndex,
    form: widget.form.id,
    scout: widget.scoutId,
  );
  late final List<String> _roster =
      ((widget.position.isRed ? widget.match.red : widget.match.blue)?.teams ??
              [])
          .map((team) => team.id)
          .toList();
  late final _defaults = widget.form.defaults(
    widget.definition.fieldById,
    roster: _roster,
  );
  Future<void> _writes = Future.value();
  bool _loading = true;
  bool _saving = false;
  bool _draftWriteFailed = false;
  ScoutingRecord? _record;
  late Map<String, Object?> _answers = Map.of(_defaults);
  String? _submittedCanonical;

  Json _visibleAnswers(Map<String, Object?> answers) {
    final visible = widget.form.visibleFields(answers);
    return {
      for (final entry in answers.entries)
        if (visible.contains(entry.key)) entry.key: entry.value,
    };
  }

  bool get _hasSubmitted => _submittedCanonical != null;

  bool get _changed => _submittedCanonical != null
      ? canonicalJson(_visibleAnswers(_answers)) != _submittedCanonical
      : canonicalJson(_visibleAnswers(_answers)) !=
            canonicalJson(_visibleAnswers(_defaults));

  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_restore());
  }

  @override
  void didUpdateWidget(covariant _GamePackReportForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.gamePack.id != widget.gamePack.id ||
        oldWidget.match.id != widget.match.id ||
        oldWidget.form.id != widget.form.id ||
        oldWidget.position != widget.position ||
        oldWidget.scoutId != widget.scoutId ||
        oldWidget.practice != widget.practice) {
      unawaited(_restore());
    }
  }

  Future<void> _restore() async {
    try {
      final local = await _store.read(_draftKey);
      if (!mounted) return;
      _record = local;
      if (local != null) {
        _answers = Map.of(local.answers);
        final baseline = local.ready ?? local.confirmedAnswers;
        if (baseline != null) {
          _submittedCanonical = canonicalJson(baseline);
        }
        _error = local.error;
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not reopen draft: $error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _saveDraft(Map<String, Object?> answers) {
    setState(() {
      _answers = answers;
      _error = null;
    });
    _writes = _store
        .save(
          _draftKey,
          subject: _subject,
          answers: answers,
          working: _visibleAnswers(answers),
          defaults: _visibleAnswers(_defaults),
          practice: widget.practice,
        )
        .then((_) async {
          _draftWriteFailed = false;
          final updated = await _store.read(_draftKey);
          if (mounted && updated != null) {
            setState(() => _record = updated);
          }
        })
        .catchError((Object error) {
          _draftWriteFailed = true;
          if (mounted) {
            setState(() => _error = 'Could not save draft: $error');
          }
        });
  }

  Future<bool> _flushDraft() async {
    await _writes;
    return !_draftWriteFailed;
  }

  Future<bool> _submit({bool explicit = false}) async {
    if (_loading || _saving) return false;

    final answers = _visibleAnswers(_answers);
    final validForm = _form.currentState?.validate() ?? true;
    String? validationError;
    if (!validForm) {
      validationError = 'Check highlighted fields before submitting.';
    } else {
      try {
        widget.definition.validateAnswers(answers, formId: widget.form.id);
        widget.form.validateRankings(
          answers,
          widget.definition.fieldById,
          roster: _roster,
        );
      } on FormatException catch (error) {
        validationError = error.message;
      }
    }

    if (validationError != null) {
      if (explicit && mounted) setState(() => _error = validationError);
      return false;
    }
    if (!mounted) return false;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _writes;
      await _store.save(
        _draftKey,
        subject: _subject,
        answers: _answers,
        working: answers,
        defaults: _visibleAnswers(_defaults),
        practice: widget.practice,
        ready: answers,
        forceRetry: explicit,
      );
      final saved = await _store.read(_draftKey);
      _draftWriteFailed = false;
      if (mounted) {
        setState(() {
          _record = saved;
          _submittedCanonical = canonicalJson(answers);
        });
      }
      return true;
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not save match: $error');
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
        child: SizedBox(width: 96, child: LinearProgressIndicator()),
      );
    }
    final liveRecord =
        ref
            .watch(scoutingRecordsProvider)
            .value
            ?.where((r) => r.key == _draftKey)
            .firstOrNull ??
        _record;
    final statusLabel = widget.practice
        ? (_changed ? 'Draft' : (_hasSubmitted ? 'Practice saved' : 'Practice'))
        : (liveRecord?.statusLabel ??
              (_hasSubmitted && !_changed ? 'Queued' : 'Not submitted'));
    final canSubmit =
        !_saving && (!_hasSubmitted || _changed || liveRecord?.error != null);

    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(statusLabel),
                ),
                FilledButton.icon(
                  onPressed: canSubmit ? () => _submit(explicit: true) : null,
                  icon: Icon(
                    _hasSubmitted && !_changed
                        ? LucideIcons.checkCheck
                        : LucideIcons.check,
                  ),
                  label: Text(
                    _saving
                        ? 'Saving…'
                        : _hasSubmitted && !_changed
                        ? 'Submitted'
                        : 'Submit report',
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: GamePackFormView(
              fields: widget.definition.fieldById,
              form: widget.form,
              answers: _answers,
              onChanged: _saveDraft,
              enabled: !_saving,
            ),
          ),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const Divider(height: 16),
          _MatchNavigation(
            onPrevious: _saving ? null : widget.onPreviousMatch,
            onNext: _saving ? null : widget.onNextMatch,
          ),
        ],
      ),
    );
  }
}

class _MatchNavigation extends StatelessWidget {
  const _MatchNavigation({required this.onPrevious, required this.onNext});

  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
    final style = OutlinedButton.styleFrom(
      minimumSize: Size(48, 48 + (scale - 1).clamp(0.0, 2.0) * 14),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      backgroundColor: colors.surfaceContainerHigh,
      disabledBackgroundColor: colors.surfaceContainerHigh,
      foregroundColor: colors.onSurface,
      side: BorderSide(color: colors.outlineVariant),
      shape: const StadiumBorder(),
      visualDensity: VisualDensity.standard,
      textStyle: Theme.of(context).textTheme.labelLarge,
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      spacing: 12,
      children: [
        Tooltip(
          message: 'Previous Match',
          child: OutlinedButton.icon(
            style: style,
            onPressed: onPrevious,
            icon: const Icon(LucideIcons.chevronLeft, size: 18),
            label: const Text('Previous'),
          ),
        ),
        Tooltip(
          message: 'Next Match',
          child: OutlinedButton(
            style: style,
            onPressed: onNext,
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                Text('Next'),
                Icon(LucideIcons.chevronRight, size: 18),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
