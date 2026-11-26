import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:studio_core/app/arcade_duel_stage.dart';
import 'package:studio_core/app/arcade_stage.dart';
import 'package:studio_core/app/game_api.dart';
import 'package:studio_core/app/play_kit.dart';
import 'package:studio_core/app/services/audio.dart';
import 'package:studio_core/core/arcade.dart';
import 'package:studio_core/core/game_rules.dart';
import 'package:studio_core/core/strings.dart';

import 'pair_engine.dart';

const _marks = ['', '●', '▲', '■', '◆', '★', '✚'];
const _grayCol = Color(0xFF8B93A1);

void _bead(Canvas c, Offset o, double r, Color col, {double alpha = 1, String mark = '', bool gray = false}) {
  c.drawCircle(o + Offset(0, r * 0.12), r, Paint()..color = Colors.black.withValues(alpha: 0.25 * alpha));
  c.drawCircle(o, r, Paint()..color = col.withValues(alpha: alpha));
  if (gray) {
    final crack = Paint()
      ..color = Colors.black.withValues(alpha: 0.3 * alpha)
      ..strokeWidth = r * 0.1
      ..style = PaintingStyle.stroke;
    c.drawLine(o + Offset(-r * 0.4, -r * 0.2), o + Offset(r * 0.1, r * 0.1), crack);
    c.drawLine(o + Offset(r * 0.1, r * 0.1), o + Offset(r * 0.35, -r * 0.35), crack);
    return;
  }
  c.drawCircle(o - Offset(r * 0.32, r * 0.34), r * 0.3, Paint()..color = Colors.white.withValues(alpha: 0.45 * alpha));
  if (mark.isNotEmpty) paintText(c, mark, o + Offset(0, r * 0.08), r * 0.75, Colors.black.withValues(alpha: 0.45 * alpha));
}

void _board(Canvas c, PairBoard b, Offset origin, double cell, ArcadePalette p, double t, {bool live = true, int gravity = 30}) {
  final rect = Rect.fromLTWH(origin.dx, origin.dy, kPCols * cell, kPRows * cell);
  c.drawRRect(RRect.fromRectAndRadius(rect.inflate(cell * 0.12), Radius.circular(cell * 0.3)), Paint()..color = Colors.black.withValues(alpha: 0.34));
  // spawn sütunu işareti
  c.drawRect(Rect.fromLTWH(origin.dx + 2 * cell, origin.dy, cell, cell), Paint()..color = const Color(0x22FF5252));
  Color col(int v) => v == kGray ? _grayCol : p.piece(v - 1);
  Offset at(int i) => origin + Offset((i % kPCols + 0.5) * cell, (i ~/ kPCols + 0.5) * cell);
  final popping = b.phase == 1 ? b.pops.toSet() : const <int>{};
  final blink = popping.isEmpty ? 1.0 : (0.45 + 0.55 * (math.sin(b.phaseT * 0.9)).abs());
  // aynı renk bağları
  for (var i = 0; i < b.grid.length; i++) {
    final v = b.grid[i];
    if (v == 0 || v == kGray) continue;
    final a = popping.contains(i) ? blink : 1.0;
    final bridge = Paint()..color = col(v).withValues(alpha: a);
    if (i % kPCols < kPCols - 1 && b.grid[i + 1] == v) {
      c.drawRect(Rect.fromCenter(center: (at(i) + at(i + 1)) / 2, width: cell, height: cell * 0.5), bridge);
    }
    if (i + kPCols < b.grid.length && b.grid[i + kPCols] == v) {
      c.drawRect(Rect.fromCenter(center: (at(i) + at(i + kPCols)) / 2, width: cell * 0.5, height: cell), bridge);
    }
  }
  for (var i = 0; i < b.grid.length; i++) {
    final v = b.grid[i];
    if (v == 0) continue;
    final pop = popping.contains(i);
    _bead(c, at(i), cell * (pop ? 0.46 : 0.43), col(v),
        alpha: pop ? blink : 1, gray: v == kGray, mark: p.colorBlind && v != kGray ? _marks[v.clamp(0, _marks.length - 1)] : '');
  }
  if (b.phase == 0 && !b.dead) {
    final canFall = b.fits(b.px, b.py + 1, b.rot);
    final f = live && canFall ? (b.fallT / gravity).clamp(0.0, 1.0) : 0.0;
    for (final (x, y, v) in [(b.px, b.py, b.a), (b.sx, b.sy, b.b)]) {
      if (y < 0) continue;
      final o = origin + Offset((x + 0.5) * cell, (y + 0.5 + f) * cell);
      _bead(c, o, cell * 0.43, col(v), mark: p.colorBlind ? _marks[v.clamp(0, _marks.length - 1)] : '');
    }
    // iniş gölgesi
    if (live) {
      var gy = b.py;
      while (b.fits(b.px, gy + 1, b.rot)) {
        gy++;
      }
      for (final (x, y) in [(b.px, gy), (b.sx, gy + (b.sy - b.py))]) {
        if (y < 0) continue;
        c.drawCircle(origin + Offset((x + 0.5) * cell, (y + 0.5) * cell), cell * 0.4,
            Paint()
              ..color = Colors.white.withValues(alpha: 0.25)
              ..style = PaintingStyle.stroke
              ..strokeWidth = cell * 0.06);
      }
    }
  }
  // gelen gri taşlar
  if (b.pending > 0) {
    final n = math.min(b.pending, 12);
    for (var k = 0; k < n; k++) {
      c.drawCircle(origin + Offset(cell * 0.3 + k * cell * 0.48, -cell * 0.35), cell * 0.2, Paint()..color = _grayCol);
    }
    if (b.pending > 12) paintText(c, '+${b.pending - 12}', origin + Offset(cell * 6.1, -cell * 0.35), cell * 0.3, Colors.white70);
  }
}

