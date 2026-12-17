import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

Future<ui.Image> _load(String p) async {
  final d = await rootBundle.load(p);
  final c = await ui.instantiateImageCodec(d.buffer.asUint8List());
  return (await c.getNextFrame()).image;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(
      [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const MaterialApp(debugShowCheckedModeBanner: false, home: Boot()));
}

class Boot extends StatefulWidget {
  const Boot({super.key});
  @override
  State<Boot> createState() => _BootState();
}

class _BootState extends State<Boot> {
  Map<String, ui.Image>? img;
  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final m = <String, ui.Image>{};
    for (final k in ['kael', 'lyra', 'run', 'tiles', 'obj', 'enemy']) {
      m[k] = await _load('assets/$k.png');
    }
    if (mounted) setState(() => img = m);
  }

  @override
  Widget build(BuildContext context) => img == null
      ? const ColoredBox(color: Color(0xFF0E1410))
      : GameView(img: img!);
}

class GameView extends StatefulWidget {
  final Map<String, ui.Image> img;
  const GameView({super.key, required this.img});
  @override
  State<GameView> createState() => _GameViewState();
}

class _GameViewState extends State<GameView>
    with SingleTickerProviderStateMixin {
  late final Game g;
  late final Ticker tk;
  Duration last = Duration.zero;

  @override
  void initState() {
    super.initState();
    g = Game(widget.img);
    tk = createTicker((e) {
      final dt = ((e - last).inMicroseconds / 1e6).clamp(0.0, 0.05).toDouble();
      last = e;
      g.update(dt);
    });
    tk.start();
  }

  @override
  void dispose() {
    tk.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (ctx, cs) {
      g.size = Size(cs.maxWidth, cs.maxHeight);
      return Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: g.down,
        onPointerMove: g.move,
        onPointerUp: g.up,
        onPointerCancel: g.up,
        child: CustomPaint(size: Size.infinite, painter: GamePainter(g)),
      );
    });
  }
}

class GamePainter extends CustomPainter {
  final Game g;
  GamePainter(this.g) : super(repaint: g);
  @override
  void paint(Canvas canvas, Size size) => g.draw(canvas, size);
  @override
  bool shouldRepaint(covariant GamePainter old) => true;
}

double _cl(double v, double a, double b) => v < a ? a : (v > b ? b : v);
double _hy(double a, double b) => sqrt(a * a + b * b);
int _dirOf(double vx, double vy) =>
    vx.abs() > vy.abs() ? (vx > 0 ? 2 : 1) : (vy > 0 ? 0 : 3);
void _rc(Canvas c, double x, double y, double w, double h, Color col) =>
    c.drawRect(Rect.fromLTWH(x, y, w, h), Paint()
      ..color = col
      ..isAntiAlias = false);
void _tx(Canvas c, String s, Offset o,
    {double size = 15, Color col = Colors.white, bool center = false}) {
  final tp = TextPainter(
      text: TextSpan(
          text: s,
          style: TextStyle(
              fontSize: size, color: col, fontWeight: FontWeight.w600)),
      textDirection: TextDirection.ltr)
    ..layout();
  tp.paint(c, center ? o - Offset(tp.width / 2, tp.height / 2) : o);
}

const _heart = [
  '.XX.XX.',
  'XXXXXXX',
  'XXXXXXX',
  '.XXXXX.',
  '..XXX..',
  '...X...'
];

class Obj {
  final int k;
  final double x, y;
  Obj(this.k, this.x, this.y);
}

class Shard {
  double x, y, ph;
  Shard(this.x, this.y, this.ph);
}

class Enemy {
  double x, y, ph;
  double hp = 3, hit = 0, kx = 0, ky = 0;
  Enemy(this.x, this.y, this.ph);
}

class Bolt {
  double x, y, vx, vy;
  double life = 1.2;
  Bolt(this.x, this.y, this.vx, this.vy);
}

class Hist {
  final double x, y;
  final int d;
  final bool m;
  Hist(this.x, this.y, this.d, this.m);
}

class _D {
  final double y;
  final void Function() f;
  _D(this.y, this.f);
}

