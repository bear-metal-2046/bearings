import 'package:core/core.dart' show CompetitionMatch, CompetitionAlliance;
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

class MatchCard extends StatelessWidget {
  final CompetitionMatch match;
  final List<String> highlightTeams;

  const MatchCard({
    super.key,
    required this.match,
    required this.highlightTeams,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mKey = match.id;
    final rawRed = match.red?.score;
    final rawBlue = match.blue?.score;
    final hasScores =
        rawRed != null && rawBlue != null && rawRed >= 0 && rawBlue >= 0;

    final matchNum = match.matchNumber;
    final setNum = match.setNumber;
    final compLevel = match.level;

    final type = switch (compLevel) {
      'qm' => 'Qualification Match $matchNum',
      'sf' => 'Semifinal Match $setNum',
      'f' => 'Final Match $matchNum',
      _ => compLevel.toUpperCase(),
    };

    List<String> teamNumbers(CompetitionAlliance? alliance) => [
      for (final team in alliance?.teams ?? []) team.id.replaceFirst('frc', ''),
    ];
    final redTeams = teamNumbers(match.red);
    final blueTeams = teamNumbers(match.blue);

    return Align(
      alignment: Alignment.topCenter,
      child: SizedBox(
        width: MediaQuery.of(context).size.width > 700 ? 600 : double.infinity,
        child: Card(
          elevation: 0,
          margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: mKey.isNotEmpty
                ? () => context.push('/schedule/$mKey')
                : null,
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    type,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),

                  Divider(height: 24, thickness: 1, color: theme.dividerColor),

                  _buildAllianceRow(
                    context,
                    'Blue Alliance',
                    blueTeams,
                    Colors.blue.shade700,
                  ),

                  Divider(height: 24, thickness: 1, color: theme.dividerColor),

                  _buildAllianceRow(
                    context,
                    'Red Alliance',
                    redTeams,
                    Colors.red.shade700,
                  ),

                  Divider(height: 24, thickness: 1, color: theme.dividerColor),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Score',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                      hasScores
                          ? RichText(
                              text: TextSpan(
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: theme.colorScheme.onSurface,
                                ),
                                children: [
                                  TextSpan(
                                    text: '$rawRed',
                                    style: TextStyle(
                                      color: Colors.red.shade700,
                                    ),
                                  ),
                                  TextSpan(
                                    text: ' – ',
                                    style: TextStyle(
                                      color: theme.colorScheme.onSurface,
                                    ),
                                  ),
                                  TextSpan(
                                    text: '$rawBlue',
                                    style: TextStyle(
                                      color: Colors.blue.shade700,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : Text(
                              '—',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAllianceRow(
    BuildContext context,
    String label,
    List<String> teams,
    Color allianceColor,
  ) {
    final onSurface = Theme.of(context).colorScheme.onSurface;

    final normalStyle = TextStyle(color: onSurface, fontSize: 15);
    final highlightStyle = TextStyle(
      color: allianceColor,
      fontSize: 15,
      fontWeight: FontWeight.bold,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: RichText(
        text: TextSpan(
          style: normalStyle,
          children: [
            TextSpan(
              text: '$label: ',
              style: TextStyle(
                color: allianceColor,
                fontSize: 15,
                fontWeight: FontWeight.bold,
              ),
            ),
            ...teams.asMap().entries.map((entry) {
              final team = entry.value;
              final isLast = entry.key == teams.length - 1;
              final isHighlighted =
                  highlightTeams.contains(team) ||
                  highlightTeams.contains('frc$team');

              return TextSpan(
                text: '$team${isLast ? '' : ', '}',
                style: isHighlighted ? highlightStyle : normalStyle,
              );
            }),
          ],
        ),
      ),
    );
  }
}
