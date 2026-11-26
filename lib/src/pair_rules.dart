import 'package:studio_core/core/arcade.dart';
import 'package:studio_core/core/level_plan.dart';
import 'package:studio_core/core/missions.dart';
import 'package:studio_core/core/stats.dart';

import 'pair_engine.dart';

const renkIkilileriId = 'oyun-renk-ikilileri';

class PairRules extends ArcadeRules<PairLevel> {
  @override
  String get gameId => renkIkilileriId;

  @override
  List<String> get optionalMechanics => const ['garbage', 'fast'];

  /// İki kişilik: "Bilgisayara karşı" ve "Çevrimiçi masa" (gerçek zamanlı düello).
  @override
  int get localPlayers => 2;

  @override
  List<GameStat> get gameStats => const [
        GameStat('blobs_popped', 'Patlatılan boncuk', 'Beads popped', scale: 400),
        GameStat('best_chain', 'En uzun zincir', 'Longest chain', scale: 6),
        GameStat('matches_won', 'Kazanılan maç', 'Matches won', scale: 30),
      ];

  @override
  List<MissionTemplate> get missionTemplates => const [
        MissionTemplate('blobs_popped', 'blobs_popped', [60, 200, 500]),
        MissionTemplate('best_chain', 'best_chain', [2, 3, 5]),
        MissionTemplate('matches_won', 'matches_won', [3, 8, 20], coinReward: 80),
      ];

  @override
  PairLevel generate(LevelSpec spec) => generatePairLevel(spec);

  @override
  ArcadeMeta metaOf(PairLevel l) => l.meta;

  @override
  ArcadeSim createSim(PairLevel l) => PairSim(l);

  @override
  ArcadeInput bot(ArcadeSim sim) => pairBot(sim);

  @override
  String? check(PairLevel l) {
    for (var i = 0; i < 3 * kPCols; i++) {
      if (l.start[i] != 0) return 'spawn area blocked';
    }
    return null;
  }
}