class Game extends ChangeNotifier {
  static const double ts = 32;
  static const int W = 48, H = 36, goal = 10;
  static const rad = [9.0, 10.0, 14.0, 12.0];

  final Map<String, ui.Image> img;
  Game(this.img) {
    reset();
  }

  Size size = const Size(800, 400);
  Random r = Random(21);
  List<List<int>> map = [];
  List<Obj> objs = [];
  List<Shard> shards = [];
  List<Enemy> en = [];
  List<Bolt> bolts = [];
  List<Hist> hist = [];
  double sx = 0, sy = 0, px = 0, py = 0, fx = 0, fy = 1;
  double hp = 5, inv = 0, atk = 0, atkCd = 0, magCd = 0;
  double t = 0, msgT = 0, endT = 0, spawnT = 0;
  int dir = 0, got = 0, state = 0;
  bool mv = false, atkReq = false, magReq = false;
  String msg = '';
  int? joyId, atkId, magId;
  Offset joyO = Offset.zero, joyP = Offset.zero;
  double jx = 0, jy = 0;

  Offset aC(Size s) => Offset(s.width - 90, s.height - 80);
  Offset mC(Size s) => Offset(s.width - 195, s.height - 62);

  int tileAt(double x, double y) {
    final tx = (x / ts).floor(), ty = (y / ts).floor();
    if (tx < 0 || ty < 0 || tx >= W || ty >= H) return -1;
    return map[ty][tx];
  }

  bool free(double x, double y, double d) {
    final k = tileAt(x, y);
    if (k < 0 || k == 4 || k == 6 || k == 3) return false;
    if (_hy(x - sx, y - sy) < 80) return false;
    return objs.every((o) => _hy(o.x - x, o.y - y) > d);
  }

  bool blocked(double x, double y) {
    final k = tileAt(x, y);
    if (k < 0 || k == 4) return true;
    for (final o in objs) {
      if (o.k == 3) {
        if (_hy(o.x - x, o.y - y) < rad[3] + 4) return true;
      } else if (_hy(o.x - x, (o.y - y) * 1.4) < rad[o.k] + 5) {
        return true;
      }
    }
    return false;
  }

  void reset() {
    r = Random(21);
    map = List.generate(
        H,
        (y) => List.generate(W, (x) {
              final v = (x * 73856093) ^ (y * 19349663);
              final m = v % 10;
              int k = m < 5 ? 0 : (m < 8 ? 1 : (m < 9 ? 7 : 2));
              final dx = (x - 34) / 7, dy = (y - 9) / 5;
              if (dx * dx + dy * dy < 1) k = 4;
              if (x >= 19 && x <= 29 && y >= 14 && y <= 22) k = 6;
              return k;
            }));
    for (int y = 23; y < H; y++) {
      map[y][23] = 3;
      map[y][24] = 3;
    }
    for (int y = 17; y <= 33; y++) {
      map[y][6] = 3;
      map[y][7] = 3;
    }
    for (int x = 6; x < 19; x++) {
      map[17][x] = 3;
      map[18][x] = 3;
    }
    for (int y = 32; y <= 33; y++) {
      for (int x = 7; x < 24; x++) {
        map[y][x] = 3;
      }
    }
    sx = 23.5 * ts + 16;
    sy = 31 * ts;
    px = sx;
    py = sy;
    fx = 0;
    fy = 1;
    dir = 0;
    objs = [];
    shards = [];
    en = [];
    bolts = [];
    hist = [];
    hp = 5;
    got = 0;
    state = 0;
    inv = 0;
    atk = 0;
    atkCd = 0;
    magCd = 0;
    spawnT = 0;
    msg = 'Найди осколки Эфира и победи теней';
    msgT = 5;
    for (final p in [
      [19.5, 14.5],
      [28.5, 14.5],
      [19.5, 21.5],
      [28.5, 21.5]
    ]) {
      objs.add(Obj(1, p[0] * ts + 16, p[1] * ts + 16));
    }
    objs.add(Obj(2, 24 * ts + 16, 18 * ts));
    for (int i = 0; i < W * 2; i++) {
      final e = i % 4;
      final x = r.nextDouble() * W * ts;
      final y = e == 0 ? 14.0 : (e == 1 ? H * ts - 4 : r.nextDouble() * H * ts);
      final xx = (e > 1 && i.isOdd) ? 10.0 : x;
      if (e < 2 || free(xx, y, 36)) objs.add(Obj(0, xx, y));
    }
    for (int i = 0; i < 260 && objs.length < 130; i++) {
      final x = 40 + r.nextDouble() * (W * ts - 80);
      final y = 60 + r.nextDouble() * (H * ts - 100);
      if (free(x, y, 48)) objs.add(Obj(r.nextDouble() < .8 ? 0 : 3, x, y));
    }
    for (int i = 0; i < 500 && shards.length < 6; i++) {
      final x = 40 + r.nextDouble() * (W * ts - 80);
      final y = 60 + r.nextDouble() * (H * ts - 100);
      final k = tileAt(x, y);
      if (k != 4 && k != 6 && !blocked(x, y) && _hy(x - sx, y - sy) > 150) {
        shards.add(Shard(x, y, r.nextDouble() * 6));
      }
    }
    for (int i = 0; i < 400 && en.length < 12; i++) {
      final x = 40 + r.nextDouble() * (W * ts - 80);
      final y = 60 + r.nextDouble() * (H * ts - 100);
      if (free(x, y, 40) && _hy(x - sx, y - sy) > 220) {
        en.add(Enemy(x, y, r.nextDouble() * 6));
      }
    }
  }

