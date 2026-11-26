import 'package:studio_core/core/arcade.dart';
import 'package:studio_core/core/arcade_duel.dart';
import 'package:studio_core/core/level_plan.dart';
import 'package:studio_core/core/rng.dart';

/// Renk İkilileri: ikili boncuklar düşer; aynı renkten 4 ya da daha çok
/// boncuk birleşince patlar, üsttekiler düşer ve yeni patlamalar zincir
/// kurar. Gri taşlar yanlarındaki patlamayla kırılır. Çevrimiçi düelloda
/// zincirler rakibe gri taş gönderir.
///
/// Saf Dart, sabit adımlı, tohuma göre belirlenimli benzetim (bot doğrulaması
/// ve yetkili ev sahibi eşitlemesi için).

const int kPCols = 6;
const int kPRows = 12;
const int kGray = 9;

/// Dünya yerleşimi (1000 × 1600).
const double kPCell = 106;
const double kPLeft = 30;
const double kPTop = 250;
const double kPDragStep = 92;

class PairLevel {
  final ArcadeMeta meta;
  final int colors;
  final int gravity; // bir hücre düşme süresi (tik)
  final int target; // patlatılacak boncuk (0: hedefsiz)
  final List<int> start;
  final int seed;
  const PairLevel({required this.meta, required this.colors, required this.gravity, required this.target, required this.start, required this.seed});
}

PairLevel generatePairLevel(LevelSpec spec) {
  final m = ArcadeMeta.of(spec);
  final d = spec.difficulty.clamp(1, 10);
  final r = SeededRandom(mixSeed([spec.seed, 6161]));
  final colors = d <= 2 ? 3 : (d <= 6 ? 4 : 5);
  var gravity = (44 - d * 3).clamp(12, 44);
  if (spec.has('fast')) gravity = (gravity - 8).clamp(8, 44);
  final target = m.goal ? 24 + d * 8 : 0;
  final start = List<int>.filled(kPCols * kPRows, 0);
  if (spec.has('garbage') || d >= 5) {
    final rows = (d - 3).clamp(1, 4);
    for (var y = kPRows - rows; y < kPRows; y++) {
      for (var x = 0; x < kPCols; x++) {
        if (r.nextInt(100) < 55) start[y * kPCols + x] = r.nextInt(100) < 35 ? kGray : 1 + r.nextInt(colors);
      }
    }
    // havada kalanları düşür
    _gravity(start);
  }
  return PairLevel(meta: m, colors: colors, gravity: gravity, target: target, start: start, seed: r.nextInt(1 << 30));
}

/// Sütunlarda boşlukları kapat (yerçekimi). true: bir şey düştü.
bool _gravity(List<int> g) {
  var moved = false;
  for (var x = 0; x < kPCols; x++) {
    var w = kPRows - 1;
    for (var y = kPRows - 1; y >= 0; y--) {
      final v = g[y * kPCols + x];
      if (v == 0) continue;
      if (w != y) {
        g[w * kPCols + x] = v;
        g[y * kPCols + x] = 0;
        moved = true;
      }
      w--;
    }
  }
  return moved;
}

/// 4 ve daha büyük aynı renk gruplarını ve yanlarındaki gri taşları bulur.
List<int> findPops(List<int> g) {
  final seen = List.filled(g.length, false);
  final out = <int>{};
  for (var i = 0; i < g.length; i++) {
    final c = g[i];
    if (c == 0 || c == kGray || seen[i]) continue;
    final group = [i];
    seen[i] = true;
    for (var k = 0; k < group.length; k++) {
      final j = group[k];
      final x = j % kPCols;
      for (final n in [if (x > 0) j - 1, if (x < kPCols - 1) j + 1, if (j >= kPCols) j - kPCols, if (j + kPCols < g.length) j + kPCols]) {
        if (!seen[n] && g[n] == c) {
          seen[n] = true;
          group.add(n);
        }
      }
    }
    if (group.length >= 4) out.addAll(group);
  }
  final grays = <int>{};
  for (final j in out) {
    final x = j % kPCols;
    for (final n in [if (x > 0) j - 1, if (x < kPCols - 1) j + 1, if (j >= kPCols) j - kPCols, if (j + kPCols < g.length) j + kPCols]) {
      if (g[n] == kGray) grays.add(n);
    }
  }
  return [...out, ...grays];
}

