import 'analysis.dart';
import 'value.dart';

/// Shared declarative metadata for all [GamePackRecipe] operations so validation
/// and visual calculation editors derive ports, types, and scopes from one place.
class GamePackRecipeMeta {
  const GamePackRecipeMeta({
    required this.description,
    this.requiredPorts = const {'value': 'Input value'},
    this.optionalPorts = const {},
    this.variadic = false,
    this.variadicDefaultPort = ('value', 'First value'),
    this.allowedScopes = GamePackGrain.values,
  });

  final String description;
  final Map<String, String> requiredPorts;
  final Map<String, String> optionalPorts;
  final bool variadic;
  final (String, String) variadicDefaultPort;
  final List<GamePackGrain> allowedScopes;

  Set<String>? get allowedPorts =>
      variadic ? null : {...requiredPorts.keys, ...optionalPorts.keys};

  String get firstPort {
    if (requiredPorts.isNotEmpty) return requiredPorts.keys.first;
    if (variadic) return variadicDefaultPort.$1;
    return 'value';
  }

  Map<String, String> portsFor(
    GamePackStepNode node, {
    String Function(String key)? labelForKey,
  }) {
    final base = variadic
        ? (node.inputs.isEmpty
              ? {variadicDefaultPort.$1: variadicDefaultPort.$2}
              : const <String, String>{})
        : {
            ...requiredPorts,
            for (final entry in optionalPorts.entries)
              if (node.inputs.containsKey(entry.key) &&
                  node.operation == GamePackRecipe.scale)
                entry.key: entry.value,
          };
    return {
      ...base,
      if (node.operation != GamePackRecipe.scale)
        for (final key in node.inputs.keys)
          if (!base.containsKey(key))
            key:
                optionalPorts[key] ??
                (labelForKey != null ? labelForKey(key) : key),
    };
  }

  bool hasMorePorts(GamePackStepNode node) {
    if (variadic) return true;
    for (final key in optionalPorts.keys) {
      if (!node.inputs.containsKey(key)) return true;
    }
    return false;
  }
}

const Map<GamePackRecipe, GamePackRecipeMeta> gamePackRecipeMetadata = {
  GamePackRecipe.average: GamePackRecipeMeta(
    description: 'Combine numeric values across matches or teams.',
  ),
  GamePackRecipe.sum: GamePackRecipeMeta(
    description: 'Add numeric values across matches or teams.',
  ),
  GamePackRecipe.count: GamePackRecipeMeta(
    description: 'Count how many matching rows have a value.',
  ),
  GamePackRecipe.rate: GamePackRecipeMeta(
    description: 'Calculate the percentage of answers that are Yes.',
  ),
  GamePackRecipe.mostCommon: GamePackRecipeMeta(
    description: 'Find the most frequently reported answer.',
  ),
  GamePackRecipe.series: GamePackRecipeMeta(
    description: 'Collect values in order across matches.',
  ),
  GamePackRecipe.add: GamePackRecipeMeta(
    description: 'Add two or more numbers together.',
    requiredPorts: {},
    variadic: true,
  ),
  GamePackRecipe.subtract: GamePackRecipeMeta(
    description: 'Subtract the second number from the first.',
    requiredPorts: {'left': 'First value', 'right': 'Second value'},
  ),
  GamePackRecipe.meanOf: GamePackRecipeMeta(
    description: 'Average two or more values in the same scope.',
    requiredPorts: {},
    variadic: true,
  ),
  GamePackRecipe.any: GamePackRecipeMeta(
    description: 'Yes when at least one input is Yes.',
    requiredPorts: {},
    variadic: true,
  ),
  GamePackRecipe.condition: GamePackRecipeMeta(
    description: 'Test a value against a rule to produce Yes or No.',
  ),
  GamePackRecipe.excludeValue: GamePackRecipeMeta(
    description: 'Hide a specific value so it reads as missing.',
  ),
  GamePackRecipe.text: GamePackRecipeMeta(
    description: 'Join a list of text choices into one label.',
  ),
  GamePackRecipe.latestNote: GamePackRecipeMeta(
    description: 'Pick the newest non-empty note across selected fields.',
    requiredPorts: {},
    variadic: true,
    allowedScopes: [GamePackGrain.team],
  ),
  GamePackRecipe.scale: GamePackRecipeMeta(
    description: 'Adjust team counts using the official alliance total.',
    requiredPorts: {
      'scouted': 'Scouted team value',
      'official': 'Official alliance total',
    },
    optionalPorts: {'extra': 'Extra alliance contribution'},
    allowedScopes: [GamePackGrain.teamMatch],
  ),
  GamePackRecipe.rows: GamePackRecipeMeta(
    description: 'Build a table or match trend from row-level fields.',
    requiredPorts: {},
    variadic: true,
  ),
  GamePackRecipe.ballotRank: GamePackRecipeMeta(
    description: 'Rank teams across strategy alliance ballots.',
    allowedScopes: [GamePackGrain.team],
  ),
  GamePackRecipe.ballotScore: GamePackRecipeMeta(
    description: 'Compute a standardized score from alliance ballots.',
    allowedScopes: [GamePackGrain.team],
  ),
  GamePackRecipe.compare: GamePackRecipeMeta(
    description: 'Compare scouted alliance totals against official scores.',
    requiredPorts: {
      'scouted': 'Scouted team value',
      'official': 'Official alliance total',
    },
    optionalPorts: {'scouted_other': 'Second scouting value'},
    allowedScopes: [GamePackGrain.event],
  ),
  GamePackRecipe.flagged: GamePackRecipeMeta(
    description: 'Keep only rows flagged by an alliance comparison.',
  ),
  GamePackRecipe.countRows: GamePackRecipeMeta(
    description: 'Count the number of items in a list or table.',
  ),
  GamePackRecipe.countLabel: GamePackRecipeMeta(
    description: 'Format an integer count with singular/plural labels.',
  ),
  GamePackRecipe.constant: GamePackRecipeMeta(
    description: 'Provide a fixed number, text, or Yes/No value.',
    requiredPorts: {},
    allowedScopes: [GamePackGrain.event],
  ),
  GamePackRecipe.multiply: GamePackRecipeMeta(
    description: 'Multiply two or more numbers together.',
    requiredPorts: {},
    variadic: true,
  ),
  GamePackRecipe.divide: GamePackRecipeMeta(
    description: 'Divide the first number by the second.',
    requiredPorts: {'left': 'First value', 'right': 'Second value'},
  ),
  GamePackRecipe.fallback: GamePackRecipeMeta(
    description: 'Use a fallback value when the primary value is missing.',
    requiredPorts: {'value': 'Primary value', 'fallback': 'Fallback value'},
  ),
  GamePackRecipe.choose: GamePackRecipeMeta(
    description: 'Pick between two values based on a Yes/No condition.',
    requiredPorts: {
      'condition': 'Condition',
      'then': 'When yes',
      'else': 'When no',
    },
  ),
  GamePackRecipe.less: GamePackRecipeMeta(
    description: 'Yes when the first number is less than the second.',
    requiredPorts: {'left': 'First value', 'right': 'Second value'},
  ),
  GamePackRecipe.all: GamePackRecipeMeta(
    description: 'Yes only when every input is Yes.',
    requiredPorts: {},
    variadic: true,
  ),
  GamePackRecipe.not: GamePackRecipeMeta(
    description: 'Flip Yes to No and No to Yes.',
  ),
  GamePackRecipe.empirical: GamePackRecipeMeta(
    description: 'Build a probability distribution from observed values.',
  ),
  GamePackRecipe.bernoulli: GamePackRecipeMeta(
    description: 'Build a Yes/No distribution from a probability (0–1).',
  ),
  GamePackRecipe.sample: GamePackRecipeMeta(
    description: 'Draw one random sample from a distribution.',
  ),
  GamePackRecipe.simulate: GamePackRecipeMeta(
    description: 'Run repeated random trials for Monte Carlo estimates.',
  ),
  GamePackRecipe.quantile: GamePackRecipeMeta(
    description: 'Compute a percentile (0–1) from a list of numbers.',
  ),
};

