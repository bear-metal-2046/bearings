import 'package:beariscope/pages/flash_cards/study/flash_card_color.dart';
import 'package:beariscope/pages/team_lookup/team_model.dart';
import 'package:core/core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Team.fromCompetition maps FRC colors for flashcards', () {
    const competitionTeam = CompetitionTeam(
      id: 'frc2046',
      number: 2046,
      nickname: 'Bear Metal',
      location: CompetitionLocation(),
      colors: CompetitionTeamColors(
        primaryHex: '#161c21',
        secondaryHex: '#fff120',
        verified: true,
      ),
    );

    final team = Team.fromCompetition(competitionTeam);
    expect(team.colors, isNotNull);
    expect(team.colors!.primaryArgb, 0xff161c21);
    expect(team.colors!.secondaryArgb, 0xfffff120);

    // Should pick the livelier yellow rather than near-black.
    final cardColor = flashCardColor(team.colors!);
    expect(cardColor.r, greaterThan(0.5));
    expect(cardColor.g, greaterThan(0.5));
  });
}