  void down(PointerEvent e) {
    if (state != 0) {
      if (t - endT > 1.2) reset();
      return;
    }
    final p = e.localPosition;
    if ((p - aC(size)).distance < 58) {
      atkId = e.pointer;
      atkReq = true;
      return;
    }
    if ((p - mC(size)).distance < 46) {
      magId = e.pointer;
      magReq = true;
      return;
    }
    if (p.dx < size.width * .6 && joyId == null) {
      joyId = e.pointer;
      joyO = p;
      joyP = p;
      jx = 0;
      jy = 0;
    }
  }

  void move(PointerEvent e) {
    if (e.pointer != joyId) return;
    joyP = e.localPosition;
    Offset d = joyP - joyO;
    final l = d.distance;
    if (l > 60) {
      joyO = joyO + d / l * (l - 60);
      d = joyP - joyO;
    }
    if (d.distance > 8) {
      jx = d.dx / 60;
      jy = d.dy / 60;
    } else {
      jx = 0;
      jy = 0;
    }
  }

  void up(PointerEvent e) {
    if (e.pointer == joyId) {
      joyId = null;
      jx = 0;
      jy = 0;
    }
    if (e.pointer == atkId) atkId = null;
    if (e.pointer == magId) magId = null;
  }

  Hist _lyra() =>
      hist.isEmpty ? Hist(px, py, dir, false) : hist[max(0, hist.length - 16)];
  Hist _run() =>
      hist.isEmpty ? Hist(px, py, dir, false) : hist[max(0, hist.length - 34)];

  void update(double dt) {
    t += dt;
    if (msgT > 0) msgT -= dt;
    if (state == 0) _play(dt);
    notifyListeners();
  }

