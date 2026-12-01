import 'src/analysis.dart';
import 'src/forms.dart';
import 'src/json_helpers.dart';
import 'src/team_cards.dart';
import 'src/value.dart';
import 'src/results.dart';

export 'src/analysis.dart';
export 'src/forms.dart';
export 'src/recipe_metadata.dart';
export 'src/results.dart';
export 'src/sources.dart';
export 'src/team_cards.dart';
export 'src/value.dart';
export 'src/views.dart';

/// A validated GamePack definition for a scouting season.
class GamePackDefinition {
  GamePackDefinition.typed({
    required this.name,
    required List<GamePackField> fields,
    required List<GamePackForm> forms,
    List<GamePackTbaField> tbaFields = const [],
    List<GamePackCalculation> calculations = const [],
    Map<String, GamePackReportChoice> reportChoices = const {},
    GamePackOutputs? outputs,
    this.season,
  }) : fields = List.unmodifiable(fields),
       forms = List.unmodifiable(forms),
       outputs = outputs ?? GamePackOutputs() {
    validateGamePackLabel(name);
    if (season != null && (season! < 1992 || season! > 9999)) {
      throw const FormatException('Enter a valid FRC season.');
    }
    _validateForms();
    analysis = GamePackAnalysis(
      fields: this.fields,
      forms: this.forms,
      tbaFields: tbaFields,
      calculations: calculations,
      reportChoices: reportChoices,
    );
    this.outputs.validate(analysis, this.forms);
  }

  static const formatVersion = 6;
  static const maxTypedFields = 256;

  final int? season;
  final String name;
  final List<GamePackField> fields;
  final GamePackOutputs outputs;
  List<GamePackTeamCardLayout> get teamCards => outputs.layouts;
  final List<GamePackForm> forms;
  late final GamePackAnalysis analysis;
  late final Map<String, GamePackField> fieldById;

  factory GamePackDefinition.fromJson(Object? raw) {
    final json = readJsonMap(raw, 'GamePack');
    final version = json['formatVersion'];
    if (version != formatVersion) {
      throw const FormatException('Unsupported GamePack format');
    }
    final fields = readDecodedList(
      json['fields'],
      GamePackField.fromJson,
      context: 'fields',
    );
    // Builders keep empty form placeholders in the editable document. They
    // are not part of the compiled definition until the form has controls.
    final forms = readDecodedList(
      json['forms'],
      GamePackForm.fromJson,
      context: 'forms',
    ).where((form) => form.controls.isNotEmpty).toList();
    final formIds = {for (final form in forms) form.id};
    final rawChoices = readOptionalJsonMap(
      json['reportChoices'],
      'reportChoices',
    );
    final reportChoices = <String, GamePackReportChoice>{
      if (rawChoices != null)
        for (final entry in rawChoices.entries)
          if (formIds.contains(entry.key))
            entry.key: readEnumValue(GamePackReportChoice.values, entry.value),
    };
    return GamePackDefinition.typed(
      name: readRequiredString(json, 'name'),
      season: readOptionalInt(json, 'season'),
      fields: fields,
      forms: forms,
      outputs: GamePackOutputs.fromJson(
        readOptionalJsonMap(json['outputs'], 'outputs') ?? const {},
      ),
      tbaFields: readDecodedList(
        json['tbaFields'],
        GamePackTbaField.fromJson,
        optional: true,
        context: 'tbaFields',
      ),
      calculations: readDecodedList(
        json['calculations'],
        GamePackCalculation.fromJson,
        optional: true,
        context: 'calculations',
      ),
      reportChoices: reportChoices,
    );
  }

  Map<String, dynamic> toJson() => {
    'formatVersion': formatVersion,
    'name': name,
    'season': ?season,
    'fields': fields.map((field) => field.toJson()).toList(),
    'forms': forms.map((form) => form.toJson()).toList(),
    'outputs': outputs.toJson(),
    'tbaFields': analysis.tbaFields.map((field) => field.toJson()).toList(),
    'calculations': analysis.calculations
        .map((recipe) => recipe.toJson())
        .toList(),
    if (analysis.reportChoices.isNotEmpty)
      'reportChoices': analysis.reportChoices.map(
        (key, choice) => MapEntry(key, choice.name),
      ),
  };

  GamePackForm formById(String id) =>
      forms.where((form) => form.id == id).firstOrNull ??
      (throw FormatException('Unknown form: $id.'));

  GamePackForm? formFor(GamePackFormKind kind) =>
      forms.where((form) => form.kind == kind).firstOrNull;

  void _validateForms() {
    if (fields.isEmpty ||
        fields.length > maxTypedFields ||
        forms.isEmpty ||
        forms.length > GamePackFormKind.values.length) {
      throw const FormatException('Add at least one form and 1–256 fields.');
    }
    final indexed = <String, GamePackField>{};
    for (final field in fields) {
      field.validateDefinition();
      if (indexed.containsKey(field.id)) {
        throw FormatException('Duplicate field ID: ${field.id}.');
      }
      indexed[field.id] = field;
    }
    fieldById = Map.unmodifiable(indexed);

    final ids = <String>{};
    final kinds = <GamePackFormKind>{};
    for (final form in forms) {
      if (!ids.add(form.id) || !kinds.add(form.kind)) {
        throw FormatException(
          'Use one form per workflow. Duplicate form: ${form.label}.',
        );
      }
      form.validate(fieldById);
    }
  }

  void validateAnswers(Map<String, Object?> answers, {String? formId}) {
    decodeAnswers(answers, formId: formId);
  }

  Map<String, GamePackValue> decodeAnswers(
    Map<String, Object?> answers, {
    String? formId,
  }) {
    final form = formId == null
        ? forms.singleOrNull ??
              (throw const FormatException(
                'Choose a form for this submission.',
              ))
        : formById(formId);
    final visible = form.visibleFields(answers);
    for (final id in visible) {
      final field = fieldById[id]!;
      if (!field.isRequired) continue;
      if (!answers.containsKey(id)) {
        throw FormatException('${field.label} is required.');
      }
      final answer = answers[id];
      if (answer is String && answer.trim().isEmpty) {
        throw FormatException('${field.label} is required.');
      }
      if (answer is List && answer.isEmpty) {
        throw FormatException('${field.label} is required.');
      }
    }
    return {
      for (final entry in answers.entries)
        entry.key: visible.contains(entry.key)
            ? fieldById[entry.key]!.readAnswer(entry.value)
            : (throw FormatException(
                'Field ${entry.key} is unavailable on this form.',
              )),
    };
  }
}
