// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'current_event_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(CurrentEvent)
final currentEventProvider = CurrentEventProvider._();

final class CurrentEventProvider
    extends $NotifierProvider<CurrentEvent, String> {
  CurrentEventProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'currentEventProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$currentEventHash();

  @$internal
  @override
  CurrentEvent create() => CurrentEvent();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String>(value),
    );
  }
}

String _$currentEventHash() => r'fde44ad922fc767075d04b81dddc4c06d2ea01c2';

abstract class _$CurrentEvent extends $Notifier<String> {
  String build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<String, String>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String, String>,
              String,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
