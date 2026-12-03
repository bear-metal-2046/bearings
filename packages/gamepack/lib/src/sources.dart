class GamePackScope {
  const GamePackScope({
    required this.event,
    this.match,
    this.team,
    this.alliance,
    this.station,
  });

  final String event;
  final String? match;
  final String? team;
  final String? alliance;
  final int? station;
}