/// Uydu boncuğun göreli konumu (döndürmeye göre): yukarı, sağ, aşağı, sol.
const _dx = [0, 1, 0, -1], _dy = [-1, 0, 1, 0];

/// Bir oyuncunun tahtası.
class PairBoard {
  final PairLevel level;
  late List<int> grid;
  int a = 1, b = 1, px = 2, py = 0, rot = 0;
  int fallT = 0, lockT = 0;

  /// 0 ikili düşüyor, 1 patlama, 2 bekleme (yeni ikili öncesi)
  int phase = 2, phaseT = 0;
  int chain = 0, maxChain = 0, popped = 0, score = 0, pending = 0, queue = 0, sent = 0;
  bool dead = false;
  List<int> pops = const [];
  int lastEvent = 0;

  // dokunma
  bool _prevDown = false, _drag = false, _moved = false;
  double _sx = 0, _sy = 0;
  int _sCol = 0, _sTick = 0, _soft = 0;
  int ticks = 0;

  // bot planı
  int planRot = -1, planCol = 0, planQueue = -1, botWait = 0;

  PairBoard(this.level) {
    grid = List.of(level.start);
  }

  (int, int) pairAt(int k) {
    final r = SeededRandom(mixSeed([level.seed, k, 77]));
    return (1 + r.nextInt(level.colors), 1 + r.nextInt(level.colors));
  }

  int get sx => px + _dx[rot];
  int get sy => py + _dy[rot];

  bool free(int x, int y) => x >= 0 && x < kPCols && y < kPRows && (y < 0 || grid[y * kPCols + x] == 0);
  bool fits(int x, int y, int r) => free(x, y) && free(x + _dx[r], y + _dy[r]);

  void _spawn() {
    if (grid[2] != 0 || grid[kPCols + 2] != 0) {
      dead = true;
      lastEvent = 5;
      return;
    }
    final (ca, cb) = pairAt(queue++);
    a = ca;
    b = cb;
    px = 2;
    py = 0;
    rot = 0;
    fallT = 0;
    lockT = 0;
    phase = 0;
    chain = 0;
  }

  bool move(int dir) {
    if (phase != 0 || !fits(px + dir, py, rot)) return false;
    px += dir;
    return true;
  }

  bool rotate() {
    if (phase != 0) return false;
    final nr = (rot + 1) % 4;
    for (final kick in const [0, -1, 1]) {
      if (fits(px + kick, py, nr)) {
        px += kick;
        rot = nr;
        return true;
      }
    }
    // dar yerde ters çevir (yukarı ↔ aşağı)
    final flip = (rot + 2) % 4;
    if (fits(px, py - 1, flip)) {
      py -= 1;
      rot = flip;
      return true;
    }
    return false;
  }

  void softDrop() {
    if (phase == 0 && fits(px, py + 1, rot)) {
      py++;
      fallT = 0;
      score += 1;
    }
  }

  void hardDrop() {
    if (phase != 0) return;
    while (fits(px, py + 1, rot)) {
      py++;
      score += 1;
    }
    _lock();
  }

  void _lock() {
    for (final (x, y, c) in [(px, py, a), (sx, sy, b)]) {
      if (y >= 0) grid[y * kPCols + x] = c;
    }
    _gravity(grid);
    lastEvent = 1;
    _checkPops();
  }

  void _checkPops() {
    final p = findPops(grid);
    if (p.isEmpty) {
      phase = 2;
      phaseT = 0;
      return;
    }
    pops = p;
    phase = 1;
    phaseT = 0;
    chain++;
    if (chain > maxChain) maxChain = chain;
    final colored = p.where((i) => grid[i] != kGray).length;
    popped += colored;
    score += colored * 10 * (chain * chain);
    final send = (colored - 3) + const [0, 0, 2, 4, 8, 12, 18, 24, 30][chain.clamp(0, 8)];
    // gönderilen önce gelen taşları söndürür
    final cancel = send < pending ? send : pending;
    pending -= cancel;
    sent += send - cancel;
    lastEvent = chain >= 2 ? 3 : 2;
  }

