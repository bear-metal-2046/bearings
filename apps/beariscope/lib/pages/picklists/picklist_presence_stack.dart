import 'package:beariscope/pages/picklists/picklist_presence.dart';
import 'package:material_ui/material_ui.dart';

class PicklistPresenceStack extends StatelessWidget {
  final PicklistPresence presence;
  const PicklistPresenceStack({super.key, required this.presence});

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<List<Map<String, dynamic>>>(
        valueListenable: presence.peers,
        builder: (context, peers, _) {
          if (peers.isEmpty) return const SizedBox.shrink();
          final visible = peers.take(4).toList();
          final count = visible.length + (peers.length > 4 ? 1 : 0);
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Semantics(
              button: true,
              label: 'Show ${peers.length} people online',
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => _showPeerList(context, peers),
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
                                  ? _peerTooltipName(visible[i])
                                  : '${peers.length - 4} more online',
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .surface,
                                    width: 2,
                                  ),
                                ),
                                child: CircleAvatar(
                                  backgroundImage:
                                      i < visible.length &&
                                          (visible[i]['avatarUrl'] as String?)
                                                  ?.isNotEmpty ==
                                              true
                                      ? NetworkImage(
                                          visible[i]['avatarUrl'] as String,
                                        )
                                      : null,
                                  onBackgroundImageError:
                                      i < visible.length &&
                                          (visible[i]['avatarUrl'] as String?)
                                                  ?.isNotEmpty ==
                                              true
                                      ? (_, _) {}
                                      : null,
                                  child: i >= visible.length
                                      ? Text(
                                          '+${peers.length - 4}',
                                          style: const TextStyle(fontSize: 10),
                                        )
                                      : (visible[i]['avatarUrl'] as String?)
                                                ?.isNotEmpty ==
                                            true
                                      ? null
                                      : Text(_peerInitial(visible[i])),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
}

String _peerTooltipName(Map<String, dynamic> peer) {
  final name = peer['name']?.toString().trim();
  return name?.isNotEmpty == true ? name! : 'Teammate';
}

String _peerInitial(Map<String, dynamic> peer) {
  final name = peer['name']?.toString().trim();
  return name?.isNotEmpty == true ? name!.characters.first.toUpperCase() : '?';
}

void _showPeerList(BuildContext context, List<Map<String, dynamic>> peers) {
  showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('People online'),
      content: SizedBox(
        width: double.maxFinite,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.6,
          ),
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: peers.length,
            separatorBuilder: (context, index) => const SizedBox(height: 4),
            itemBuilder: (context, index) {
              final peer = peers[index];
              final avatarUrl = peer['avatarUrl'] as String?;
              final hasAvatar = avatarUrl?.isNotEmpty == true;
              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundImage: hasAvatar
                        ? NetworkImage(avatarUrl!)
                        : null,
                    onBackgroundImageError: hasAvatar ? (_, _) {} : null,
                    child: hasAvatar ? null : Text(_peerInitial(peer)),
                  ),
                  title: Text(_peerTooltipName(peer)),
                ),
              );
            },
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}
