import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'data/species_guide.dart';
import 'l10n/app_strings.dart';
import 'native/lyrebird_engine.dart';
import 'visuals/galaxy_visualizer.dart';
import 'visuals/spectrogram_visualizer.dart';
import 'visuals/voice_palette.dart';
import 'widgets/species_info_view.dart';
import 'widgets/species_picker_sheet.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Color(0xFFF4F8F2),
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );
  runApp(const LyrebirdApp());
}

class LyrebirdApp extends StatelessWidget {
  const LyrebirdApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '琴鸟晨鸣 · Lyrebird',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.light().copyWith(
        scaffoldBackgroundColor: const Color(0xFFF4F8F2),
        colorScheme: const ColorScheme.light(
          primary: Color(0xFF6BB86B),
          secondary: Color(0xFF4C9E50),
          surface: Color(0xFFFFFFFF),
        ),
      ),
      home: const LyrebirdHomePage(),
    );
  }
}

enum _AppTab { radio, species }

enum _VisualMode { galaxy, spectrogram, info }

class _SingingBird {
  final int tag;
  final int speciesIdx;
  final bool active;

  const _SingingBird({
    required this.tag,
    required this.speciesIdx,
    required this.active,
  });

  @override
  bool operator ==(Object other) =>
      other is _SingingBird &&
      other.tag == tag &&
      other.speciesIdx == speciesIdx &&
      other.active == active;

  @override
  int get hashCode => Object.hash(tag, speciesIdx, active);
}

class LyrebirdHomePage extends StatefulWidget {
  const LyrebirdHomePage({super.key});

  @override
  State<LyrebirdHomePage> createState() => _LyrebirdHomePageState();
}

