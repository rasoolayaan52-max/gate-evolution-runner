import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../game/game_painter.dart';
import '../game/hud_widgets.dart';
import '../models/character_pack.dart';
import '../services/pack_repository.dart';
import '../services/sound_service.dart';
import 'character_menu_sheet.dart';

class GameScreen extends StatefulWidget {
  const GameScreen({super.key});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen>
    with SingleTickerProviderStateMixin {
  final PackRepository _repository = PackRepository();
  final SoundService _sound = SoundService();
  final math.Random _rng = math.Random();

  late final Ticker _ticker;
  Duration _lastElapsed = Duration.zero;

  bool _loading = true;
  bool _paused = false;
  List<CharacterPack> _packs = [];
  String _heroPackId = 'blue_hero';
  String _bossPackId = 'blue_hero';

  // Decoded GPU images for active Hero + Boss pair
  List<ui.Image> _heroImages = [];
  ui.Image? _bossImage;
  ui.Image? _goodItemImage;
  ui.Image? _badItemImage;

  // Game simulation state
  GamePhase _phase = GamePhase.home;
  double _scrollDist = 0;
  double _runTime = 0;
  double _laneTarget = 0.0; // 0.0 left (28%), 1.0 right (72%)
  double _laneLerp = 0.0;
  double _laneTilt = 0.0;
  int _stage = 0;
  int _goodHits = 0;
  double _evoPop = 0;
  double _flashAlpha = 0;
  Color _flashColor = const Color(0xFF19BE4B);
  double _shakeTime = 0;
  double _shakeX = 0;
  double _shakeY = 0;
  double _bossApproach = 0;
  double _clashTimer = 0;
  double _clashNextImpact = 0;
  int _clashCount = 0;

  static const int _totalGates = 5;
  static const double _firstGateZ = 3.2;
  static const double _gateGapZ = 2.05;
  static const double _clashDuration = 1.5;

  final List<GateRow> _gates = [];
  final List<bool?> _slotResults = List<bool?>.filled(5, null);
  final List<DustPuff> _dustPuffs = [];
  final List<ImpactStar> _impactStars = [];
  final List<BurstParticle> _particles = [];
  final List<ConfettiPiece> _confetti = [];

  Size _viewportSize = const Size(390, 844);
  double? _dragStartX;
  bool _didSwipe = false;

  CharacterPack? get _heroPack =>
      _packs.isEmpty
          ? null
          : _packs.firstWhere(
              (p) => p.id == _heroPackId,
              orElse: () => _packs.first,
            );

  CharacterPack? get _bossPack =>
      _packs.isEmpty
          ? null
          : _packs.firstWhere(
              (p) => p.id == _bossPackId,
              orElse: () => _packs.first,
            );

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _boot();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _disposeDecodedImages();
    super.dispose();
  }

  void _disposeDecodedImages() {
    for (final img in _heroImages) {
      img.dispose();
    }
    _heroImages = [];
    _bossImage?.dispose();
    _bossImage = null;
    _goodItemImage?.dispose();
    _goodItemImage = null;
    _badItemImage?.dispose();
    _badItemImage = null;
  }

  Future<ui.Image> _decode(List<int> bytes) async {
    final codec = await ui.instantiateImageCodec(
      bytes is Uint8List ? bytes : Uint8List.fromList(bytes),
    );
    final frame = await codec.getNextFrame();
    return frame.image;
  }

  Future<void> _boot() async {
    final packs = await _repository.loadAllPacks();
    final settings = await _repository.loadSettings();

    _packs = packs;
    _heroPackId = packs.any((p) => p.id == settings.heroPackId)
        ? settings.heroPackId
        : packs.first.id;
    _bossPackId = packs.any((p) => p.id == settings.bossPackId)
        ? settings.bossPackId
        : packs.first.id;
    _sound.setMuted(settings.muted);

    await _reloadActiveImages();
    if (!mounted) return;
    setState(() => _loading = false);
    _ticker.start();
  }

