import 'dart:convert';

import 'package:core/core.dart';
import 'package:grove/grove.dart';

import 'package:honeycomb/src/entity_store.dart';

/// Validate references in the same transaction as the create. The original
/// request still goes into the retry receipt, independently of server fields.
Json Function(Json)? gamePackCreateConfirmation(
  EntityStore store,
  EntityMutation mutation,
  String actor,
) {
  if (mutation.kind != MutationKind.create) return null;
  if (mutation.type == gamePackEntity.type) {
    return (data) {
      final gamePack = gamePackEntity.decode(data);
      _validateLibraryDocument(gamePack.document);
      return gamePackEntity.encode(gamePack);
    };
  }
  if (mutation.type == gamePackFixtureEntity.type) {
    return (data) {
      final fixture = gamePackFixtureEntity.decode(data);
      _validateFixture(store, fixture);
      return gamePackFixtureEntity.encode(fixture);
    };
  }
  if (mutation.type == eventGamePackEntity.type) {
    return (data) {
      final assignment = eventGamePackEntity.decode(data);
      _validateBinding(store, assignment);
      return eventGamePackEntity.encode(assignment);
    };
  }
  if (mutation.type != gamePackReportEntity.type) return null;

  return (data) {
    final report = gamePackReportEntity.decode(data);
    if (report.event.id == practiceGamePackKey) {
      throw const FormatException('Practice reports stay on the device.');
    }
    final binding = _requireRecord(
      store,
      eventGamePackEntity,
      report.event.id,
      'Event GamePack assignment',
    );
    if (binding.gamePack?.id != report.gamePack.id) {
      throw const FormatException(
        'This GamePack is not assigned to the event.',
      );
    }
    final gamePack = _requireRecord(
      store,
      gamePackEntity,
      binding.gamePack!.id,
      'GamePack',
    );
    final definition = gamePack.definition;
    final form = definition.formById(report.formId);
    final supersedes = report.supersedes;
    var roster = const <String>[];
    if (supersedes != null) {
      final original = _requireRecord(
        store,
        gamePackReportEntity,
        supersedes.id,
        'Report to correct',
      );
      if (original.isRetraction) {
        throw const GroveException(
          'conflict',
          'A retracted report cannot be superseded.',
        );
      }
      if (!original.hasSameSubject(report)) {
        throw const FormatException(
          'A correction must preserve the report subject and GamePack.',
        );
      }
      if (store.hasReportSuccessor(original.id)) {
        throw const GroveException(
          'conflict',
          'This report already has a newer revision.',
        );
      }
      final trimmedReason = report.reason?.trim() ?? '';
      final reasonOptional =
          !report.isRetraction && form.kind == GamePackFormKind.pit;
      if (trimmedReason.isEmpty) {
        if (!reasonOptional) {
          throw const FormatException(
            'Enter a correction reason of 1–1000 characters.',
          );
        }
      } else if (trimmedReason.length > 1000) {
        throw const FormatException(
          'Enter a correction reason of 1–1000 characters.',
        );
      }
      if (report.match case final matchRef?) {
        final match = _requireRecord(
          store,
          competitionMatchEntity,
          matchRef.id,
          'Match',
        );
        roster = (report.allianceFor(match)?.teams ?? [])
            .map((team) => team.id)
            .toList();
      }
    } else {
      if (report.isRetraction || report.reason != null) {
        throw const FormatException(
          'A correction or retraction needs an existing report.',
        );
      }
      roster = _validateReportSubject(store, report, form.kind);
    }
    if (report.scout case final scout?) {
      _requireRecord(store, scoutEntity, scout.id, 'Scout');
    }
    if (report.isRetraction) {
      if (report.answers.isNotEmpty) {
        throw const FormatException('A retraction cannot contain new answers.');
      }
    } else {
      definition.validateAnswers(report.answers, formId: form.id);
      form.validateRankings(
        report.answers,
        definition.fieldById,
        roster: roster,
      );
    }
    final normalizedReason = report.reason?.trim();
    final confirmed = {
      ...gamePackReportEntity.encode(report),
      'author': actor,
      if (supersedes != null &&
          !report.isRetraction &&
          form.kind == GamePackFormKind.pit &&
          (normalizedReason == null || normalizedReason.isEmpty))
        'reason': 'Pit scouting update',
    };
    return confirmed;
  };
}

/// Validates domain invariants for GamePack, fixture, and assignment writes
/// inside [EntityStore.mutate] after the idempotency receipt check.
void Function()? gamePackMutationValidator(
  EntityStore store,
  EntityMutation mutation,
) {
  if (mutation.type == gamePackEntity.type) {
    return () => validateGamePackUpdate(store, mutation);
  }
  if (mutation.type == gamePackFixtureEntity.type) {
    return () => validateGamePackFixtureMutation(store, mutation);
  }
  if (mutation.type == eventGamePackEntity.type) {
    return () => validateEventGamePackMutation(store, mutation);
  }
  return null;
}

