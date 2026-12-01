import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'connectivity_provider.g.dart';

const _primaryHoneycombUrl = String.fromEnvironment(
  'HONEYCOMB_URL',
  defaultValue: 'https://bearings-honeycomb.westus2.cloudapp.azure.com',
);

String _apiUrl(String url) {
  final base = url.trim().replaceFirst(RegExp(r'/+$'), '');
  return base.endsWith('/api') ? base : '$base/api';
}

bool isValidCustomHoneycombUrl(String raw) {
  final parsed = Uri.tryParse(raw.trim());
  if (parsed == null || parsed.host.isEmpty) return false;
  if (parsed.scheme == 'https') return true;
  if (parsed.scheme == 'http') {
    final host = parsed.host.toLowerCase();
    return host == 'localhost' || host == '127.0.0.1' || host == '::1';
  }
  return false;
}

enum HoneycombEndpointMode { azure, custom }

class HoneycombEndpointSelection {
  final HoneycombEndpointMode mode;
  final String? customUrl;

  const HoneycombEndpointSelection({required this.mode, this.customUrl});

  const HoneycombEndpointSelection.azure()
    : mode = HoneycombEndpointMode.azure,
      customUrl = null;

  String get baseUrl {
    switch (mode) {
      case HoneycombEndpointMode.azure:
        return _apiUrl(_primaryHoneycombUrl);
      case HoneycombEndpointMode.custom:
        final url = customUrl?.trim();
        if (url == null || url.isEmpty || !isValidCustomHoneycombUrl(url)) {
          return _apiUrl(_primaryHoneycombUrl);
        }
        return _apiUrl(url);
    }
  }
}

const _endpointModeKey = 'honeycomb_endpoint_mode';
const _endpointCustomUrlKey = 'honeycomb_endpoint_custom_url';

@Riverpod(keepAlive: true)
class HoneycombEndpointPreference extends _$HoneycombEndpointPreference {
  @override
  HoneycombEndpointSelection build() =>
      const HoneycombEndpointSelection.azure();

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    final modeName = prefs.getString(_endpointModeKey);
    final mode = HoneycombEndpointMode.values
        .cast<HoneycombEndpointMode?>()
        .firstWhere((entry) => entry?.name == modeName, orElse: () => null);

    if (mode != null) {
      state = HoneycombEndpointSelection(
        mode: mode,
        customUrl: prefs.getString(_endpointCustomUrlKey),
      );
    }
  }

  Future<void> setSelection(
    HoneycombEndpointMode mode, {
    String? customUrl,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_endpointModeKey, mode.name);

    final trimmed = customUrl?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      await prefs.setString(_endpointCustomUrlKey, trimmed);
    } else {
      await prefs.remove(_endpointCustomUrlKey);
    }

    state = HoneycombEndpointSelection(mode: mode, customUrl: trimmed);
  }

  Future<void> setAzure() => setSelection(HoneycombEndpointMode.azure);

  Future<void> setCustomUrl(String? value) =>
      setSelection(HoneycombEndpointMode.custom, customUrl: value);
}