GamePackRecipeMeta recipeMetadata(GamePackRecipe op) =>
    gamePackRecipeMetadata[op]!;

bool acceptsRecipeInput(
  GamePackRecipe op,
  String port,
  GamePackResultInfo info,
) {
  final kind = info.type.kind;
  final numeric = GamePackType.number.accepts(info.type);
  return switch (op) {
    GamePackRecipe.scale || GamePackRecipe.compare =>
      numeric &&
          switch (port) {
            'scouted' ||
            'scouted_other' => info.grain == GamePackGrain.teamMatch,
            'official' || 'extra' => info.grain == GamePackGrain.allianceMatch,
            _ => false,
          },
    GamePackRecipe.average ||
    GamePackRecipe.sum ||
    GamePackRecipe.add ||
    GamePackRecipe.subtract ||
    GamePackRecipe.multiply ||
    GamePackRecipe.divide ||
    GamePackRecipe.less ||
    GamePackRecipe.meanOf ||
    GamePackRecipe.bernoulli => numeric,
    GamePackRecipe.rate ||
    GamePackRecipe.any ||
    GamePackRecipe.all ||
    GamePackRecipe.not => kind == GamePackTypeKind.boolean,
    GamePackRecipe.choose when port == 'condition' =>
      kind == GamePackTypeKind.boolean,
    GamePackRecipe.ballotRank || GamePackRecipe.ballotScore =>
      info.grain == GamePackGrain.allianceMatch &&
          info.type == const GamePackType.list(GamePackType.text),
    GamePackRecipe.text =>
      info.type == const GamePackType.list(GamePackType.text),
    GamePackRecipe.latestNote =>
      info.origin == GamePackResultOrigin.scouting &&
          kind == GamePackTypeKind.text,
    GamePackRecipe.flagged ||
    GamePackRecipe.countRows ||
    GamePackRecipe.empirical => kind == GamePackTypeKind.list,
    GamePackRecipe.quantile => const GamePackType.list(
      GamePackType.number,
    ).accepts(info.type),
    GamePackRecipe.sample => kind == GamePackTypeKind.distribution,
    GamePackRecipe.countLabel => kind == GamePackTypeKind.integer,
    GamePackRecipe.mostCommon =>
      numeric ||
          kind == GamePackTypeKind.text ||
          kind == GamePackTypeKind.boolean,
    _ => true,
  };
}

GamePackGrain defaultRecipeScope(
  GamePackRecipe operation,
  GamePackGrain? source,
  GamePackGrain? destination,
) {
  final allowed = recipeMetadata(operation).allowedScopes;
  if (allowed.length == 1) return allowed.single;
  if (operation.reducesRows || operation == GamePackRecipe.rows) {
    if (destination != null &&
        (source == null ||
            source.canRead(destination) ||
            source == GamePackGrain.allianceMatch &&
                destination == GamePackGrain.team)) {
      return destination;
    }
    return switch (source) {
      GamePackGrain.teamMatch => GamePackGrain.team,
      GamePackGrain.allianceMatch => GamePackGrain.match,
      GamePackGrain.match ||
      GamePackGrain.team ||
      GamePackGrain.event => GamePackGrain.event,
      _ => GamePackGrain.team,
    };
  }
  if (source != null) return source;
  return destination ?? GamePackGrain.team;
}