  void _play(double dt) {
    if (atkId != null) atkReq = true;
    if (magId != null) magReq = true;
    double vx = jx, vy = jy;
    final l = _hy(vx, vy);
    mv = l > .1;
    if (mv) {
      if (l > 1) {
        vx /= l;
        vy /= l;
      }
      final sp = 70 * dt;
      final nx = px + vx * sp, ny = py + vy * sp;
      if (!blocked(nx, py)) px = _cl(nx, 16, W * ts - 16);
      if (!blocked(px, ny)) py = _cl(ny, 30, H * ts - 6);
      final n = _hy(vx, vy);
      fx = vx / n;
      fy = vy / n;
      dir = _dirOf(vx, vy);
    }
    inv -= dt;
    atk -= dt;
    atkCd -= dt;
    magCd -= dt;
    if (atkReq) {
      atkReq = false;
      if (atkCd <= 0) {
        atkCd = .4;
        atk = .25;
        _swing();
      }
    }
    if (magReq) {
      magReq = false;
      if (magCd <= 0) {
        magCd = 1.2;
        _cast();
      }
    }
    hist.add(Hist(px, py, dir, mv));
    if (hist.length > 120) hist.removeAt(0);

    shards.removeWhere((s) {
      if (_hy(s.x - px, s.y - py) < 16) {
        got++;
        msg = 'Осколки Эфира: $got / $goal';
        msgT = 2;
        return true;
      }
      return false;
    });

    final dead = <Enemy>[];
    for (final e in en) {
      if (e.hit > 0) {
        e.hit -= dt;
        final nx = e.x + e.kx * dt, ny = e.y + e.ky * dt;
        if (!blocked(nx, e.y)) e.x = nx;
        if (!blocked(e.x, ny)) e.y = ny;
        e.kx *= .9;
        e.ky *= .9;
      } else {
        final dx = px - e.x, dy = py - e.y, d = _hy(dx, dy);
        if (d < 140 && d > 1) {
          final sp = 34 * dt;
          final nx = e.x + dx / d * sp, ny = e.y + dy / d * sp;
          if (!blocked(nx, e.y)) e.x = nx;
          if (!blocked(e.x, ny)) e.y = ny;
        }
      }
      if (e.hit <= 0 && inv <= 0 && _hy(e.x - px, e.y - py) < 15) {
        hp -= 1;
        inv = 1;
        final dx = px - e.x, dy = py - e.y;
        final d = max(1.0, _hy(dx, dy));
        final nx = px + dx / d * 14, ny = py + dy / d * 14;
        if (!blocked(nx, py)) px = nx;
        if (!blocked(px, ny)) py = ny;
      }
      if (e.hp <= 0) dead.add(e);
    }
    for (final e in dead) {
      en.remove(e);
      shards.add(Shard(e.x, e.y, e.ph));
    }

    for (final b in bolts) {
      b.x += b.vx * dt;
      b.y += b.vy * dt;
      b.life -= dt;
      for (final e in en) {
        if (e.hp > 0 && _hy(e.x - b.x, e.y - b.y) < 15) {
          _hurt(e, 2);
          b.life = 0;
          break;
        }
      }
    }
    bolts.removeWhere((b) => b.life <= 0);

    spawnT += dt;
    if (spawnT > 7 && en.length < 10) {
      spawnT = 0;
      for (int i = 0; i < 30; i++) {
        final x = 40 + r.nextDouble() * (W * ts - 80);
        final y = 60 + r.nextDouble() * (H * ts - 100);
        if (free(x, y, 40) && _hy(x - px, y - py) > 240) {
          en.add(Enemy(x, y, r.nextDouble() * 6));
          break;
        }
      }
    }

    if (hp <= 0) {
      state = 2;
      endT = t;
    } else if (got >= goal) {
      state = 1;
      endT = t;
    }
  }

  void _swing() {
    final cx = px + fx * 14, cy = py + fy * 14;
    for (final e in en) {
      if (_hy(e.x - cx, e.y - cy) < 30) _hurt(e, 1.5);
    }
  }

  void _hurt(Enemy e, double d) {
    e.hp -= d;
    e.hit = .25;
    final dx = e.x - px, dy = e.y - py;
    final n = max(1.0, _hy(dx, dy));
    e.kx = dx / n * 120;
    e.ky = dy / n * 120;
  }

  void _cast() {
    final lh = _lyra();
    Enemy? best;
    double bd = 170;
    for (final e in en) {
      final d = _hy(e.x - lh.x, e.y - lh.y);
      if (d < bd) {
        bd = d;
        best = e;
      }
    }
    double dx = fx, dy = fy;
    if (best != null) {
      dx = best.x - lh.x;
      dy = best.y - lh.y;
    }
    final n = max(1.0, _hy(dx, dy));
    bolts.add(Bolt(lh.x, lh.y, dx / n * 170, dy / n * 170));
  }

  void _spr(Canvas c, String k, int col, int row, double x, double y, Paint p) =>
      c.drawImageRect(
          img[k]!,
          Rect.fromLTWH(col * 64.0, row * 64.0, 64, 64),
          Rect.fromLTWH((x - 32).roundToDouble(), (y - 54).roundToDouble(), 64, 64),
          p);

