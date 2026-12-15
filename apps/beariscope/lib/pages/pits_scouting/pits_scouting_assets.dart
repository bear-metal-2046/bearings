import 'package:material_ui/material_ui.dart';
import 'package:ui/widgets/bearings_card.dart';
import 'package:linear_progress_bar/linear_progress_bar.dart';

class PitsScoutingTeamCard extends StatelessWidget {
  final String teamName;
  final int teamNumber;
  final bool scouted;
  final bool statusKnown;
  final String? scouterName;
  final VoidCallback? onTap;

  const PitsScoutingTeamCard({
    super.key,
    required this.teamName,
    required this.teamNumber,
    required this.scouted,
    required this.statusKnown,
    this.scouterName,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final statusColor = !statusKnown
        ? Theme.of(context).colorScheme.onSurfaceVariant
        : scouted
        ? Colors.green
        : Colors.red;

    return BearingsCard(
      title: teamName,
      subtitle: '$teamNumber',
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            !statusKnown
                ? 'Scouting status unavailable'
                : scouted
                ? 'Scouted'
                : 'Not Scouted',
            style: TextStyle(color: statusColor, fontWeight: FontWeight.bold),
          ),
          if (scouterName != null)
            Text(
              'by $scouterName',
              style: TextStyle(color: statusColor, fontSize: 12),
            ),
        ],
      ),
      onTap: onTap,
    );
  }
}

// Progress bar that appears at the top of the Pits Scouting page
class PitsProgressBar extends StatefulWidget {
  final int _numberOfTeams;
  final int _currentScoutedTeams;

  const PitsProgressBar({
    super.key,
    required this._numberOfTeams,
    required this._currentScoutedTeams,
  });

  @override
  State<PitsProgressBar> createState() => PitsProgressBarState();
}

class PitsProgressBarState extends State<PitsProgressBar> {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsetsGeometry.all(4),
      child: TitledProgressBar(
        progressColor: Theme.of(context).colorScheme.primary,
        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
        // Prevents the maxSteps parameter from being 0 or less
        maxSteps: widget._numberOfTeams <= 0 ? 1 : widget._numberOfTeams,
        currentStep: widget._currentScoutedTeams,
        labelType: LabelType.percentage,
        labelColor: Theme.of(context).colorScheme.onPrimary,
        labelFontWeight: FontWeight.bold,
        // Rounded border
        borderRadius: BorderRadiusGeometry.all(Radius.circular(14)),
        minHeight: 24,
        percentageDecimals: 2,
      ),
    );
  }
}