void paintPairs(Canvas c, ArcadeSim sim, ArcadePalette p, double t) {
  final s = sim as PairSim;
  _board(c, s.me, const Offset(kPLeft, kPTop), kPCell, p, t, gravity: s.gravityNow);
  // sıradaki ikililer
  const px = kPLeft + kPCols * kPCell + 28;
  final panel = Paint()..color = Colors.black.withValues(alpha: 0.25);
  c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(px, kPTop, 1000 - px - 14, 330), const Radius.circular(22)), panel);
  paintText(c, '▼', const Offset(px + (1000 - px - 14) / 2, kPTop + 32), 28, Colors.white70);
  for (var k = 0; k < 2; k++) {
    final (a, b) = s.me.pairAt(s.me.queue + k);
    final cx = px + (1000 - px - 14) / 2;
    final y = kPTop + 110 + k * 120.0;
    final r = k == 0 ? 34.0 : 26.0;
    _bead(c, Offset(cx, y + r), r, p.piece(b - 1), mark: p.colorBlind ? _marks[b] : '');
    _bead(c, Offset(cx, y - r), r, p.piece(a - 1), mark: p.colorBlind ? _marks[a] : '');
  }
  // zincir
  if (s.me.chain >= 2 && s.me.phase == 1) {
    paintText(c, '${s.me.chain}×', const Offset(kPLeft + kPCols * kPCell / 2, kPTop + 260), 110, const Color(0xFFFFCA3A));
  }
  if (s.versus) {
    const cell = 44.0;
    const o = Offset(px + 8, kPTop + 420);
    _board(c, s.rival, o, cell, p, t, live: false);
    paintText(c, '★ ${s.rival.popped}', o + const Offset(cell * 3, kPRows * cell + 30), 30, Colors.white70);
  }
  paintText(c, '★ ${s.me.popped}', const Offset(kPLeft + kPCols * kPCell / 2, kPTop - 70), 40, Colors.white);
}

Sfx? pairSound(ArcadeSim sim) => switch ((sim as PairSim).lastEvent) {
      1 => Sfx.place,
      2 => Sfx.clear,
      3 => Sfx.combo,
      5 => Sfx.lose,
      _ => null,
    };

const _booster = [
  'Renk bombası', 'Color bomb', 'Farbbombe', 'Bomba de color', 'Bombe de couleur', 'قنبلة لون', 'بمب رنگ', 'פצצת צבע', 'رنگ بم',
  'Цветовая бомба', 'Кольорова бомба', 'Bomba kolorów', 'Barevná bomba', 'Bombă de culoare', 'Színbomba', 'Βόμβα χρώματος',
  'Bomba di colore', 'Bomba de cor', 'Kleurbom', 'Färgbomb', 'Farvebombe', 'Fargebombe', 'Väripommi', 'カラーボム', '컬러 폭탄',
  '颜色炸弹', 'रंग बम', 'রঙ বোমা', 'Bom warna', 'Bom warna', 'ระเบิดสี', 'Bom màu', 'Bomba ng kulay',
];