  Future<void> _reloadActiveImages() async {
    final hero = _heroPack;
    final boss = _bossPack;
    if (hero == null || boss == null) return;

    final newHero = <ui.Image>[];
    for (var i = 0; i <= 5; i++) {
      newHero.add(await _decode(hero.sprites['stage_$i']!));
    }
    final newBoss = await _decode(boss.sprites['boss']!);
    final newGood = await _decode(hero.sprites['good_item']!);
    final newBad = await _decode(hero.sprites['bad_item']!);

    _disposeDecodedImages();
    _heroImages = newHero;
    _bossImage = newBoss;
    _goodItemImage = newGood;
    _badItemImage = newBad;
  }

  Future<void> _persistSettings() {
    return _repository.saveSettings(
      PackSettings(
        heroPackId: _heroPackId,
        bossPackId: _bossPackId,
        muted: _sound.muted,
      ),
    );
  }

  void _startRun() {
    setState(() {
      _paused = false;
      _phase = GamePhase.running;
      _scrollDist = 0;
      _runTime = 0;
      _laneTarget = 0.0;
      _laneLerp = 0.0;
      _laneTilt = 0.0;
      _stage = 0;
      _goodHits = 0;
      _evoPop = 0;
      _flashAlpha = 0;
      _shakeTime = 0;
      _bossApproach = 0;
      _clashTimer = 0;
      _clashNextImpact = 0;
      _clashCount = 0;
      _dustPuffs.clear();
      _impactStars.clear();
      _particles.clear();
      _confetti.clear();
      for (var i = 0; i < 5; i++) {
        _slotResults[i] = null;
      }
      _generateGates();
    });
  }

  void _generateGates() {
    _gates.clear();
    var prevGreenLeft = _rng.nextBool();
    var streak = 1;
    for (var i = 0; i < _totalGates; i++) {
      var greenLeft = _rng.nextBool();
      if (greenLeft == prevGreenLeft && streak >= 2) {
        greenLeft = !prevGreenLeft;
      }
      streak = (greenLeft == prevGreenLeft) ? streak + 1 : 1;
      prevGreenLeft = greenLeft;

      _gates.add(GateRow(
        index: i,
        worldZ: _firstGateZ + i * _gateGapZ,
        greenOnLeft: greenLeft,
      ));
    }
  }

  void _setLane(double target) {
    if (_phase != GamePhase.running || _paused) return;
    if (target != _laneTarget) {
      _laneTarget = target;
      _sound.playSwipe();
    }
  }

