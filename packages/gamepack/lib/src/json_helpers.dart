Map<String, dynamic> readJsonMap(Object? value, [String context = 'object']) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) {
      if (key is! String) {
        throw FormatException('Expected text key in $context.');
      }
      return MapEntry(key, item);
    });
  }
  throw FormatException('Expected $context.');
}

Map<String, dynamic>? readOptionalJsonMap(
  Object? value, [
  String context = 'object',
]) => value == null ? null : readJsonMap(value, context);

List<dynamic> readJsonList(Object? value, [String context = 'list']) {
  if (value is List<dynamic>) return value;
  throw FormatException('Expected $context.');
}

List<T> readDecodedList<T>(
  Object? value,
  T Function(Map<String, dynamic>) decode, {
  bool optional = false,
  String context = 'list',
}) {
  if (value == null && optional) return <T>[];
  return readJsonList(
    value,
    context,
  ).map((item) => decode(readJsonMap(item, '$context item'))).toList();
}

List<String> readStringList(
  Object? value, {
  bool optional = true,
  String context = 'text list',
}) {
  if (value == null && optional) return const <String>[];
  final items = readJsonList(value, context);
  return items.map((item) {
    if (item is String) return item;
    throw FormatException('Expected text entry in $context.');
  }).toList();
}

Map<String, String> readStringMap(
  Object? value, {
  bool optional = false,
  String context = 'map',
}) {
  if (value == null && optional) return const <String, String>{};
  final map = readJsonMap(value, context);
  return map.map((key, item) {
    if (item is! String) {
      throw FormatException('Expected text value for $key in $context.');
    }
    return MapEntry(key, item);
  });
}

String readRequiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is String) return value;
  throw FormatException('Missing or invalid "$key".');
}

String? readOptionalString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is String) return value;
  throw FormatException('Invalid "$key".');
}

bool readRequiredBool(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is bool) return value;
  throw FormatException('Missing or invalid "$key".');
}

int readRequiredInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is int) return value;
  throw FormatException('Missing or invalid "$key".');
}

int? readOptionalInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is int) return value;
  throw FormatException('Invalid "$key".');
}

num? readOptionalNum(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is num) return value;
  throw FormatException('Invalid "$key".');
}

T readEnumValue<T extends Enum>(List<T> choices, Object? name) {
  if (name is! String) throw FormatException('Unsupported option: $name.');
  for (final choice in choices) {
    if (choice.name == name) return choice;
  }
  throw FormatException('Unsupported option: $name.');
}
