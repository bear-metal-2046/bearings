import 'package:beariscope/providers/shared_preferences_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const double kDefaultIncorrectDataThreshold = 0.25;
const double kMinIncorrectDataThreshold = 0.05;
const double kMaxIncorrectDataThreshold = 0.50;
const _thresholdPrefsKey = 'scout_audit_incorrect_threshold';

final scoutAuditIncorrectThresholdProvider =
    NotifierProvider<ScoutAuditThresholdNotifier, double>(
      ScoutAuditThresholdNotifier.new,
    );

class ScoutAuditThresholdNotifier extends Notifier<double> {
  @override
  double build() {
    try {
      final prefs = ref.watch(sharedPreferencesProvider);
      final stored = prefs.getDouble(_thresholdPrefsKey);
      if (stored == null) return kDefaultIncorrectDataThreshold;
      return stored
          .clamp(kMinIncorrectDataThreshold, kMaxIncorrectDataThreshold)
          .toDouble();
    } on UnimplementedError {
      return kDefaultIncorrectDataThreshold;
    }
  }

  Future<void> setThreshold(double value) async {
    final clamped = value
        .clamp(kMinIncorrectDataThreshold, kMaxIncorrectDataThreshold)
        .toDouble();
    state = clamped;
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setDouble(_thresholdPrefsKey, clamped);
    } on UnimplementedError {
      // Tests that do not override sharedPreferencesProvider keep in-memory state.
    }
  }
}