  void _onTick(Duration elapsed) {
    final dtRaw = _lastElapsed == Duration.zero
        ? 0.016
        : (elapsed - _lastElapsed).inMicroseconds / 1e6;
    _lastElapsed = elapsed;
    final dt = dtRaw.clamp(0.001, 0.05);

    if (_loading || _paused) return;

    _runTime += dt;

    if (_phase == GamePhase.home) {
      _scrollDist += dt * 0.42;
      _laneLerp = 0.5 + math.sin(_runTime * 0.9) * 0.35;
    } else if (_phase == GamePhase.running) {
      final speed = 1.48 + _goodHits * 0.05;
      _scrollDist += dt * speed;

      // Smooth slide between left (0.0 -> x=28%) and right (1.0 -> x=72%)
      final diff = _laneTarget - _laneLerp;
      _laneLerp += diff * math.min(1.0, dt * 13.5);
      _laneTilt += (diff * 0.16 - _laneTilt) * math.min(1.0, dt * 14.0);

      // Check gate passes (player line at relZ = 1.0)
      for (final gate in _gates) {
        if (!gate.passed && (_scrollDist + 1.0) >= gate.worldZ) {
          _handleGatePass(gate);
        }
      }

      // After Gate 5, grow boss during final approach to clash
      final lastGateZ = _gates.last.worldZ;
      const approachSpan = 2.0;
      if (_scrollDist + 1.0 > lastGateZ) {
        final prog = ((_scrollDist + 1.0 - lastGateZ) / approachSpan)
            .clamp(0.0, 1.0);
        _bossApproach = prog * prog;
        if (prog >= 1.0) {
          _enterClash();
        }
      }
    } else if (_phase == GamePhase.clash) {
      _clashTimer += dt;
      _laneLerp += (0.5 - _laneLerp) * math.min(1.0, dt * 12.0);
      _laneTilt *= 0.85;

      if (_clashTimer >= _clashNextImpact) {
        _clashNextImpact = _clashTimer + 0.22;
        _spawnClashEffects();
        _sound.playClash(_clashCount++);
        _shakeTime = 0.14;
      }

      if (_clashTimer >= _clashDuration) {
        _finishClash();
      }
    }

    // Decay visual effects
    if (_evoPop > 0) _evoPop = math.max(0.0, _evoPop - dt * 3.2);
    if (_flashAlpha > 0) _flashAlpha = math.max(0.0, _flashAlpha - dt * 1.4);

    if (_shakeTime > 0) {
      _shakeTime = math.max(0.0, _shakeTime - dt);
      final mag = 6.5 * (_shakeTime / 0.22).clamp(0.0, 1.0);
      _shakeX = (_rng.nextDouble() * 2 - 1) * mag;
      _shakeY = (_rng.nextDouble() * 2 - 1) * mag * 0.7;
    } else {
      _shakeX = 0;
      _shakeY = 0;
    }

    // Update particles
    for (var i = _particles.length - 1; i >= 0; i--) {
      final p = _particles[i];
      p.life += dt;
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.vy += 280 * dt;
      if (p.life >= p.maxLife) _particles.removeAt(i);
    }

    for (var i = _dustPuffs.length - 1; i >= 0; i--) {
      final d = _dustPuffs[i];
      d.life += dt;
      d.x += d.vx * dt;
      d.y += d.vy * dt;
      d.r += 22 * dt;
      if (d.life >= d.maxLife) _dustPuffs.removeAt(i);
    }

    for (var i = _impactStars.length - 1; i >= 0; i--) {
      final s = _impactStars[i];
      s.life += dt;
      s.rot += s.vRot * dt;
      if (s.life >= s.maxLife) _impactStars.removeAt(i);
    }

    for (final cf in _confetti) {
      cf.x += cf.vx * dt + math.sin(_runTime * 4 + cf.rot) * 18 * dt;
      cf.y += cf.vy * dt;
      cf.rot += cf.vRot * dt;
      if (cf.y > _viewportSize.height + 20) {
        cf.y = -18;
        cf.x = _rng.nextDouble() * _viewportSize.width;
      }
    }

    if (mounted) setState(() {});
  }

  void _handleGatePass(GateRow gate) {
    gate.passed = true;
    final onLeft = _laneLerp < 0.5;
    final isGood = onLeft == gate.greenOnLeft;
    gate.choseGood = isGood;
    _slotResults[gate.index] = isGood;

    final hero = _heroPack!;
    final px =
        _viewportSize.width * (0.28 + (0.72 - 0.28) * _laneLerp);
    final py = _viewportSize.height * 0.72;

    if (isGood) {
      _goodHits++;
      _stage = math.min(5, _stage + 1);
      _evoPop = 1.0;
      _flashColor = hero.greenColor;
      _flashAlpha = 0.22;
      _sound.playLevelUp(_stage);
      _spawnBurst(px, py, hero.greenColor, 16);
    } else {
      _stage = math.max(0, _stage - 1);
      _flashColor = hero.redColor;
      _flashAlpha = 0.26;
      _shakeTime = 0.22;
      _sound.playHazard();
      _spawnBurst(px, py, hero.redColor, 16);
    }
  }

  void _enterClash() {
    _phase = GamePhase.clash;
    _clashTimer = 0;
    _clashNextImpact = 0;
    _spawnClashEffects();
    _sound.playClash(_clashCount++);
    _shakeTime = 0.18;
  }

  void _finishClash() {
    final required = _heroPack?.winRequiredGoodGates ?? 5;
    final won = _goodHits >= required;
    _phase = won ? GamePhase.win : GamePhase.lose;
    if (won) {
      _sound.playWin();
      _spawnConfetti();
    } else {
      _sound.playLose();
    }
  }