class _LyrebirdHomePageState extends State<LyrebirdHomePage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const MethodChannel _playbackChannel = MethodChannel(
    'lyrebird/playback_service',
  );

  final GalaxyState _galaxy = GalaxyState();
  final SpectrogramState _spectrogram = SpectrogramState();
  final math.Random _rng = math.Random();
  final Set<int> _favorites = <int>{};

  // Dedicated repaint notifier so 60fps canvas updates NEVER rebuild the whole page
  final ValueNotifier<int> _visualTick = ValueNotifier<int>(0);
  final ValueNotifier<List<_SingingBird>> _singingNow =
      ValueNotifier<List<_SingingBird>>(const []);
  final Map<int, ({int tag, DateTime lastSeen})> _singingHold = {};
  static const Duration _singingHoldDuration = Duration(milliseconds: 2600);

  LyrebirdEngine? _engine;
  List<SpeciesEntry> _species = const [];
  List<SpeciesGuideEntry> _guides = const [];
  String? _error;

  late AppLang _lang;
  late final Ticker _ticker;
  final PageController _stagePageController = PageController();
  Duration _lastTick = Duration.zero;
  Size _canvasSize = const Size(360, 400);

  _AppTab _tab = _AppTab.radio;
  _VisualMode _visualMode = _VisualMode.galaxy;
  int _speciesSlot = 1;
  int _flockSize = 12;
  bool _isEnabled = false;
  int _rosterSize = 24;
  bool _sheetOpen = false;

  AppStrings get _t => AppStrings(_lang);

  @override
  void initState() {
    super.initState();
    final sysLocale = ui.PlatformDispatcher.instance.locale;
    _lang = sysLocale.languageCode.toLowerCase().startsWith('zh')
        ? AppLang.zh
        : AppLang.en;
    WidgetsBinding.instance.addObserver(this);
    _initEngine();
    _loadGuides();
    _ticker = createTicker(_onTick)..start();
  }

  Future<void> _loadGuides() async {
    try {
      final list = await SpeciesGuideStore.load();
      if (mounted) {
        setState(() => _guides = list);
      }
    } catch (_) {}
  }

  Future<void> _syncBackgroundService() async {
    try {
      if (_isEnabled) {
        final isRadio = _tab == _AppTab.radio;
        final sp = _currentSpecies;
        final title = isRadio
            ? _t.radioTitle
            : (sp != null
                  ? '#${sp.slot} ${sp.primaryName(_t.isZh)}'
                  : _t.tabSpecies);
        final sub = isRadio
            ? _t.flockSizeLabel(_flockSize)
            : (sp?.secondaryName(_t.isZh) ?? '');
        await _playbackChannel.invokeMethod('start', {
          'title': title,
          'subtitle': sub,
        });
      } else {
        await _playbackChannel.invokeMethod('stop');
      }
    } catch (_) {}
  }

  void _initEngine() {
    try {
      final eng = LyrebirdEngine.instance;
      eng.init();
      eng.setVolume(1.0);
      eng.setSlot(0);
      eng.setEnabled(false);
      _engine = eng;
      _species = eng.getAllSpecies();
      setState(() {
        _isEnabled = false;
        _rosterSize = eng.rosterSize;
      });
    } catch (e) {
      setState(() {
        _error = _t.nativeLoadError(e);
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final eng = _engine;
    if (eng == null) return;
    if (state == AppLifecycleState.resumed && _isEnabled) {
      eng.setEnabled(true);
      eng.start();
    } else if (state == AppLifecycleState.detached) {
      eng.setEnabled(false);
      eng.stop();
      _playbackChannel.invokeMethod('stop').catchError((_) {});
    }
  }

  void _onTick(Duration elapsed) {
    final dtSec = _lastTick == Duration.zero
        ? 0.016
        : (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;

    // Skip all canvas work while paused or while a modal sheet is scrolling
    if (!_isEnabled || _sheetOpen) return;

    final eng = _engine;
    if (eng == null) return;

    final voices = eng.snapshot();
    final isRadio = _tab == _AppTab.radio;
    final roster = eng.rosterSize;
    _rosterSize = roster;

    if (_visualMode != _VisualMode.info) {
      _galaxy.step(dtSec, voices, isRadio, roster, _canvasSize);
      _spectrogram.step(dtSec, voices, isRadio, roster);
      _visualTick.value++;
    }

    if (isRadio) {
      final now = DateTime.now();
      final activeSpecies = <int>{};
      for (final v in voices) {
        if (v.env > 0.02 && v.speciesIdx >= 0) {
          activeSpecies.add(v.speciesIdx);
          _singingHold[v.speciesIdx] = (tag: v.tag, lastSeen: now);
        }
      }
      _singingHold.removeWhere(
        (_, info) => now.difference(info.lastSeen) > _singingHoldDuration,
      );
      final next = _singingHold.entries
          .map(
            (e) => _SingingBird(
              tag: e.value.tag,
              speciesIdx: e.key,
              active: activeSpecies.contains(e.key),
            ),
          )
          .toList(growable: false);
      if (!_singingListEquals(_singingNow.value, next)) {
        _singingNow.value = next;
      }
    } else if (_singingNow.value.isNotEmpty || _singingHold.isNotEmpty) {
      _clearSingingNow();
    }
  }

  void _clearSingingNow() {
    _singingHold.clear();
    if (_singingNow.value.isNotEmpty) {
      _singingNow.value = const [];
    }
  }

  static bool _singingListEquals(List<_SingingBird> a, List<_SingingBird> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _stagePageController.dispose();
    _visualTick.dispose();
    _singingNow.dispose();
    _playbackChannel.invokeMethod('stop').catchError((_) {});
    _engine?.stop();
    super.dispose();
  }

  void _setVisualMode(_VisualMode mode) {
    if (_visualMode == mode) return;
    HapticFeedback.selectionClick();
    setState(() => _visualMode = mode);
    if (_stagePageController.hasClients) {
      _stagePageController.animateToPage(
        mode.index,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _switchTab(_AppTab nextTab) {
    if (_tab == nextTab) return;
    final eng = _engine;
    if (eng == null) return;
    HapticFeedback.selectionClick();
    if (nextTab == _AppTab.radio) {
      eng.setSlot(0);
    } else {
      eng.setSlot(_speciesSlot);
      eng.setSolo(true);
    }
    _galaxy.reset();
    _spectrogram.reset();
    _clearSingingNow();
    final needResetToGalaxy =
        nextTab == _AppTab.radio && _visualMode == _VisualMode.info;
    setState(() {
      _tab = nextTab;
      if (needResetToGalaxy) {
        _visualMode = _VisualMode.galaxy;
      }
      _rosterSize = eng.rosterSize;
    });
    if (needResetToGalaxy && _stagePageController.hasClients) {
      _stagePageController.jumpToPage(0);
    }
    _syncBackgroundService();
  }

  void _selectSpeciesSlot(int slot, {bool autoPlay = false}) {
    if (_species.isEmpty) return;
    final eng = _engine;
    if (eng == null) return;
    final count = _species.length;
    final wrapped = ((slot - 1) % count + count) % count + 1;
    HapticFeedback.selectionClick();
    _speciesSlot = wrapped;
    eng.setSlot(wrapped);
    eng.setSolo(true);
    var enabledNow = _isEnabled;
    if (autoPlay && !enabledNow) {
      eng.setEnabled(true);
      if (eng.start()) {
        enabledNow = true;
      }
    }
    _galaxy.reset();
    _spectrogram.reset();
    _clearSingingNow();
    setState(() {
      _tab = _AppTab.species;
      _isEnabled = enabledNow;
      _rosterSize = eng.rosterSize;
    });
    _syncBackgroundService();
  }

  void _stepSpecies(int delta) {
    _selectSpeciesSlot(_speciesSlot + delta);
  }

  void _randomSpecies() {
    if (_species.isEmpty) return;
    _selectSpeciesSlot(1 + _rng.nextInt(_species.length));
  }

  void _refreshRadioFlock() {
    final eng = _engine;
    if (eng == null) return;
    HapticFeedback.selectionClick();
    eng.setSlot(0);
    _galaxy.reset();
    _spectrogram.reset();
    _clearSingingNow();
    setState(() {
      _rosterSize = eng.rosterSize;
    });
  }

  final GlobalKey _flockBtnKey = GlobalKey();
  static const List<int> _flockOptions = [2, 4, 6, 8, 12];

  void _setFlockSize(int next) {
    final eng = _engine;
    if (eng == null) return;
    HapticFeedback.selectionClick();
    eng.setFlockSize(next);
    _galaxy.reset();
    _spectrogram.reset();
    _clearSingingNow();
    setState(() {
      _flockSize = next;
      _rosterSize = eng.rosterSize;
    });
    _syncBackgroundService();
  }

  Future<void> _showFlockSizeMenu() async {
    final box = _flockBtnKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final btnTopLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
    final btnCenterX = btnTopLeft.dx + box.size.width * 0.5;
    final bottomAnchor = overlay.size.height - btnTopLeft.dy + 10.0;
    const double menuWidth = 144.0;
    final left = (btnCenterX - menuWidth * 0.5).clamp(
      16.0,
      overlay.size.width - menuWidth - 16.0,
    );

    HapticFeedback.selectionClick();
    final chosen = await showGeneralDialog<int>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'flock_size',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (dialogCtx, _, __) {
        return Stack(
          children: [
            Positioned(
              left: left,
              bottom: bottomAnchor,
              width: menuWidth,
              child: Material(
                color: Colors.white,
                elevation: 10,
                shadowColor: const Color(0x24264B28),
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFD8E6D4)),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: _flockOptions.map((n) {
                      final selected = n == _flockSize;
                      return InkWell(
                        onTap: () => Navigator.of(dialogCtx).pop(n),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          height: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          color: selected
                              ? const Color(0xFFEAF5E7)
                              : Colors.transparent,
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _t.flockOptionLabel(n),
                                  style: TextStyle(
                                    color: selected
                                        ? const Color(0xFF2F7A33)
                                        : const Color(0xFF263828),
                                    fontSize: 13,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                              if (selected)
                                const Icon(
                                  Icons.check_rounded,
                                  color: Color(0xFF55A858),
                                  size: 16,
                                ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
            ),
          ],
        );
      },
      transitionBuilder: (_, anim, __, child) {
        final curved = CurvedAnimation(
          parent: anim,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.03),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );
    if (chosen != null && chosen != _flockSize) {
      _setFlockSize(chosen);
    }
  }

  void _togglePlayPause() {
    final eng = _engine;
    if (eng == null) return;
    HapticFeedback.lightImpact();
    final next = !_isEnabled;
    eng.setEnabled(next);
    if (next) {
      final ok = eng.start();
      if (!ok) {
        setState(() => _error = _t.audioStartError());
        return;
      }
    } else {
      _clearSingingNow();
    }
    setState(() {
      _isEnabled = next;
    });
    _syncBackgroundService();
  }

  void _toggleLanguage() {
    HapticFeedback.selectionClick();
    setState(() {
      _lang = _lang == AppLang.zh ? AppLang.en : AppLang.zh;
    });
    _syncBackgroundService();
  }

  void _toggleFavorite(int speciesIdx) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_favorites.contains(speciesIdx)) {
        _favorites.remove(speciesIdx);
      } else {
        _favorites.add(speciesIdx);
      }
    });
  }

  Future<void> _openCurrentFlockSheet() async {
    final eng = _engine;
    if (eng == null || _species.isEmpty) return;
    HapticFeedback.selectionClick();
    final indices = eng.getRosterSpecies();
    final flock = [
      for (final idx in indices)
        if (idx >= 0 && idx < _species.length) _species[idx],
    ];
    _sheetOpen = true;
    final chosen = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CurrentFlockSheet(flock: flock, strings: _t),
    );
    _sheetOpen = false;
    if (chosen != null) {
      _selectSpeciesSlot(chosen);
    }
  }

  Future<void> _openSpeciesPicker() async {
    if (_species.isEmpty) return;
    HapticFeedback.selectionClick();
    _sheetOpen = true;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SpeciesPickerSheet(
        species: _species,
        currentSlot: _speciesSlot,
        strings: _t,
        favorites: _favorites,
        onToggleFavorite: _toggleFavorite,
        onSelectSlot: (slot) => _selectSpeciesSlot(slot, autoPlay: true),
      ),
    );
    _sheetOpen = false;
  }

  SpeciesEntry? get _currentSpecies {
    final idx = _speciesSlot - 1;
    if (idx >= 0 && idx < _species.length) return _species[idx];
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final isRadio = _tab == _AppTab.radio;
    final sp = _currentSpecies;
    final showInfoView =
        !isRadio && _visualMode == _VisualMode.info && sp != null;
    // Always keep the morning watercolor backdrop visible:
    // - Paused: clear full artwork with soft upper/lower fade
    // - Playing Galaxy/Spec or Info view: frosted BackdropFilter blur + light mist
    //   strictly behind the foreground content so beads, contours & text stay crisp
    final double blurSigma = showInfoView ? 14.0 : (_isEnabled ? 9.5 : 0.0);
    final double veilOpacity = showInfoView ? 0.62 : (_isEnabled ? 0.36 : 0.0);

    return Scaffold(
      backgroundColor: const Color(0xFFF4F8F2),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Persistent full-screen morning watercolor backdrop
          IgnorePointer(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.asset(
                  'assets/images/paused_bg.jpg',
                  fit: BoxFit.cover,
                  alignment: Alignment.center,
                ),
                // Deeper top fade so dense upper foliage stays airy & unobtrusive,
                // opening up around the center bird and landing cleanly at the bottom
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [0.0, 0.14, 0.34, 0.52, 0.68, 0.84, 1.0],
                      colors: [
                        Color(0xFFF4F8F2),
                        Color(0xECF4F8F2),
                        Color(0x9EF4F8F2),
                        Color(0x28F4F8F2),
                        Color(0x00F4F8F2),
                        Color(0xE0F4F8F2),
                        Color(0xFFF4F8F2),
                      ],
                    ),
                  ),
                ),
                // Frosted glass backdrop when foreground content (galaxy/spec/info) is shown
                TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: blurSigma),
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOut,
                  builder: (context, sigma, _) {
                    if (sigma <= 0.1) return const SizedBox.shrink();
                    return ClipRect(
                      child: BackdropFilter(
                        filter: ui.ImageFilter.blur(
                          sigmaX: sigma,
                          sigmaY: sigma,
                        ),
                        child: const SizedBox.expand(),
                      ),
                    );
                  },
                ),
                // Smooth misty tint layered over the blurred backdrop
                AnimatedOpacity(
                  opacity: veilOpacity,
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOut,
                  child: const ColoredBox(color: Color(0xFFF4F8F2)),
                ),
              ],
            ),
          ),

          SafeArea(child: _error != null ? _buildError() : _buildBody()),
        ],
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Color(0xFF55A858), size: 44),
            const SizedBox(height: 16),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF3E5240), fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    final t = _t;
    final isRadio = _tab == _AppTab.radio;
    final sp = _currentSpecies;
    final isFav = sp != null && _favorites.contains(sp.speciesIdx);
    final guide =
        (sp != null && sp.speciesIdx >= 0 && sp.speciesIdx < _guides.length)
        ? _guides[sp.speciesIdx]
        : null;
    return Column(
      children: [
        // 1. Frameless top bar: view switcher on left, language on right
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 10, 18, 4),
          child: Row(
            children: [
              _FramelessViewTabs(
                mode: _visualMode,
                showInfoTab: !isRadio,
                galaxyLabel: t.viewGalaxy,
                specLabel: t.viewSpec,
                infoLabel: t.viewInfo,
                onChanged: _setVisualMode,
              ),
              const Spacer(),
              GestureDetector(
                onTap: _toggleLanguage,
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Text(
                    t.langToggle,
                    style: const TextStyle(
                      color: Color(0xFF6B806D),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        // 2. Full-bleed frameless swipeable visual stage (Galaxy / Spec / Wiki)
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: PageView(
                  controller: _stagePageController,
                  physics: const BouncingScrollPhysics(),
                  onPageChanged: (index) {
                    final nextMode =
                        _VisualMode.values[index.clamp(0, isRadio ? 1 : 2)];
                    if (_visualMode != nextMode) {
                      HapticFeedback.selectionClick();
                      setState(() => _visualMode = nextMode);
                    }
                  },
                  children: [
                    // Page 0: Galaxy
                    _buildCanvasPage(isGalaxy: true),
                    // Page 1: Spectrogram
                    _buildCanvasPage(isGalaxy: false),
                    // Page 2: Wiki (Solo tab only)
                    if (!isRadio && sp != null)
                      SpeciesInfoView(species: sp, guide: guide, strings: t),
                  ],
                ),
              ),

              // Live singing birds in Chorus tab (held 2.6s after phrase ends so they stay readable)
              if (isRadio && _isEnabled)
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: 12,
                  child: ValueListenableBuilder<List<_SingingBird>>(
                    valueListenable: _singingNow,
                    builder: (context, singing, _) {
                      if (singing.isEmpty) {
                        return const SizedBox.shrink();
                      }
                      return Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: singing.map((bird) {
                          final name =
                              _engine?.speciesNameLocalized(
                                bird.speciesIdx,
                                t.isZh,
                              ) ??
                              '';
                          if (name.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          final col = voiceColor(
                            bird.tag,
                            1.0,
                            true,
                            _rosterSize,
                          );
                          return GestureDetector(
                            onTap: () =>
                                _selectSpeciesSlot(bird.speciesIdx + 1),
                            child: AnimatedOpacity(
                              opacity: bird.active ? 1.0 : 0.76,
                              duration: const Duration(milliseconds: 240),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.88),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: bird.active
                                        ? col.withValues(alpha: 0.45)
                                        : const Color(0x223E5640),
                                    width: 1,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 7,
                                      height: 7,
                                      decoration: BoxDecoration(
                                        color: col,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      name,
                                      style: const TextStyle(
                                        color: Color(0xFF1F3121),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),

        // 3. Title row + unified list button on the right
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 6, 16, 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isRadio
                          ? t.radioTitle
                          : (sp != null
                                ? '#${sp.slot} ${sp.primaryName(t.isZh)}'
                                : ''),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF1B2B1D),
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.2,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      isRadio ? t.radioSub : (sp?.secondaryName(t.isZh) ?? ''),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF667B68),
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: isRadio ? t.currentFlockTooltip : t.playlistTooltip,
                onPressed: isRadio
                    ? _openCurrentFlockSheet
                    : _openSpeciesPicker,
                icon: const Icon(
                  Icons.format_list_bulleted_rounded,
                  color: Color(0xFF3D5640),
                  size: 25,
                ),
              ),
            ],
          ),
        ),

        // 4. Dedicated transport controls per tab
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
          child: isRadio
              ? _buildRadioControls(t)
              : _buildSpeciesControls(t, sp, isFav),
        ),

        // 5. Bottom frameless Chorus / Solo tab switcher (thumb-friendly)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _BottomFramelessTabs(
            tab: _tab,
            radioLabel: t.tabRadio,
            speciesLabel: t.tabSpecies,
            onChanged: _switchTab,
          ),
        ),
      ],
    );
  }

  Widget _buildCanvasPage({required bool isGalaxy}) {
    if (!_isEnabled) {
      return const SizedBox.expand();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: RepaintBoundary(
          child: LayoutBuilder(
            builder: (context, constraints) {
              _canvasSize = Size(constraints.maxWidth, constraints.maxHeight);
              return CustomPaint(
                size: _canvasSize,
                painter: isGalaxy
                    ? GalaxyPainter(_galaxy, repaint: _visualTick)
                    : SpectrogramPainter(_spectrogram, repaint: _visualTick),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildRadioControls(AppStrings t) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(
          width: 108,
          child: Align(
            alignment: Alignment.centerRight,
            child: Material(
              key: _flockBtnKey,
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                onTap: _showFlockSizeMenu,
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFFD5E4D1)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        t.flockSizeLabel(_flockSize),
                        style: const TextStyle(
                          color: Color(0xFF283B2A),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(
                        Icons.keyboard_arrow_up_rounded,
                        color: Color(0xFF55A858),
                        size: 16,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 16),
        _PlayCircleButton(isPlaying: _isEnabled, onTap: _togglePlayPause),
        const SizedBox(width: 16),
        SizedBox(
          width: 108,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                onTap: _refreshRadioFlock,
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFFD5E4D1)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.refresh_rounded,
                        color: Color(0xFF55A858),
                        size: 16,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        t.shuffleRoster,
                        style: const TextStyle(
                          color: Color(0xFF283B2A),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSpeciesControls(AppStrings t, SpeciesEntry? sp, bool isFav) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        IconButton(
          tooltip: t.randomTooltip,
          onPressed: _randomSpecies,
          icon: const Icon(
            Icons.shuffle_rounded,
            color: Color(0xFF637A65),
            size: 23,
          ),
        ),
        IconButton(
          tooltip: t.prevTooltip,
          onPressed: () => _stepSpecies(-1),
          icon: const Icon(
            Icons.skip_previous_rounded,
            color: Color(0xFF233825),
            size: 36,
          ),
        ),
        _PlayCircleButton(isPlaying: _isEnabled, onTap: _togglePlayPause),
        IconButton(
          tooltip: t.nextTooltip,
          onPressed: () => _stepSpecies(1),
          icon: const Icon(
            Icons.skip_next_rounded,
            color: Color(0xFF233825),
            size: 36,
          ),
        ),
        IconButton(
          onPressed: sp == null ? null : () => _toggleFavorite(sp.speciesIdx),
          icon: Icon(
            isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            color: isFav ? const Color(0xFFE56464) : const Color(0xFF637A65),
            size: 23,
          ),
        ),
      ],
    );
  }
}

class _CurrentFlockSheet extends StatelessWidget {
  const _CurrentFlockSheet({required this.flock, required this.strings});

  final List<SpeciesEntry> flock;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final t = strings;
    return DraggableScrollableSheet(
      initialChildSize: 0.62,
      minChildSize: 0.4,
      maxChildSize: 0.85,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: Color(0xFFFAFDF9),
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
            border: Border(top: BorderSide(color: Color(0xFFDCE7D8), width: 1)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFC9DAC6),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
                child: Row(
                  children: [
                    Text(
                      t.currentFlockTitle,
                      style: const TextStyle(
                        color: Color(0xFF1C2A1E),
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      t.speciesCountLabel(flock.length),
                      style: const TextStyle(
                        color: Color(0xFF6B7F6E),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFE4EEE1)),
              Expanded(
                child: ListView.builder(
                  controller: scrollController,
                  physics: const BouncingScrollPhysics(),
                  itemCount: flock.length,
                  itemExtent: 58,
                  itemBuilder: (context, index) {
                    final item = flock[index];
                    return InkWell(
                      onTap: () => Navigator.of(context).pop(item.slot),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: const BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: Color(0xFFECF3EA),
                              width: 1,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 48,
                              child: Text(
                                '#${item.slot}',
                                style: const TextStyle(
                                  color: Color(0xFF8CA08F),
                                  fontSize: 11.5,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.primaryName(t.isZh),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xFF1F3121),
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    item.secondaryName(t.isZh),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xFF7D9180),
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right_rounded,
                              color: Color(0xFF9AB09C),
                              size: 20,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PlayCircleButton extends StatelessWidget {
  const _PlayCircleButton({required this.isPlaying, required this.onTap});

  final bool isPlaying;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 66,
        height: 66,
        decoration: BoxDecoration(
          color: isPlaying ? const Color(0xFF5FB462) : const Color(0xFF7AC47C),
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF6BB86B).withValues(alpha: 0.34),
              blurRadius: 16,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Icon(
          isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
          color: Colors.white,
          size: 36,
        ),
      ),
    );
  }
}

class _BottomFramelessTabs extends StatelessWidget {
  const _BottomFramelessTabs({
    required this.tab,
    required this.radioLabel,
    required this.speciesLabel,
    required this.onChanged,
  });

  final _AppTab tab;
  final String radioLabel;
  final String speciesLabel;
  final ValueChanged<_AppTab> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _item(
          label: radioLabel,
          active: tab == _AppTab.radio,
          onTap: () => onChanged(_AppTab.radio),
        ),
        const SizedBox(width: 44),
        _item(
          label: speciesLabel,
          active: tab == _AppTab.species,
          onTap: () => onChanged(_AppTab.species),
        ),
      ],
    );
  }

  Widget _item({
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                color: active
                    ? const Color(0xFF1C2E1E)
                    : const Color(0xFF839685),
                fontSize: 15,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            const SizedBox(height: 5),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: active ? 20 : 0,
              height: 2.5,
              decoration: BoxDecoration(
                color: const Color(0xFF5FB462),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FramelessViewTabs extends StatelessWidget {
  const _FramelessViewTabs({
    required this.mode,
    required this.showInfoTab,
    required this.galaxyLabel,
    required this.specLabel,
    required this.infoLabel,
    required this.onChanged,
  });

  final _VisualMode mode;
  final bool showInfoTab;
  final String galaxyLabel;
  final String specLabel;
  final String infoLabel;
  final ValueChanged<_VisualMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _item(galaxyLabel, mode == _VisualMode.galaxy, () {
          onChanged(_VisualMode.galaxy);
        }),
        const SizedBox(width: 18),
        _item(specLabel, mode == _VisualMode.spectrogram, () {
          onChanged(_VisualMode.spectrogram);
        }),
        if (showInfoTab) ...[
          const SizedBox(width: 18),
          _item(infoLabel, mode == _VisualMode.info, () {
            onChanged(_VisualMode.info);
          }),
        ],
      ],
    );
  }

  Widget _item(String label, bool active, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                color: active
                    ? const Color(0xFF1F3421)
                    : const Color(0xFF889B8A),
                fontSize: 13.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            const SizedBox(height: 4),
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: active ? 14 : 0,
              height: 2,
              decoration: BoxDecoration(
                color: const Color(0xFF5FB462),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