  void draw(Canvas c, Size s) {
    final z = max(2.0, (s.height / 180).floorToDouble());
    final vw = s.width / z, vh = s.height / z;
    c.drawRect(Offset.zero & s, Paint()..color = const Color(0xFF0E1410));
    final cx = _cl(px - vw / 2, 0, W * ts - vw).roundToDouble();
    final cy = _cl(py - vh / 2, 0, H * ts - vh).roundToDouble();
    final pt = Paint()
      ..filterQuality = FilterQuality.none
      ..isAntiAlias = false;
    c.save();
    c.scale(z);
    final tl = img['tiles']!;
    final x0 = max(0, (cx / ts).floor()), x1 = min(W - 1, ((cx + vw) / ts).floor());
    final y0 = max(0, (cy / ts).floor()), y1 = min(H - 1, ((cy + vh) / ts).floor());
    final wf = (t * 2).floor() % 2;
    for (int y = y0; y <= y1; y++) {
      for (int x = x0; x <= x1; x++) {
        int k = map[y][x];
        if (k == 4) k += wf;
        c.drawImageRect(tl, Rect.fromLTWH(k * 32.0, 0, 32, 32),
            Rect.fromLTWH(x * ts - cx, y * ts - cy, 32, 32), pt);
      }
    }
    final dr = <_D>[];
    for (final o in objs) {
      if ((o.x - cx - vw / 2).abs() < vw / 2 + 60 &&
          (o.y - cy - vh / 2).abs() < vh / 2 + 60) {
        dr.add(_D(o.y, () => _spr(c, 'obj', o.k, 0, o.x - cx, o.y - cy, pt)));
      }
    }
    for (final sh in shards) {
      dr.add(_D(sh.y, () {
        final b = sin(t * 3 + sh.ph) * 3;
        final x = (sh.x - cx).roundToDouble();
        final y = (sh.y - cy - 12 + b).roundToDouble();
        _rc(c, x - 6, y - 8, 12, 16, const Color(0x405EE8F8));
        _rc(c, x - 2, y - 6, 4, 12, const Color(0xFF46E3F5));
        _rc(c, x - 4, y - 3, 8, 6, const Color(0xFF46E3F5));
        _rc(c, x - 1, y - 5, 1, 6, const Color(0xFFD8FDFF));
        _rc(c, x - 4, y + 14 - b, 8, 2, const Color(0x4D000000));
      }));
    }
    for (final e in en) {
      dr.add(_D(e.y, () {
        final ep = Paint()
          ..filterQuality = FilterQuality.none
          ..isAntiAlias = false;
        if (e.hit > 0) {
          ep.colorFilter = const ColorFilter.mode(Colors.white, BlendMode.srcATop);
        }
        _spr(c, 'enemy', (t * 6 + e.ph).floor() % 4, 0, e.x - cx, e.y - cy, ep);
      }));
    }
    final fr = mv ? (t * 9).floor() % 4 : 1;
    final blink = inv > 0 && (t * 14).floor() % 2 == 0;
    if (!blink) {
      final lx = atk > 0 ? fx * 3 : 0.0, ly = atk > 0 ? fy * 3 : 0.0;
      dr.add(_D(py, () => _spr(c, 'kael', fr, dir, px - cx + lx, py - cy + ly, pt)));
    }
    final lh = _lyra(), rh = _run();
    dr.add(_D(lh.y, () => _spr(c, 'lyra', lh.m ? (t * 9).floor() % 4 : 1, lh.d, lh.x - cx, lh.y - cy, pt)));
    dr.add(_D(rh.y, () => _spr(c, 'run', (t * 2).floor() % 2, 0, rh.x - cx + 14, rh.y - cy - 14 + sin(t * 3) * 3, pt)));
    dr.sort((a, b) => a.y.compareTo(b.y));
    for (final d in dr) {
      d.f();
    }
    if (atk > 0) {
      final ang = atan2(fy, fx), pr = _cl(1 - atk / .25, 0, 1);
      c.drawArc(
          Rect.fromCenter(center: Offset(px - cx + fx * 12, py - cy - 18 + fy * 12), width: 40, height: 40),
          ang - 1.3,
          2.6 * pr,
          false,
          Paint()
            ..color = const Color(0xCCD8FDFF)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..isAntiAlias = false);
    }
    for (final b in bolts) {
      final x = b.x - cx, y = b.y - cy - 20;
      _rc(c, x - 5, y - 5, 10, 10, const Color(0x66B060FF));
      _rc(c, x - 3, y - 3, 6, 6, const Color(0xFFC27AF5));
      _rc(c, x - 1, y - 1, 2, 2, Colors.white);
    }
    c.drawRect(Rect.fromLTWH(0, 0, vw, vh), Paint()..color = const Color.fromRGBO(16, 20, 56, .16));
    final cr = objs.firstWhere((o) => o.k == 2);
    c.drawCircle(
        Offset(cr.x - cx, cr.y - cy - 24),
        34 + 3 * sin(t * 2),
        Paint()
          ..color = Color.fromRGBO(40, 120, 140, .12 + .05 * sin(t * 2))
          ..blendMode = BlendMode.plus);
    c.restore();
    _hud(c, s);
  }

