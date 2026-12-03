import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:grove/grove.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:ui/ui.dart';
import 'package:uuid/uuid.dart';

class GamePackReportPage extends ConsumerStatefulWidget {
  const GamePackReportPage({
    super.key,
    required this.title,
    required this.event,
    required this.release,
    required this.kind,
    this.team,
    this.match,
    this.station,
    this.roster = const [],
    this.previous,
    this.writable = true,
  });

  final String title;
  final String event;
  final GamePack release;
  final GamePackFormKind kind;
  final String? team;
  final String? match;
  final int? station;
  final List<String> roster;
  final GamePackReport? previous;
  final bool writable;

  @override
  ConsumerState<GamePackReportPage> createState() => _GamePackReportPageState();
}

class _GamePackReportPageState extends ConsumerState<GamePackReportPage> {
  final _validation = GlobalKey<FormState>();
  late final _form = widget.release.definition.formFor(widget.kind);
  late final Map<String, Object?> _initialAnswers = Map.unmodifiable(
    widget.previous?.answers ??
        _form?.defaults(
          widget.release.definition.fieldById,
          roster: widget.roster,
        ) ??
        const <String, Object?>{},
  );
  late Map<String, Object?> _answers = Map<String, Object?>.of(_initialAnswers);
  late final _id = const Uuid().v4();
  late final _timestamp = DateTime.now().toUtc();
  String _reason = '';
  String? _error;
  bool _saving = false;

  bool get _isPitCorrection =>
      widget.previous != null && widget.kind == GamePackFormKind.pit;

  bool get _dirty {
    if (!widget.writable) return false;
    if (_reason.trim().isNotEmpty) return true;
    return canonicalJson(_answers) != canonicalJson(_initialAnswers);
  }

  Future<bool> _confirmDiscard() async {
    if (!_dirty || _saving) return true;
    return await BearingsAlertDialog.show<bool>(
          context: context,
          title: 'Discard unsaved changes?',
          message: 'Your edits to this report will not be saved.',
          actions: const [
            BearingsAlertAction(label: 'Keep editing', result: false),
            BearingsAlertAction(
              label: 'Discard',
              result: true,
              role: BearingsAlertActionRole.destructive,
            ),
          ],
        ) ??
        false;
  }

  Future<void> _save() async {
    if (_saving || !(_validation.currentState?.validate() ?? false)) return;
    final form = _form!;
    final previous = widget.previous;
    final reason = _reason.trim();
    if (previous != null && !_isPitCorrection && reason.isEmpty) {
      setState(() => _error = 'Enter a correction reason.');
      return;
    }
    final visible = form.visibleFields(_answers);
    final answers = {
      for (final entry in _answers.entries)
        if (visible.contains(entry.key)) entry.key: entry.value,
    };
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      widget.release.definition.validateAnswers(answers, formId: form.id);
      final grove = ref.read(bearingsGroveProvider);
      final report = GamePackReport(
        id: _id,
        event: EntityRef(widget.event),
        team:
            previous?.team ??
            (widget.team == null ? null : EntityRef(widget.team!)),
        match:
            previous?.match ??
            (widget.match == null ? null : EntityRef(widget.match!)),
        gamePack: EntityRef(widget.release.id),
        station: previous?.station ?? widget.station,
        scout: previous?.scout,
        form: form.id,
        capturedAt: _timestamp,
        answers: answers,
        supersedes: previous == null ? null : EntityRef(previous.id),
        reason: previous == null || reason.isEmpty ? null : reason,
      );
      if (previous == null || _isPitCorrection) {
        await grove.stageCreate(report);
      } else {
        await grove.create(report, allowOffline: false);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is FormatException ? error.message : '$error',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final form = _form;
    return PopScope(
      canPop: !_dirty || _saving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && mounted) {
          Navigator.of(context).pop(false);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        bottomNavigationBar: form == null || !widget.writable
            ? null
            : SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_error case final message?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          message,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: const Icon(LucideIcons.check),
                      label: Text(
                        _saving
                            ? 'Saving…'
                            : widget.previous == null
                            ? 'Save report'
                            : 'Save correction',
                      ),
                    ),
                  ],
                ),
              ),
        body: form == null
            ? Center(
                child: Text(
                  '${widget.kind.label} is unavailable for this event.',
                ),
              )
            : Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: form.pages.any((page) => page.usesGrid)
                        ? double.infinity
                        : 850,
                  ),
                  child: Form(
                    key: _validation,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: GamePackFormView(
                              fields: widget.release.definition.fieldById,
                              form: form,
                              answers: _answers,
                              enabled: widget.writable && !_saving,
                              onChanged: (answers) =>
                                  setState(() => _answers = answers),
                            ),
                          ),
                          if (widget.writable && widget.previous != null)
                            TextFormField(
                              maxLength: 1000,
                              enabled: !_saving,
                              decoration: InputDecoration(
                                labelText: _isPitCorrection
                                    ? 'Correction reason (optional)'
                                    : 'Correction reason',
                              ),
                              onChanged: (value) =>
                                  setState(() => _reason = value),
                              validator: (value) {
                                if (_isPitCorrection) return null;
                                return value?.trim().isEmpty == true
                                    ? 'Enter a reason.'
                                    : null;
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
