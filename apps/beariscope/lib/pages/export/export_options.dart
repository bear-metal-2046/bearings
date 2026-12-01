/// Deviation thresholds (0.0–1.0) for accuracy cell highlighting in exports.
class ColorThresholds {
  const ColorThresholds({
    this.good = 0.10,
    this.warning = 0.20,
    this.bad = 0.30,
  });

  static const defaults = ColorThresholds();

  final double good;
  final double warning;
  final double bad;

  ColorThresholds copyWith({double? good, double? warning, double? bad}) =>
      ColorThresholds(
        good: good ?? this.good,
        warning: warning ?? this.warning,
        bad: bad ?? this.bad,
      );
}

/// Thresholds for applying auto-correction scaling during export.
class CorrectionThresholds {
  const CorrectionThresholds({this.minDeviation = 0.05, this.maxScalar = 2.0});

  static const defaults = CorrectionThresholds();

  /// Minimum relative deviation (0.0–1.0) before scaling is applied.
  final double minDeviation;

  /// Maximum scalar multiplier allowed (clamped symmetrically with `1 / maxScalar`).
  final double maxScalar;

  CorrectionThresholds copyWith({double? minDeviation, double? maxScalar}) =>
      CorrectionThresholds(
        minDeviation: minDeviation ?? this.minDeviation,
        maxScalar: maxScalar ?? this.maxScalar,
      );
}