  /// Gelen gri taşları düşür (en çok 18).
  void _dropGarbage() {
    var n = pending < 18 ? pending : 18;
    pending -= n;
    var col = (queue * 5) % kPCols;
    while (n > 0) {
      var placed = false;
      for (var k = 0; k < kPCols && n > 0; k++) {
        final x = (col + k) % kPCols;
        if (grid[x] == 0) {
          grid[x] = kGray;
          _gravity(grid);
          n--;
          placed = true;
        }
      }
      if (!placed) break;
      col++;
    }
  }

  void tick(ArcadeInput input, int gravity) {
    ticks++;
    lastEvent = 0;
    if (dead) return;
    switch (phase) {
      case 1:
        if (++phaseT >= 22) {
          for (final i in pops) {
            grid[i] = 0;
          }
          pops = const [];
          _gravity(grid);
          _checkPops();
        }
        _readInput(input);
        return;
      case 2:
        if (++phaseT >= 6) {
          if (pending > 0) _dropGarbage();
          _spawn();
        }
        _readInput(input);
        return;
    }
    _readInput(input);
    if (phase != 0) return;
    fallT++;
    if (fallT >= gravity) {
      fallT = 0;
      if (fits(px, py + 1, rot)) py++;
    }
    if (!fits(px, py + 1, rot)) {
      if (++lockT >= 24) _lock();
    } else {
      lockT = 0;
    }
  }

  void _readInput(ArcadeInput i) {
    final release = _prevDown && !i.down;
    if (i.down && !_prevDown) {
      _drag = true;
      _moved = false;
      _sx = i.x;
      _sy = i.y;
      _sCol = px;
      _sTick = ticks;
      _soft = 0;
    }
    if (i.down && _drag && i.hasPointer && _sx >= 0 && phase == 0) {
      final want = _sCol + ((i.x - _sx) / kPDragStep).round();
      if (want != px) {
        _moved = true;
        move(want > px ? 1 : -1);
      }
      if (i.y - _sy > kPCell * 1.6) {
        _moved = true;
        if (++_soft % 3 == 0) softDrop();
      }
    }
    if (release && _drag) {
      _drag = false;
      final dur = ticks - _sTick;
      if ((i.swipe == 2 || (i.y - _sy > kPCell * 2.5 && i.y >= 0)) && dur <= 24) {
        hardDrop();
      } else if (!_moved && dur <= 22) {
        rotate();
      }
    } else if (!i.down) {
      switch (i.swipe) {
        case 0:
          rotate();
        case 1:
          move(1);
        case 2:
          hardDrop();
        case 3:
          move(-1);
      }
    }
    _prevDown = i.down;
  }

  // ---- bot
  /// Bir yerleşimi kopyada dener: (puan, geçerli mi).
  int evaluate(int col, int r) {
    final x2 = col + _dx[r];
    if (x2 < 0 || x2 >= kPCols) return -1 << 30;
    final g = List.of(grid);
    int land(int x) {
      var y = -1;
      while (y + 1 < kPRows && g[(y + 1) * kPCols + x] == 0) {
        y++;
      }
      return y;
    }

    // dikey yerleşimde alttaki boncuk önce düşer (r == 2: uydu altta)
    for (final (x, c) in r == 2 ? [(x2, b), (col, a)] : [(col, a), (x2, b)]) {
      final y = land(x);
      if (y < 0) return -1 << 30;
      g[y * kPCols + x] = c;
    }
    var s = 0, ch = 0, pop = 0;
    while (true) {
      final p = findPops(g);
      if (p.isEmpty) break;
      ch++;
      pop += p.length;
      for (final i in p) {
        g[i] = 0;
      }
      _gravity(g);
    }
    s += ch * ch * 120 + pop * 10;
    // komşu aynı renk bağları
    for (var i = 0; i < g.length; i++) {
      final c = g[i];
      if (c == 0 || c == kGray) continue;
      if (i % kPCols < kPCols - 1 && g[i + 1] == c) s += 4;
      if (i + kPCols < g.length && g[i + kPCols] == c) s += 4;
    }
    for (var x = 0; x < kPCols; x++) {
      var h = 0;
      while (h < kPRows && g[(kPRows - 1 - h) * kPCols + x] != 0) {
        h++;
      }
      s -= h * h;
      if ((x == 2) && h >= kPRows - 2) s -= 5000;
    }
    return s;
  }

