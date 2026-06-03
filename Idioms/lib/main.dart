import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() {
  runApp(ChengXinApp());
}

class Idiom {
  const Idiom({
    this.text,
    this.pinyin,
    this.meaning,
    this.origin,
    this.example,
  });

  final String text;
  final String pinyin;
  final String meaning;
  final String origin;
  final String example;

  factory Idiom.fromJson(Map<String, dynamic> json) {
    return Idiom(
      text: _clean(json['word']),
      pinyin: _clean(json['pinyin']),
      meaning: _clean(json['explanation']),
      origin: _clean(json['derivation']),
      example: _clean(json['example']),
    );
  }

  static String _clean(dynamic value) {
    final String text = (value ?? '').toString().trim();
    if (text == '无' || text == '暂无') {
      return '';
    }
    return text;
  }

  String get displayExample {
    return example
        .replaceAll('～', text)
        .replaceAll('~', text)
        .replaceAll('锝�', text)
        .replaceAll('锝', text);
  }
}

class IdiomRepository {
  Future<List<Idiom>> load() async {
    final String raw = await rootBundle.loadString('assets/idioms.json');
    final List<dynamic> rows = jsonDecode(raw);
    final Set<String> seen = <String>{};
    final List<Idiom> result = <Idiom>[];
    for (final dynamic row in rows) {
      final Idiom idiom = Idiom.fromJson(Map<String, dynamic>.from(row));
      if (idiom.text.isEmpty || seen.contains(idiom.text)) {
        continue;
      }
      seen.add(idiom.text);
      result.add(idiom);
    }
    return _diversify(result);
  }

  List<Idiom> _diversify(List<Idiom> source) {
    final List<Idiom> shuffled = List<Idiom>.from(source);
    final int seed = DateTime.now().millisecondsSinceEpoch;
    shuffled.shuffle(math.Random(seed));

    final Map<String, List<Idiom>> buckets = <String, List<Idiom>>{};
    for (final Idiom idiom in shuffled) {
      final String head = idiom.text.isEmpty ? '' : idiom.text.substring(0, 1);
      buckets.putIfAbsent(head, () => <Idiom>[]).add(idiom);
    }

    final List<String> heads = buckets.keys.toList()
      ..sort((String a, String b) => buckets[b].length.compareTo(buckets[a].length));
    final List<Idiom> result = <Idiom>[];
    String lastHead = '';

    while (result.length < shuffled.length) {
      String chosenHead;
      for (final String head in heads) {
        final List<Idiom> bucket = buckets[head];
        if (bucket != null && bucket.isNotEmpty && head != lastHead) {
          chosenHead = head;
          break;
        }
      }
      chosenHead ??= heads.firstWhere((String head) => buckets[head] != null && buckets[head].isNotEmpty);
      final List<Idiom> chosen = buckets[chosenHead];
      result.add(chosen.removeLast());
      lastHead = chosenHead;
    }
    return result;
  }
}

class FavoriteStore {
  static const MethodChannel _channel = MethodChannel('chengxin/favorites');

  Future<Set<String>> load() async {
    try {
      final List<dynamic> result = await _channel.invokeMethod('getFavorites');
      return result.cast<String>().toSet();
    } catch (_) {
      return <String>{};
    }
  }

  Future<String> initialWord() async {
    try {
      return await _channel.invokeMethod('getInitialWord');
    } catch (_) {
      return null;
    }
  }

  Future<void> save(String text, bool isFavorite) async {
    try {
      await _channel.invokeMethod('setFavorite', <String, dynamic>{
        'text': text,
        'favorite': isFavorite,
      });
    } catch (_) {
      // The UI still works if the Android bridge is unavailable in tests.
    }
  }
}

class ChengXinApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '橙心成语',
      theme: ThemeData(
        brightness: Brightness.light,
        primaryColor: const Color(0xFF7E8C72),
        scaffoldBackgroundColor: const Color(0xFFF7F3EA),
        fontFamily: 'serif',
        textTheme: const TextTheme(
          headline3: TextStyle(color: Color(0xFF283126), fontSize: 46, fontWeight: FontWeight.w400),
          subtitle1: TextStyle(color: Color(0xFF7D7467), fontSize: 16, letterSpacing: 1.6),
          bodyText1: TextStyle(color: Color(0xFF3E4639), height: 1.7, fontSize: 17),
          bodyText2: TextStyle(color: Color(0xFF6C665D), height: 1.6, fontSize: 15),
        ),
      ),
      home: HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  @override
  _HomePageState createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with SingleTickerProviderStateMixin {
  static const MethodChannel _channel = MethodChannel('chengxin/favorites');

  final FavoriteStore _favoriteStore = FavoriteStore();
  final IdiomRepository _repository = IdiomRepository();
  AnimationController _settleController;
  Animation<Offset> _settleAnimation;
  List<Idiom> _idioms = <Idiom>[];
  Offset _dragOffset = Offset.zero;
  int _index = 0;
  bool _loading = true;
  Set<String> _favorites = <String>{};

  Idiom get _idiom => _idioms[_index];

  @override
  void initState() {
    super.initState();
    _settleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    )..addListener(() {
        if (_settleAnimation != null) {
          setState(() {
            _dragOffset = _settleAnimation.value;
          });
        }
      });
    _channel.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'openIdiom') {
        _selectWord(call.arguments as String, openDetail: true);
      }
    });
    _load();
  }

  @override
  void dispose() {
    _settleController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final List<Idiom> idioms = await _repository.load();
    final Set<String> favorites = await _favoriteStore.load();
    final String initialWord = await _favoriteStore.initialWord();
    int index = 0;
    if (initialWord != null && initialWord.isNotEmpty) {
      final int found = idioms.indexWhere((Idiom idiom) => idiom.text == initialWord);
      if (found >= 0) {
        index = found;
      }
    }
    if (mounted) {
      setState(() {
        _idioms = idioms;
        _favorites = favorites;
        _index = index;
        _loading = false;
      });
      if (initialWord != null && initialWord.isNotEmpty) {
        scheduleMicrotask(_openDetail);
      }
    }
  }

  void _selectWord(String word, {bool openDetail = false}) {
    if (_idioms.isEmpty || word == null) {
      return;
    }
    final int found = _idioms.indexWhere((Idiom idiom) => idiom.text == word);
    if (found < 0) {
      return;
    }
    setState(() {
      _index = found;
      _dragOffset = Offset.zero;
    });
    if (openDetail) {
      scheduleMicrotask(_openDetail);
    }
  }

  void _showNext() {
    setState(() {
      _index = (_index + 1) % _idioms.length;
      _dragOffset = Offset.zero;
    });
  }

  Future<void> _favoriteCurrent() async {
    final String text = _idiom.text;
    final bool willFavorite = !_favorites.contains(text);
    await _setFavorite(text, willFavorite);
  }

  Future<void> _setFavorite(String text, bool isFavorite) async {
    setState(() {
      if (isFavorite) {
        _favorites.add(text);
      } else {
        _favorites.remove(text);
      }
    });
    await _favoriteStore.save(text, isFavorite);
  }

  void _openDetail() {
    if (_loading || _dragOffset.distance > 8) {
      return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => DetailPage(idiom: _idiom),
    ));
  }

  Future<void> _openFavorites() async {
    if (_loading) {
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => FavoritesPage(
        idioms: _idioms,
        favorites: _favorites,
        onOpen: (Idiom idiom) {
          Navigator.of(context).pop();
          _selectWord(idiom.text, openDetail: true);
        },
        onRemove: (String text) => _setFavorite(text, false),
      ),
    ));
    if (mounted) {
      setState(() {});
    }
  }

  void _onDragStart(DragStartDetails details) {
    _settleController.stop();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    setState(() {
      _dragOffset += details.delta;
    });
  }

  void _onDragEnd(DragEndDetails details) {
    final double velocity = details.velocity.pixelsPerSecond.dx;
    if (_dragOffset.dx < -96 || velocity < -760) {
      _throwLeft();
    } else if (_dragOffset.dx > 96 || velocity > 760) {
      _throwRight();
    } else {
      _animateTo(Offset.zero);
    }
  }

  void _throwLeft() {
    final double width = MediaQuery.of(context).size.width;
    _animateTo(Offset(-width - 220, _dragOffset.dy - 28), onDone: _showNext);
  }

  Future<void> _throwRight() async {
    final double width = MediaQuery.of(context).size.width;
    await _favoriteCurrent();
    _animateTo(Offset(width + 220, _dragOffset.dy - 18), onDone: _showNext);
  }

  void _animateTo(Offset target, {VoidCallback onDone}) {
    _settleController.stop();
    _settleAnimation = Tween<Offset>(
      begin: _dragOffset,
      end: target,
    ).animate(CurvedAnimation(parent: _settleController, curve: Curves.easeOutCubic));
    _settleController
      ..reset()
      ..forward().whenComplete(() {
        if (onDone != null && mounted) {
          onDone();
        }
      });
  }

  @override
  Widget build(BuildContext context) {
    final Size screen = MediaQuery.of(context).size;
    final double cardWidth = math.min(screen.width - 56, 360);
    final double cardHeight = math.min(screen.height * 0.58, 500);
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: <Widget>[
            const _InkBackground(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _TopBar(favoriteCount: _favorites.length, onFavorites: _openFavorites),
                  Expanded(
                    child: Center(
                      child: _loading
                          ? const Text('载入成语...', style: TextStyle(color: Color(0xFF7D7467), fontSize: 16))
                          : GestureDetector(
                              onTap: _openDetail,
                              onHorizontalDragStart: _onDragStart,
                              onHorizontalDragUpdate: _onDragUpdate,
                              onHorizontalDragEnd: _onDragEnd,
                              child: _SwipeCardStage(
                                offset: _dragOffset,
                                width: cardWidth,
                                height: cardHeight,
                                child: _IdiomCard(
                                  key: ValueKey<String>(_idiom.text),
                                  idiom: _idiom,
                                  isFavorite: _favorites.contains(_idiom.text),
                                  width: cardWidth,
                                  height: cardHeight,
                                ),
                              ),
                            ),
                    ),
                  ),
                  const _HintBar(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({this.favoriteCount, this.onFavorites});

  final int favoriteCount;
  final VoidCallback onFavorites;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        const Text('橙心成语', style: TextStyle(fontSize: 18, color: Color(0xFF4B5548), letterSpacing: 2)),
        GestureDetector(
          onTap: onFavorites,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0x1A9B7E57),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0x339B7E57)),
            ),
            child: Row(
              children: <Widget>[
                const Icon(Icons.star, color: Color(0xFFB9944D), size: 18),
                const SizedBox(width: 4),
                Text('$favoriteCount', style: const TextStyle(color: Color(0xFF6D785E), fontSize: 13)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SwipeCardStage extends StatelessWidget {
  const _SwipeCardStage({this.offset, this.width, this.height, this.child});

  final Offset offset;
  final double width;
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final double progress = (offset.dx / width).clamp(-1.0, 1.0);
    final double tear = progress < 0 ? progress.abs() : 0.0;
    final double leftFade = progress < 0 ? 1.0 - tear * 0.92 : 1.0;
    final double glow = progress > 0 ? progress : 0.0;
    final double rotation = progress * 0.14;
    final double lift = offset.distance > 2 ? 1.015 : 1.0;
    final Widget card = tear > 0
        ? _TornCard(child: child, width: width, height: height, progress: tear)
        : child;

    return Transform.translate(
      offset: offset,
      child: Transform.rotate(
        angle: rotation,
        child: Transform.scale(
          scale: lift,
          child: Opacity(
            opacity: leftFade.clamp(0.0, 1.0),
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                if (glow > 0)
                  Container(
                    width: width + 20 + glow * 34,
                    height: height + 20 + glow * 34,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: Color.lerp(const Color(0x009B7E57), const Color(0xFFE7BC54), glow),
                          blurRadius: 34 + glow * 42,
                          spreadRadius: 8 + glow * 18,
                        ),
                        BoxShadow(
                          color: Color.lerp(const Color(0x009B7E57), const Color(0x99FFF0A8), glow),
                          blurRadius: 12 + glow * 20,
                          spreadRadius: glow * 6,
                        ),
                      ],
                    ),
                  ),
                card,
                if (glow > 0)
                  IgnorePointer(
                    child: Container(
                      width: width,
                      height: height,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        color: Color.lerp(const Color(0x00F0C75E), const Color(0x44F0C75E), glow),
                        border: Border.all(
                          color: Color.lerp(const Color(0x00F0C75E), const Color(0xFFE7BC54), glow),
                          width: 1.5 + glow * 2,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TornCard extends StatelessWidget {
  const _TornCard({this.child, this.width, this.height, this.progress});

  final Widget child;
  final double width;
  final double height;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final double gap = 10 + progress * 42;
    final double twist = progress * 0.07;
    return SizedBox(
      width: width + gap,
      height: height + 10,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          Transform.translate(
            offset: Offset(-gap * 0.55, -progress * 8),
            child: Transform.rotate(
              angle: -twist,
              child: ClipPath(
                clipper: _TornHalfClipper(left: true, progress: progress),
                child: SizedBox(width: width, height: height, child: child),
              ),
            ),
          ),
          Transform.translate(
            offset: Offset(gap * 0.55, progress * 8),
            child: Transform.rotate(
              angle: twist,
              child: ClipPath(
                clipper: _TornHalfClipper(left: false, progress: progress),
                child: SizedBox(width: width, height: height, child: child),
              ),
            ),
          ),
          CustomPaint(
            size: Size(width, height),
            painter: _TearPainter(progress: progress),
          ),
        ],
      ),
    );
  }
}

class _TornHalfClipper extends CustomClipper<Path> {
  _TornHalfClipper({this.left, this.progress});

  final bool left;
  final double progress;

  @override
  Path getClip(Size size) {
    final double middle = size.width * 0.5;
    final double jag = 6 + progress * 16;
    final Path path = Path();
    if (left) {
      path.moveTo(0, 0);
      path.lineTo(middle - jag * 0.3, 0);
      _tearEdge(path, size, middle, jag, true);
      path.lineTo(0, size.height);
      path.close();
    } else {
      path.moveTo(size.width, 0);
      path.lineTo(size.width, size.height);
      path.lineTo(middle + jag * 0.4, size.height);
      _tearEdge(path, size, middle, jag, false);
      path.close();
    }
    return path;
  }

  void _tearEdge(Path path, Size size, double middle, double jag, bool downward) {
    final List<double> offsets = <double>[-0.2, 0.8, -0.7, 0.4, -0.9, 0.6, -0.3, 0.9, -0.5];
    if (downward) {
      for (int i = 0; i < offsets.length; i++) {
        final double y = size.height * (i + 1) / (offsets.length + 1);
        path.lineTo(middle + offsets[i] * jag, y);
      }
      path.lineTo(middle - jag * 0.4, size.height);
    } else {
      for (int i = offsets.length - 1; i >= 0; i--) {
        final double y = size.height * (i + 1) / (offsets.length + 1);
        path.lineTo(middle + offsets[i] * jag, y);
      }
      path.lineTo(middle + jag * 0.2, 0);
    }
  }

  @override
  bool shouldReclip(_TornHalfClipper oldClipper) => oldClipper.progress != progress || oldClipper.left != left;
}

class _TearPainter extends CustomPainter {
  _TearPainter({this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) {
      return;
    }
    final Paint fiber = Paint()
      ..color = Color.lerp(const Color(0x00F7F3EA), const Color(0xCCF7F3EA), progress)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    final double middle = size.width * 0.5;
    for (int i = 0; i < 9; i++) {
      final double y = size.height * (i + 1) / 10;
      canvas.drawLine(Offset(middle - 12 - progress * 12, y), Offset(middle + 12 + progress * 12, y + (i.isEven ? 4 : -4)), fiber);
    }
  }

  @override
  bool shouldRepaint(_TearPainter oldDelegate) => oldDelegate.progress != progress;
}

class _IdiomCard extends StatelessWidget {
  const _IdiomCard({Key key, this.idiom, this.isFavorite, this.width, this.height}) : super(key: key);

  final Idiom idiom;
  final bool isFavorite;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: Container(
        padding: const EdgeInsets.fromLTRB(28, 34, 28, 28),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0xFFFFFEFA), Color(0xFFF0E7D8)],
          ),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE0D2BE), width: 1.2),
          boxShadow: const <BoxShadow>[
            BoxShadow(color: Color(0x2C5A5145), blurRadius: 30, offset: Offset(0, 18)),
            BoxShadow(color: Color(0x66FFFFFF), blurRadius: 1, offset: Offset(-1, -1)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Text(idiom.pinyin, style: Theme.of(context).textTheme.subtitle1, textAlign: TextAlign.center, maxLines: 1),
            const SizedBox(height: 24),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(idiom.text, style: Theme.of(context).textTheme.headline3),
            ),
            const SizedBox(height: 28),
            Container(width: 44, height: 1, color: const Color(0xFFC6B7A3)),
            const SizedBox(height: 24),
            Expanded(
              child: Center(
                child: Text(
                  idiom.meaning,
                  style: Theme.of(context).textTheme.bodyText1,
                  textAlign: TextAlign.center,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            Text(isFavorite ? '已收藏' : '右滑收藏', style: const TextStyle(color: Color(0xFF9B7E57), fontSize: 13)),
          ],
        ),
      ),
    );
  }
}

class FavoritesPage extends StatefulWidget {
  const FavoritesPage({Key key, this.idioms, this.favorites, this.onOpen, this.onRemove}) : super(key: key);

  final List<Idiom> idioms;
  final Set<String> favorites;
  final ValueChanged<Idiom> onOpen;
  final ValueChanged<String> onRemove;

  @override
  _FavoritesPageState createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage> {
  @override
  Widget build(BuildContext context) {
    final List<Idiom> favorites = widget.idioms.where((Idiom idiom) => widget.favorites.contains(idiom.text)).toList();
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: <Widget>[
            const _InkBackground(),
            Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 20, 8),
                  child: Row(
                    children: <Widget>[
                      IconButton(
                        icon: const Icon(Icons.arrow_back_ios, color: Color(0xFF57624F), size: 20),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const Expanded(
                        child: Text('我的收藏', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, color: Color(0xFF4B5548), letterSpacing: 2)),
                      ),
                      const SizedBox(width: 48),
                    ],
                  ),
                ),
                Expanded(
                  child: favorites.isEmpty
                      ? const Center(child: Text('还没有收藏的成语', style: TextStyle(color: Color(0xFF7D7467), fontSize: 16)))
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                          itemCount: favorites.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (BuildContext context, int index) {
                            final Idiom idiom = favorites[index];
                            return Container(
                              decoration: BoxDecoration(
                                color: const Color(0xCCFFFDF7),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: const Color(0xFFE1D7C8)),
                              ),
                              child: ListTile(
                                onTap: () => widget.onOpen(idiom),
                                title: Text(idiom.text, style: const TextStyle(color: Color(0xFF283126), fontSize: 20)),
                                subtitle: Text(idiom.pinyin, style: const TextStyle(color: Color(0xFF7D7467), fontSize: 12)),
                                trailing: IconButton(
                                  icon: const Icon(Icons.star, color: Color(0xFFB9944D)),
                                  onPressed: () {
                                    widget.onRemove(idiom.text);
                                    setState(() {});
                                  },
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HintBar extends StatelessWidget {
  const _HintBar();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: const <Widget>[
          Text('左滑下一则', style: TextStyle(color: Color(0xFF91877B), fontSize: 13)),
          Text('轻点看出处', style: TextStyle(color: Color(0xFF91877B), fontSize: 13)),
          Text('右滑收藏', style: TextStyle(color: Color(0xFF91877B), fontSize: 13)),
        ],
      ),
    );
  }
}

class DetailPage extends StatelessWidget {
  const DetailPage({Key key, this.idiom}) : super(key: key);

  final Idiom idiom;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: <Widget>[
            const _InkBackground(),
            ListView(
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
              children: <Widget>[
                Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    icon: const Icon(Icons.arrow_back_ios, color: Color(0xFF57624F), size: 20),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
                const SizedBox(height: 20),
                Text(idiom.pinyin, style: Theme.of(context).textTheme.subtitle1, textAlign: TextAlign.center),
                const SizedBox(height: 12),
                Text(idiom.text, style: Theme.of(context).textTheme.headline3.copyWith(fontSize: 42), textAlign: TextAlign.center),
                const SizedBox(height: 34),
                _DetailSection(title: '释义', body: idiom.meaning),
                if (idiom.origin.isNotEmpty) _DetailSection(title: '出处', body: idiom.origin),
                if (idiom.example.isNotEmpty) _ExampleSection(idiom: idiom),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ExampleSection extends StatelessWidget {
  const _ExampleSection({this.idiom});

  final Idiom idiom;

  @override
  Widget build(BuildContext context) {
    final TextStyle bodyStyle = Theme.of(context).textTheme.bodyText1;
    final List<TextSpan> spans = <TextSpan>[];
    final String example = idiom.displayExample;
    int start = 0;
    while (true) {
      final int index = example.indexOf(idiom.text, start);
      if (index < 0) {
        spans.add(TextSpan(text: example.substring(start), style: bodyStyle));
        break;
      }
      if (index > start) {
        spans.add(TextSpan(text: example.substring(start, index), style: bodyStyle));
      }
      spans.add(TextSpan(
        text: idiom.text,
        style: bodyStyle.copyWith(fontWeight: FontWeight.w700, color: const Color(0xFF283126)),
      ));
      start = index + idiom.text.length;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 26),
      padding: const EdgeInsets.only(top: 14),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFFE1D7C8))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text('造句', style: TextStyle(color: Color(0xFF7E8C72), fontSize: 15, letterSpacing: 2)),
          const SizedBox(height: 10),
          RichText(text: TextSpan(children: spans)),
        ],
      ),
    );
  }
}

class _DetailSection extends StatelessWidget {
  const _DetailSection({this.title, this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 26),
      padding: const EdgeInsets.only(top: 14),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFFE1D7C8))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(title, style: const TextStyle(color: Color(0xFF7E8C72), fontSize: 15, letterSpacing: 2)),
          const SizedBox(height: 10),
          Text(body, style: Theme.of(context).textTheme.bodyText1),
        ],
      ),
    );
  }
}

class _InkBackground extends StatelessWidget {
  const _InkBackground();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _InkPainter(),
      size: Size.infinite,
    );
  }
}

class _InkPainter extends CustomPainter {
  const _InkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint wash = Paint()..color = const Color(0x187E8C72);
    canvas.drawCircle(Offset(size.width * 0.82, size.height * 0.18), size.shortestSide * 0.26, wash);
    canvas.drawCircle(Offset(size.width * 0.18, size.height * 0.84), size.shortestSide * 0.20, wash..color = const Color(0x149B7E57));

    final Paint line = Paint()
      ..color = const Color(0x228B8172)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    final Path path = Path()
      ..moveTo(size.width * 0.08, size.height * 0.24)
      ..cubicTo(size.width * 0.22, size.height * 0.18, size.width * 0.28, size.height * 0.34, size.width * 0.42, size.height * 0.28)
      ..cubicTo(size.width * 0.58, size.height * 0.21, size.width * 0.64, size.height * 0.36, size.width * 0.78, size.height * 0.30);
    canvas.drawPath(path, line);
  }

  @override
  bool shouldRepaint(_InkPainter oldDelegate) => false;
}