  void _spawnBurst(double x, double y, Color color, int count) {
    for (var i = 0; i < count; i++) {
      final ang = _rng.nextDouble() * math.pi * 2;
      final spd = 70 + _rng.nextDouble() * 170;
      _particles.add(BurstParticle(
        x: x,
        y: y,
        vx: math.cos(ang) * spd,
        vy: math.sin(ang) * spd - 40,
        r: 4 + _rng.nextDouble() * 5,
        maxLife: 0.42 + _rng.nextDouble() * 0.25,
        color: i.isEven ? color : Colors.white,
      ));
    }
  }

  void _spawnClashEffects() {
    final cx = _viewportSize.width * 0.5;
    final cy = _viewportSize.height * 0.68;
    for (var i = 0; i < 4; i++) {
      final ang = _rng.nextDouble() * math.pi * 2;
      final rad = 16 + _rng.nextDouble() * 44;
      _dustPuffs.add(DustPuff(
        x: cx + math.cos(ang) * rad,
        y: cy + math.sin(ang) * rad * 0.65,
        vx: math.cos(ang) * (24 + _rng.nextDouble() * 45),
        vy: -16 + math.sin(ang) * 26,
        r: 20 + _rng.nextDouble() * 24,
        maxLife: 0.55 + _rng.nextDouble() * 0.28,
        color: i.isEven ? Colors.white : const Color(0xFFE5E7EB),
      ));
    }
    const colors = [
      Color(0xFFFDE047),
      Color(0xFFF97316),
      Color(0xFFFFFFFF),
    ];
    for (var i = 0; i < 2; i++) {
      final ang = _rng.nextDouble() * math.pi * 2;
      final rad = 22 + _rng.nextDouble() * 46;
      _impactStars.add(ImpactStar(
        x: cx + math.cos(ang) * rad,
        y: cy + math.sin(ang) * rad * 0.65,
        rot: _rng.nextDouble() * math.pi,
        vRot: (_rng.nextBool() ? 1 : -1) * (4 + _rng.nextDouble() * 4),
        size: 16 + _rng.nextDouble() * 14,
        maxLife: 0.38 + _rng.nextDouble() * 0.16,
        color: colors[_rng.nextInt(colors.length)],
      ));
    }
  }

  void _spawnConfetti() {
    _confetti.clear();
    const palette = [
      Color(0xFF19BE4B),
      Color(0xFFF5C418),
      Color(0xFFF43B2E),
      Color(0xFF38BDF8),
      Colors.white,
    ];
    for (var i = 0; i < 95; i++) {
      _confetti.add(ConfettiPiece(
        x: _rng.nextDouble() * _viewportSize.width,
        y: -20 - _rng.nextDouble() * _viewportSize.height * 0.5,
        vx: (_rng.nextDouble() - 0.5) * 90,
        vy: 120 + _rng.nextDouble() * 190,
        w: 6 + _rng.nextDouble() * 7,
        h: 4 + _rng.nextDouble() * 5,
        rot: _rng.nextDouble() * math.pi * 2,
        vRot: (_rng.nextDouble() - 0.5) * 9,
        color: palette[i % palette.length],
      ));
    }
  }

  Future<void> _openCharacterMenu() async {
    final wasRunning = _phase == GamePhase.running;
    if (wasRunning) setState(() => _paused = true);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CharacterMenuSheet(
        repository: _repository,
        packs: _packs,
        selectedHeroPackId: _heroPackId,
        selectedBossPackId: _bossPackId,
        onChanged: (updated, heroId, bossId) async {
          _packs = updated;
          _heroPackId = heroId;
          _bossPackId = bossId;
          await _reloadActiveImages();
          await _persistSettings();
          if (mounted) setState(() {});
        },
      ),
    );