/// Enforces deletion and form-schema locks for library GamePacks.
void validateGamePackUpdate(EntityStore store, EntityMutation mutation) {
  if (mutation.kind == MutationKind.delete) {
    _requireRecord(store, gamePackEntity, mutation.id, 'GamePack');
    if (store.isGamePackAssigned(mutation.id) ||
        store.hasGamePackReports(mutation.id)) {
      throw const GroveException(
        'conflict',
        'Unassign this GamePack before deleting it. '
            'GamePacks with saved data cannot be deleted.',
      );
    }
    return;
  }
  if (mutation.kind != MutationKind.update) return;

  final previous = _requireRecord(
    store,
    gamePackEntity,
    mutation.id,
    'GamePack',
  );
  final updated = gamePackEntity.decode(
    applyChanges(gamePackEntity.encode(previous), mutation.changes),
  );
  _validateLibraryDocument(updated.document);
  final assignedEvents = store.gamePackEvents(mutation.id);
  if (assignedEvents.isNotEmpty) {
    final definition = updated.definition;
    if (!definition.forms.any((form) => form.controls.isNotEmpty)) {
      throw const FormatException(
        'Add at least one question while this GamePack is assigned.',
      );
    }
    if (definition.season case final year?) {
      for (final eventId in assignedEvents) {
        if (eventId == practiceGamePackKey) continue;
        final event = _requireRecord(
          store,
          competitionEventEntity,
          eventId,
          'Event',
        );
        if (year != event.season) {
          throw FormatException(
            'The GamePack is for $year, not ${event.season}.',
          );
        }
      }
    }
  }
  final hasData =
      store.hasGamePackReports(mutation.id) ||
      assignedEvents.any(store.hasEventReports);
  if (hasData &&
      _formSchema(previous.document) != _formSchema(updated.document)) {
    throw const GroveException(
      'conflict',
      'Forms cannot be edited after an assigned event has saved data.',
    );
  }
}

/// Validates [GamePackFixture] updates and deletes.
void validateGamePackFixtureMutation(
  EntityStore store,
  EntityMutation mutation,
) {
  if (mutation.kind == MutationKind.delete) {
    _requireRecord(
      store,
      gamePackFixtureEntity,
      mutation.id,
      'GamePack fixture',
    );
    return;
  }
  if (mutation.kind == MutationKind.update) {
    final previous = _requireRecord(
      store,
      gamePackFixtureEntity,
      mutation.id,
      'GamePack fixture',
    );
    final updated = gamePackFixtureEntity.decode(
      applyChanges(gamePackFixtureEntity.encode(previous), mutation.changes),
    );
    _validateFixture(store, updated);
  }
}

/// Locks an event's GamePack assignment after its first report.
void validateEventGamePackMutation(
  EntityStore store,
  EntityMutation mutation,
) {
  if (mutation.kind == MutationKind.create ||
      mutation.kind == MutationKind.update ||
      mutation.kind == MutationKind.delete) {
    if (store.hasEventReports(mutation.id)) {
      throw const GroveException(
        'conflict',
        'This event has saved GamePack data, so its assignment is locked.',
      );
    }
  }
  if (mutation.kind == MutationKind.update) {
    final updated = eventGamePackEntity.decode(
      applyChanges(
        eventGamePackEntity.encode(
          _requireRecord(
            store,
            eventGamePackEntity,
            mutation.id,
            'Event GamePack assignment',
          ),
        ),
        mutation.changes,
      ),
    );
    _validateBinding(store, updated);
  }
}

/// Keeps reports append-only after their initial submission.
void authorizeGamePackReportMutation(EntityMutation mutation) {
  if (mutation.kind != MutationKind.create) {
    throw const GroveException(
      'forbidden',
      'GamePack reports are append-only.',
    );
  }
}

void _validateFixture(EntityStore store, GamePackFixture fixture) {
  _validateLibraryDocument(fixture.data);
  _requireRecord(store, gamePackEntity, fixture.gamePack.id, 'GamePack');
}

void _validateLibraryDocument(dynamic document) {
  if (utf8.encode(jsonEncode(document)).length > 1024 * 1024) {
    throw const FormatException('A GamePack document must be up to 1 MB.');
  }
}

