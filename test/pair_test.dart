import 'package:flutter_test/flutter_test.dart';
import 'package:oyun_renk_ikilileri/oyun_renk_ikilileri.dart';
import 'package:studio_core/core/arcade.dart';
import 'package:studio_core/core/level_plan.dart';

void main() {
  final rules = PairRules();
  final planner = LevelPlanner(gameId: rules.gameId, optionalMechanics: rules.optionalMechanics);

  test('33 dilde ad, slogan ve anlatım', () {
    expect(renkIkilileriConfig.title.length, 33);
    expect(renkIkilileriConfig.tagline.length, 33);
    for (final s in renkIkilileriConfig.tutorial) {
      expect(s.text.length, 33);
    }
    expect(rules.levelCount, 100000);
    expect(rules.localPlayers, 2);
  });

  test('dört aynı renk ve yanındaki gri taş patlar, zincir sayılır', () {
    final g = List<int>.filled(kPCols * kPRows, 0);
    final b = (kPRows - 1) * kPCols;
    g[b] = 1;
    g[b + 1] = 1;
    g[b + 2] = 1;
    g[b - kPCols] = 1;
    g[b + 3] = kGray;
    final p = findPops(g);
    expect(p.length, 5);
    expect(p.contains(b + 3), isTrue);
  });

  test('kampanya bölümleri bot tarafından kazanılır (bilgisayara karşı)', () {
    for (final lv in [1, 15, 77, 260, 999, 4321, 25000, 49999, 99999]) {
      final g = rules.build(planner.spec(lv));
      expect(g.validation.ok, isTrue, reason: 'bölüm $lv ${g.validation.reason}');
      final s = PairSim(g.puzzle);
      expect(s.versus, isTrue);
      final r = runBot(s, rules.bot, rules.maxTicks(g.puzzle));
      expect(r.won, isTrue, reason: 'bölüm $lv');
    }
  });

  test('her kip doğrulanır; sonsuz kip tek tahta', () {
    for (final m in rules.modes) {
      final g = rules.build(planner.spec(31, mode: m));
      expect(g.puzzle.meta.mode, m);
    }
    final e = PairSim(rules.build(planner.spec(4, mode: GameModeId.endless)).puzzle);
    expect(e.versus, isFalse);
  });

  test('düello: ağ durumu aynen aktarılır, aynalama tahtaları değiştirir', () {
    final spec = planner.spec(5).copyWith(mode: GameModeId.online);
    final a = PairSim(rules.build(spec).puzzle)..enableDuel();
    for (var t = 0; t < 900 && !a.over; t++) {
      a.tick(rules.bot(a));
    }
    final st = a.netState();
    final b = PairSim(rules.build(spec).puzzle)..enableDuel();
    b.applyNetState(st);
    expect(b.netState().toString(), st.toString());
    final myPop = b.me.popped, rivalPop = b.rival.popped;
    b.mirrorView();
    expect(b.me.popped, rivalPop);
    expect(b.rival.popped, myPop);
  });

  test('dokunma: kısa dokunuş döndürür, sürükleme kaydırır', () {
    final s = PairSim(rules.build(planner.spec(2)).puzzle);
    while (s.me.phase != 0 && s.ticks < 60) {
      s.tick(ArcadeInput.idle);
    }
    final r0 = s.me.rot;
    s.tick(const ArcadeInput(down: true, x: 300, y: 600));
    s.tick(const ArcadeInput(down: false, x: 300, y: 600));
    expect(s.me.rot, (r0 + 1) % 4);
    final x0 = s.me.px;
    s.tick(const ArcadeInput(down: true, x: 300, y: 600));
    s.tick(const ArcadeInput(down: true, x: 300 - kPDragStep, y: 600));
    s.tick(const ArcadeInput(down: false, x: 300 - kPDragStep, y: 600));
    expect(s.me.px, x0 - 1);
  });
}