    if (mounted) {
      setState(() {
        if (wasRunning) _paused = false;
      });
    }
  }

  Future<void> _openPauseMenu() async {
    if (_phase == GamePhase.running) {
      setState(() => _paused = true);
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text(
            'Paused',
            style: TextStyle(fontWeight: FontWeight.w900),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  _sound.muted
                      ? Icons.volume_off_rounded
                      : Icons.volume_up_rounded,
                ),
                title: Text(_sound.muted ? 'Sound: Off' : 'Sound: On'),
                onTap: () async {
                  _sound.setMuted(!_sound.muted);
                  await _persistSettings();
                  setDialogState(() {});
                  setState(() {});
                },
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    setState(() => _paused = false);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF19BE4B),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('Resume'),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _openCharacterMenu();
                  },
                  child: const Text('Change Character'),
                ),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  setState(() {
                    _paused = false;
                    _phase = GamePhase.home;
                    _stage = 0;
                    _bossApproach = 0;
                  });
                },
                child: const Text('Home Screen'),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted && _paused) {
      setState(() => _paused = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: Color(0xFFA6A19C),
        body: Center(
          child: CircularProgressIndicator(color: Color(0xFFF5C418)),
        ),
      );
    }

    final hero = _heroPack!;
    final boss = _bossPack!;
    final previewStageKey = 'stage_${_stage.clamp(0, 5)}';
    final heroPreviewBytes = hero.sprites[previewStageKey];
    final bossPreviewBytes = boss.sprites['boss'];

    return Scaffold(
      backgroundColor: const Color(0xFFA6A19C),
      body: LayoutBuilder(
        builder: (context, constraints) {
          _viewportSize = Size(constraints.maxWidth, constraints.maxHeight);
          final w = _viewportSize.width;
          final h = _viewportSize.height;

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              if (_phase != GamePhase.running || _paused) return;
              _setLane(details.localPosition.dx < w * 0.5 ? 0.0 : 1.0);
            },
            onHorizontalDragStart: (details) {
              _dragStartX = details.localPosition.dx;
              _didSwipe = false;
            },
            onHorizontalDragUpdate: (details) {
              if (_phase != GamePhase.running || _paused || _didSwipe) return;
              final startX = _dragStartX ?? details.localPosition.dx;
              final dx = details.localPosition.dx - startX;
              if (dx.abs() > 22) {
                _didSwipe = true;
                _setLane(dx < 0 ? 0.0 : 1.0);
              }
            },
            onHorizontalDragEnd: (_) {
              _dragStartX = null;
              _didSwipe = false;
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                // 1. Minimalist Studio Road, Borders, Dashes, Gates, Boss & Player
                CustomPaint(
                  painter: GateRunnerPainter(
                    GameRenderSnapshot(
                      phase: _phase,
                      scrollDist: _scrollDist,
                      runTime: _runTime,
                      laneLerp: _laneLerp,
                      laneTilt: _laneTilt,
                      stage: _stage,
                      evoPop: _evoPop,
                      flashAlpha: _flashAlpha,
                      flashColor: _flashColor,
                      shakeX: _shakeX,
                      shakeY: _shakeY,
                      bossApproach: _bossApproach,
                      clashTimer: _clashTimer,
                      greenGateColor: hero.greenColor,
                      redGateColor: hero.redColor,
                      gates: _gates,
                      heroStages: _heroImages,
                      bossImage: _bossImage,
                      goodItemImage: _goodItemImage,
                      badItemImage: _badItemImage,
                      dustPuffs: _dustPuffs,
                      impactStars: _impactStars,
                      particles: _particles,
                      confetti: _confetti,
                    ),
                  ),
                ),

                // 2. Top 5 Mystery Slots (y = 6%..14.5%)
                if (_phase == GamePhase.running || _phase == GamePhase.clash)
                  Positioned(
                    top: h * 0.06,
                    left: w * 0.05,
                    right: w * 0.05,
                    height: h * 0.085,
                    child: MysterySlotRow(
                      slotResults: _slotResults,
                      goodItemBytes: hero.sprites['good_item'],
                      badItemBytes: hero.sprites['bad_item'],
                    ),
                  ),

                // 3. Borderless Side Character Previews (y = 16%..41%)
                // Upper-left: Player current evolution stage (x = 2%..28%)
                if ((_phase == GamePhase.running ||
                        _phase == GamePhase.clash ||
                        _phase == GamePhase.home) &&
                    heroPreviewBytes != null)
                  Positioned(
                    top: h * 0.16,
                    left: w * 0.02,
                    width: w * 0.26,
                    height: h * 0.25,
                    child: IgnorePointer(
                      child: Image.memory(
                        _phase == GamePhase.home
                            ? (hero.sprites['stage_5'] ?? heroPreviewBytes)
                            : heroPreviewBytes,
                        fit: BoxFit.contain,
                        alignment: Alignment.bottomCenter,
                        gaplessPlayback: true,
                      ),
                    ),
                  ),

                // Upper-right: Boss sprite (x = 72%..98%)
                if ((_phase == GamePhase.running ||
                        _phase == GamePhase.clash ||
                        _phase == GamePhase.home) &&
                    bossPreviewBytes != null)
                  Positioned(
                    top: h * 0.16,
                    right: w * 0.02,
                    width: w * 0.26,
                    height: h * 0.25,
                    child: IgnorePointer(
                      child: Image.memory(
                        bossPreviewBytes,
                        fit: BoxFit.contain,
                        alignment: Alignment.bottomCenter,
                        gaplessPlayback: true,
                      ),
                    ),
                  ),

                // 4. Tiny subtle semi-transparent Pause/Menu button (34x34) top-right
                Positioned(
                  top: math.max(8.0, MediaQuery.of(context).padding.top + 4.0),
                  right: 8,
                  child: SizedBox(
                    width: 34,
                    height: 34,
                    child: Material(
                      color: Colors.black.withValues(alpha: 0.22),
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _openPauseMenu,
                        child: const Icon(
                          Icons.pause_rounded,
                          color: Colors.white,
                          size: 19,
                        ),
                      ),
                    ),
                  ),
                ),

                // 5. Minimal Home Overlay
                if (_phase == GamePhase.home) _buildHomeOverlay(hero, boss),

                // 6. Clean Win / Lose End Screen (Strictly NO memes)
                if (_phase == GamePhase.win || _phase == GamePhase.lose)
                  _buildResultOverlay(hero, boss),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildHomeOverlay(CharacterPack hero, CharacterPack boss) {
    return SafeArea(
      child: Column(
        children: [
          const SizedBox(height: 22),
          const Text(
            'GATE EVOLUTION\nRUNNER',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 28,
              height: 1.05,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.6,
              color: Colors.white,
              shadows: [
                Shadow(
                  color: Color(0x55000000),
                  blurRadius: 10,
                  offset: Offset(0, 3),
                ),
              ],
            ),
          ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 0, 28, 30),
            child: Column(
              children: [
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _startRun,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF19BE4B),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      elevation: 4,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.2,
                      ),
                    ),
                    child: const Text('PLAY'),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _openCharacterMenu,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF1F2937),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      elevation: 2,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    child: Text('Characters · ${hero.name} vs ${boss.bossName}'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResultOverlay(CharacterPack hero, CharacterPack boss) {
    final won = _phase == GamePhase.win;
    final accent = won ? const Color(0xFF19BE4B) : const Color(0xFFF43B2E);
    final finalHeroBytes = hero.sprites['stage_${_stage.clamp(0, 5)}'];

    return Container(
      color: Colors.black.withValues(alpha: 0.36),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 24,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                won
                    ? 'STAGE $_stage ACHIEVED'
                    : 'NEED ${hero.winRequiredGoodGates} / $_totalGates GATES',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.6,
                  color: accent,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              won ? 'YOU WIN!' : 'YOU LOSE!',
              style: TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w900,
                color: accent,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              won
                  ? '${hero.name} defeated ${boss.bossName}!'
                  : '${boss.bossName} won the clash.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Color(0xFF4B5563),
              ),
            ),
            if (finalHeroBytes != null) ...[
              const SizedBox(height: 14),
              SizedBox(
                height: 100,
                child: Image.memory(finalHeroBytes, fit: BoxFit.contain),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              'Good Gates: $_goodHits / $_totalGates   ·   Stage $_stage',
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF1F2937),
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _startRun,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF19BE4B),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                child: const Text('Play Again'),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: _openCharacterMenu,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF1F2937),
                  side: const BorderSide(color: Color(0xFFCBD5E1), width: 1.5),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                child: const Text('Change Character'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