/// The fields referenced by form controls are captured answer schema too.
/// Other fields, calculations, layouts, and metadata remain editable.
String _formSchema(dynamic document) {
  if (document is! Json) return canonicalJson({'invalid': document});
  final rawForms = document['forms'];
  final forms = rawForms is List ? rawForms : const <dynamic>[];
  try {
    final fieldIds = <String>{};
    for (final raw in forms) {
      if (raw is! Map) throw const FormatException('Invalid form');
      final form = GamePackForm.fromJson(Map<String, dynamic>.from(raw));
      fieldIds.addAll(form.controls.map((control) => control.field));
    }
    final rawFields = document['fields'];
    final fields = rawFields is List
        ? rawFields.where((field) {
            if (field is! Map) return false;
            return fieldIds.contains(field['id']);
          }).toList()
        : const <dynamic>[];
    return canonicalJson({'forms': forms, 'fields': fields});
  } on Object {
    // If a stored form is already unreadable, fail closed for its schema while
    // still allowing edits to other document sections.
    return canonicalJson({'forms': forms, 'fields': document['fields']});
  }
}

List<String> _validateReportSubject(
  EntityStore store,
  GamePackReport report,
  GamePackFormKind kind,
) {
  final team = report.team;
  final station = report.station;
  final matchRef = report.match;
  final needsMatch =
      kind == GamePackFormKind.match || kind == GamePackFormKind.strategy;
  if (kind != GamePackFormKind.notes && (matchRef != null) != needsMatch) {
    throw const FormatException(
      'This form and report have different match scopes.',
    );
  }
  if ((team == null) != (kind == GamePackFormKind.strategy)) {
    throw const FormatException(
      'This form and report have different team scopes.',
    );
  }
  if ((matchRef == null || kind == GamePackFormKind.notes) && station != null) {
    throw const FormatException('This report has no scout station.');
  }
  if (matchRef == null) {
    _requireRecord(store, competitionTeamEntity, team!.id, 'Team');
    return const [];
  }
  final match = _requireRecord(
    store,
    competitionMatchEntity,
    matchRef.id,
    'Match',
  );
  if (match.event.id != report.event.id) {
    throw const FormatException('The match belongs to a different event.');
  }
  switch (kind) {
    case GamePackFormKind.match:
      if (station == null || station < 0 || station > 5) {
        throw const FormatException('Choose a robot station.');
      }
      final teams = report.allianceFor(match)?.teams ?? [];
      final index = station % 3;
      if (teams.length <= index || teams[index].id != team!.id) {
        throw const FormatException(
          'The team does not match the selected alliance station.',
        );
      }
    case GamePackFormKind.strategy:
      if ((station != 6 && station != 7) ||
          report.allianceFor(match)?.teams.isNotEmpty != true) {
        throw const FormatException('Choose a scheduled alliance.');
      }
    case GamePackFormKind.notes:
      final lineup = [...?match.red?.teams, ...?match.blue?.teams];
      if (!lineup.any((entry) => entry.id == team!.id)) {
        throw const FormatException(
          'Choose a team scheduled for this match.',
        );
      }
    case GamePackFormKind.pit:
      break;
  }
  return (report.allianceFor(match)?.teams ?? [])
      .map((team) => team.id)
      .toList();
}

void _validateBinding(EntityStore store, EventGamePack binding) {
  final practice = binding.id == practiceGamePackKey;
  if (practice) {
    final schedule = binding.practiceEvent;
    if (schedule == null || binding.gamePack == null) {
      throw const FormatException('Choose a practice event and GamePack.');
    }
    _requireRecord(
      store,
      competitionEventEntity,
      schedule.id,
      'Practice event',
    );
  } else if (binding.practiceEvent != null) {
    throw const FormatException(
      'Only the practice assignment can set a practice event.',
    );
  }
  final event = practice
      ? null
      : _requireRecord(store, competitionEventEntity, binding.id, 'Event');
  if (binding.gamePack == null) return;
  final gamePack = _requireRecord(
    store,
    gamePackEntity,
    binding.gamePack!.id,
    'GamePack',
  );
  _validateLibraryDocument(gamePack.document);
  final definition = gamePack.definition;
  if (!definition.forms.any((form) => form.controls.isNotEmpty)) {
    throw const FormatException(
      'Add at least one question before assigning this GamePack.',
    );
  }
  if (definition.season case final year?
      when event != null && year != event.season) {
    throw FormatException(
      'The GamePack is for $year, not ${event.season}.',
    );
  }
}

T _requireRecord<T>(
  EntityStore store,
  EntityDescriptor<T> descriptor,
  String id,
  String label,
) {
  final record = store.get(descriptor.type, id);
  if (record == null || record.deleted) {
    throw GroveException('not_found', '$label unavailable: $id');
  }
  return descriptor.read(record);
}