  /// [slowness]: eylemler arası bekleme (tik); [sloppy]: rastgele yerleşim olasılığı (%).
  ArcadeInput botInput({int slowness = 0, int sloppy = 0}) {
    if (phase != 0) return ArcadeInput.idle;
    if (planQueue != queue) {
      var best = -1 << 30;
      final rr = SeededRandom(mixSeed([level.seed, queue, 991]));
      final careless = sloppy > 0 && rr.nextInt(100) < sloppy;
      for (var r = 0; r < 4; r++) {
        for (var col = 0; col < kPCols; col++) {
          final v = evaluate(col, r);
          final score = careless ? (v < -100000 ? v : rr.nextInt(1000)) : v;
          if (score > best) {
            best = score;
            planRot = r;
            planCol = col;
          }
        }
      }
      planQueue = queue;
      botWait = slowness;
    }
    if (botWait > 0) {
      botWait--;
      return ArcadeInput.idle;
    }
    botWait = slowness ~/ 3;
    if (rot != planRot) return const ArcadeInput(swipe: 0);
    if (px < planCol) return const ArcadeInput(swipe: 1);
    if (px > planCol) return const ArcadeInput(swipe: 3);
    return const ArcadeInput(swipe: 2);
  }

  // ---- ağ
  List<double> net() => [
        for (final v in grid) v.toDouble(),
        a.toDouble(), b.toDouble(), px.toDouble(), py.toDouble(), rot.toDouble(), fallT.toDouble(), lockT.toDouble(),
        phase.toDouble(), phaseT.toDouble(), chain.toDouble(), maxChain.toDouble(), popped.toDouble(), score.toDouble(),
        pending.toDouble(), queue.toDouble(), sent.toDouble(), dead ? 1 : 0,
      ];
  static const netLen = kPCols * kPRows + 17;

  void applyNet(List<double> s, int o) {
    for (var i = 0; i < grid.length; i++) {
      grid[i] = s[o + i].round();
    }
    var k = o + grid.length;
    int n() => s[k++].round();
    a = n();
    b = n();
    px = n();
    py = n();
    rot = n();
    fallT = n();
    lockT = n();
    phase = n();
    phaseT = n();
    chain = n();
    maxChain = n();
    popped = n();
    score = n();
    pending = n();
    queue = n();
    sent = n();
    dead = n() == 1;
    pops = phase == 1 ? findPops(grid) : const [];
  }
}

/// İki tahtalı benzetim: tahta 0 oyuncu, tahta 1 rakip (yalnızca düelloda).
class PairSim extends ArcadeSim implements DuelSim {
  final PairLevel level;
  late PairBoard me, rival;
  bool duel = false;
  ArcadeInput? _rival;

  PairSim(this.level) : super(level.meta, lives: level.meta.goal ? 1 : 3) {
    me = PairBoard(level);
    rival = PairBoard(level);
  }

  int get lastEvent => me.lastEvent;

  /// Rakipli maç: kampanya, günlük, haftalık ve meydan okuma bilgisayara
  /// karşı; çevrimiçi masada gerçek rakip (koparsa yapay zekâ).
  bool get versus => duel || level.meta.goal;

