import 'dart:async';

import 'package:grove/grove.dart';
import 'package:material_ui/material_ui.dart';

class GrovePresence {
  GrovePresence(Stream<List<GrovePresencePeer>> stream) {
    _subscription = stream.listen(
      (value) => peers.value = List.unmodifiable(value),
      onError: (Object _) => peers.value = const [],
      onDone: () => peers.value = const [],
    );
  }

  final peers = ValueNotifier<List<GrovePresencePeer>>(const []);
  late final StreamSubscription<List<GrovePresencePeer>> _subscription;

  void dispose() {
    unawaited(_subscription.cancel());
    peers.dispose();
  }
}

class GrovePresenceStack extends StatelessWidget {
  const GrovePresenceStack({super.key, required this.presence});

  final GrovePresence presence;

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<List<GrovePresencePeer>>(
        valueListenable: presence.peers,
        builder: (context, peers, _) {
          if (peers.isEmpty) return const SizedBox.shrink();
          final visible = peers.take(4).toList();
          final count = visible.length + (peers.length > 4 ? 1 : 0);
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: SizedBox(
              width: 32 + (count - 1) * 24,
              height: 36,
              child: Stack(
                children: [
                  for (var i = 0; i < count; i++)
                    Positioned(
                      left: i * 24,
                      top: 2,
                      child: Tooltip(
                        message: i < visible.length
                            ? (visible[i].name?.trim().isNotEmpty == true
                                  ? visible[i].name!
                                  : 'Teammate')
                            : '${peers.length - 4} more online',
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Theme.of(context).colorScheme.surface,
                              width: 2,
                            ),
                          ),
                          child: _PeerAvatar(
                            peer: i < visible.length ? visible[i] : null,
                            overflow: peers.length - 4,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      );
}

class _PeerAvatar extends StatelessWidget {
  const _PeerAvatar({required this.peer, required this.overflow});

  final GrovePresencePeer? peer;
  final int overflow;

  @override
  Widget build(BuildContext context) {
    final current = peer;
    if (current == null) {
      return CircleAvatar(
        child: Text('+$overflow', style: const TextStyle(fontSize: 10)),
      );
    }
    final avatarUrl = current.avatarUrl;
    final hasAvatar = avatarUrl != null && avatarUrl.isNotEmpty;
    final initial = current.name?.trim().isNotEmpty == true
        ? current.name!.trim().characters.first.toUpperCase()
        : '?';
    return CircleAvatar(
      backgroundImage: hasAvatar ? NetworkImage(avatarUrl) : null,
      onBackgroundImageError: hasAvatar ? (_, _) {} : null,
      child: hasAvatar ? null : Text(initial),
    );
  }
}