  void _hud(Canvas c, Size s) {
    for (int i = 0; i < 5; i++) {
      final full = i < hp.ceil();
      for (int ry = 0; ry < _heart.length; ry++) {
        for (int rx = 0; rx < 7; rx++) {
          if (_heart[ry][rx] == 'X') {
            _rc(c, 14.0 + i * 28 + rx * 3.0, 12.0 + ry * 3.0, 3, 3,
                full ? const Color(0xFFE8465A) : const Color(0x66FFFFFF));
          }
        }
      }
    }
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(12, 40, 190, 26), const Radius.circular(6)),
        Paint()..color = const Color(0x73000000));
    _tx(c, 'Осколки Эфира  $got / ${Game.goal}', const Offset(20, 45), col: const Color(0xFFBFF6FF));
    final a = aC(s), m = mC(s);
    final fp = Paint()..color = const Color(0x40FFFFFF);
    final bp = Paint()
      ..color = const Color(0x99FFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    c.drawCircle(a, 46, atkId != null ? (Paint()..color = const Color(0x80FFFFFF)) : fp);
    c.drawCircle(a, 46, bp);
    c.drawCircle(m, 34, fp);
    c.drawCircle(m, 34, bp);
    if (magCd > 0) {
      c.drawArc(Rect.fromCircle(center: m, radius: 34), -pi / 2, 2 * pi * _cl(magCd / 1.2, 0, 1), true,
          Paint()..color = const Color(0xAA000000));
    }
    _tx(c, 'Удар', a, center: true);
    _tx(c, 'Магия', m, center: true, size: 13);
    if (joyId != null) {
      final d = joyP - joyO;
      final l = d.distance;
      final k = l > 60 ? joyO + d / l * 60 : joyP;
      c.drawCircle(joyO, 60, bp);
      c.drawCircle(k, 22, Paint()..color = const Color(0x66FFFFFF));
    }
    if (msgT > 0 && state == 0) {
      final w = min(s.width - 20, 40.0 + msg.length * 9);
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(s.width / 2, 34), width: w, height: 36), const Radius.circular(8)),
          Paint()..color = const Color(0x8C000000));
      _tx(c, msg, Offset(s.width / 2, 34), center: true);
    }
    if (state != 0) {
      c.drawRect(Offset.zero & s, Paint()..color = const Color(0xAA000000));
      _tx(c, state == 1 ? 'Победа!' : 'Кай пал…', Offset(s.width / 2, s.height / 2 - 30), center: true, size: 34);
      if (state == 1) {
        _tx(c, 'Эфир пробуждается… Это только начало.', Offset(s.width / 2, s.height / 2 + 6), center: true, size: 16, col: const Color(0xFFBFF6FF));
      }
      if (t - endT > 1.2) {
        _tx(c, 'Коснись экрана, чтобы начать заново', Offset(s.width / 2, s.height / 2 + 40), center: true, size: 14);
      }
    }
  }
}