const _howTo = [
  'Sürükle: kaydır · Dokun: döndür · Aşağı fırlat: bırak · 4 aynı renk patlar',
  'Drag: move · Tap: rotate · Flick down: drop · 4 of a colour pop',
  'Ziehen: bewegen · Tippen: drehen · Nach unten: fallen · 4 gleiche platzen',
  'Arrastra: mover · Toca: girar · Abajo: soltar · 4 iguales explotan',
  'Glisser : déplacer · Toucher : tourner · Vers le bas : lâcher · 4 identiques éclatent',
  'اسحب: تحريك · المس: تدوير · لأسفل: إسقاط · 4 من لون واحد تنفجر',
  'کشیدن: جابه‌جایی · لمس: چرخش · پایین: انداختن · ۴ هم‌رنگ می‌ترکند',
  'גרירה: הזזה · הקשה: סיבוב · למטה: הפלה · 4 באותו צבע מתפוצצים',
  'گھسیٹیں: سرکائیں · چھوئیں: گھمائیں · نیچے: گرائیں · ایک رنگ کے 4 پھٹتے ہیں',
  'Тяни: сдвиг · Касание: поворот · Вниз: сброс · 4 одного цвета лопаются',
  'Тягни: зсув · Дотик: поворот · Вниз: скинути · 4 одного кольору лускають',
  'Przeciągnij: ruch · Dotknij: obrót · W dół: upuść · 4 w kolorze pękają',
  'Táhni: posun · Klepni: otočit · Dolů: pustit · 4 stejné barvy prasknou',
  'Trage: mută · Atinge: rotește · Jos: lasă · 4 de aceeași culoare se sparg',
  'Húzás: mozgatás · Koppintás: forgatás · Le: ejtés · 4 egyszínű kipukkan',
  'Σύρσιμο: μετακίνηση · Πάτημα: περιστροφή · Κάτω: ρίψη · 4 ίδιου χρώματος σκάνε',
  'Trascina: muovi · Tocca: ruota · Giù: lascia · 4 dello stesso colore scoppiano',
  'Arrastar: mover · Tocar: girar · Para baixo: soltar · 4 da mesma cor rebentam',
  'Slepen: schuiven · Tik: draaien · Omlaag: laten vallen · 4 van één kleur knappen',
  'Dra: flytta · Tryck: rotera · Nedåt: släpp · 4 i samma färg spricker',
  'Træk: flyt · Tryk: drej · Ned: slip · 4 i samme farve springer',
  'Dra: flytt · Trykk: roter · Ned: slipp · 4 i samme farge sprekker',
  'Veto: siirto · Napautus: käännä · Alas: pudota · 4 samanväristä poksahtaa',
  'ドラッグ:移動・タップ:回転・下フリック:落とす・同じ色4つで消える',
  '끌기: 이동 · 누르기: 회전 · 아래로: 떨어뜨리기 · 같은 색 4개면 터짐',
  '拖动：移动 · 点击：旋转 · 下滑：落下 · 同色4个即消除',
  'खींचें: सरकाएँ · छुएँ: घुमाएँ · नीचे: गिराएँ · एक रंग के 4 फूटते हैं',
  'টানুন: সরান · ছুঁন: ঘোরান · নিচে: ফেলুন · একই রঙের ৪টি ফাটে',
  'Seret: geser · Ketuk: putar · Ke bawah: jatuhkan · 4 warna sama pecah',
  'Seret: leret · Ketik: putar · Ke bawah: jatuhkan · 4 warna sama pecah',
  'ลาก: เลื่อน · แตะ: หมุน · ปัดลง: ปล่อย · สีเดียวกัน 4 ลูกแตก',
  'Kéo: di chuyển · Chạm: xoay · Vuốt xuống: thả · 4 cùng màu sẽ nổ',
  'I-drag: galaw · I-tap: ikot · Pababa: ihulog · 4 na magkakulay ay puputok',
];

/// Oyun ekranı: çevrimiçi masada gerçek zamanlı düello, diğer kiplerde tek ekran.
Widget buildPairStage(PlayContext ctx) {
  final level = (ctx.generated as GeneratedLevel<PairLevel>).puzzle;
  if (ctx.match != null) {
    return ArcadeDuelStage(ctx: ctx, create: () => PairSim(level), paint: paintPairs, bot: pairBot, sound: pairSound);
  }
  return ArcadeStage(
    ctx: ctx,
    create: () => PairSim(level),
    paint: paintPairs,
    sound: pairSound,
    boosterIcon: Icons.palette_rounded,
    boosterLabel: (l) => Strings.pick(_booster, l),
    howTo: _howTo,
  );
}