  int get gravityNow {
    if (versus) {
      // Uzayan maç hızlanır (her 90 saniyede bir kademe).
      return (level.gravity - (ticks ~/ (90 * kTicksPerSecond)) * 4).clamp(6, 60);
    }
    return (level.gravity - (me.popped ~/ 40) * 3).clamp(6, 60);
  }

  int get _aiSlowness => duel ? 6 : (24 - level.meta.difficulty * 2);
  int get _aiSloppy => duel ? 5 : (55 - level.meta.difficulty * 5).clamp(5, 50);

  @override
  void update(ArcadeInput input) {
    me.tick(input, gravityNow);
    if (versus) {
      rival.tick(_rival ?? rival.botInput(slowness: _aiSlowness, sloppy: _aiSloppy), gravityNow);
      // gönderilen gri taşlar karşıya geçer
      if (me.sent > 0) {
        rival.pending += me.sent;
        me.sent = 0;
      }
      if (rival.sent > 0) {
        me.pending += rival.sent;
        rival.sent = 0;
      }
      if (rival.dead && !won) win();
    } else {
      me.sent = 0;
    }
    if (me.dead) {
      hit();
      if (!over) {
        // tepeyi boşalt, oyun sürsün (zen kipinde hep böyle)
        for (var i = 0; i < 6 * kPCols; i++) {
          me.grid[i] = 0;
        }
        me.dead = false;
        me.phase = 2;
        me.phaseT = 0;
      }
    }
    if (!versus && level.target > 0 && me.popped >= level.target) win();
  }

  @override
  bool useBooster() {
    // Renk bombası: tahtadaki en kalabalık rengi temizler.
    if (over) return false;
    final count = <int, int>{};
    for (final v in me.grid) {
      if (v > 0 && v != kGray) count[v] = (count[v] ?? 0) + 1;
    }
    if (count.isEmpty) return false;
    final c = count.entries.reduce((x, y) => x.value >= y.value ? x : y).key;
    for (var i = 0; i < me.grid.length; i++) {
      if (me.grid[i] == c) me.grid[i] = 0;
    }
    me.popped += count[c]!;
    _gravity(me.grid);
    return true;
  }

  @override
  void onLifeLost() {}

  /// Rakibin tahtasının doluluğu (rakipli maçta hedef: onu tepeye ulaştırmak).
  double get rivalFill => rival.grid.where((v) => v != 0).length / (kPCols * kPRows);

  @override
  double get progress => versus ? rivalFill.clamp(0, 1).toDouble() : (level.target == 0 ? 0 : (me.popped / level.target).clamp(0, 1).toDouble());

  @override
  String get goalText => versus || level.target == 0 ? '${me.popped}' : '${me.popped}/${level.target}';

  @override
  Map<String, int> get stats => {'blobs_popped': me.popped, 'best_chain': me.maxChain, if (duel && won) 'matches_won': 1};

  @override
  int get stars => lifeStars(this, 3);

  // ---- DuelSim
  @override
  void enableDuel() {
    duel = true;
    lives = 1;
  }

  @override
  set rivalInput(ArcadeInput? input) => _rival = input;

  @override
  int get duelWinner => !duel ? -1 : (won ? 0 : (dead ? 1 : -1));

  @override
  List<double> netState() => [ticks.toDouble(), score.toDouble(), won ? 1 : 0, dead ? 1 : 0, ...me.net(), ...rival.net()];

  @override
  void applyNetState(List<double> s) {
    if (s.length < 4 + 2 * PairBoard.netLen) return;
    ticks = s[0].round();
    score = s[1].round();
    me.applyNet(s, 4);
    rival.applyNet(s, 4 + PairBoard.netLen);
    if (s[2] > 0.5 && !won) win();
    if (s[3] > 0.5 && !dead) {
      lives = 1;
      shield = 0;
      hit();
    }
  }

  @override
  List<double> lerpNet(List<double> a, List<double> b, double f) => b;

  @override
  void mirrorView() {
    final t = me;
    me = rival;
    rival = t;
  }
}

/// Doğrulama ve gösterim botu.
ArcadeInput pairBot(ArcadeSim s) => (s as PairSim).me.botInput();
