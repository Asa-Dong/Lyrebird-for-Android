import 'dart:ffi';
import 'package:ffi/ffi.dart';
import '../l10n/species_zh.dart';

final class _LbVoiceSnapshot extends Struct {
  @Float()
  external double f0;

  @Float()
  external double env;

  @Float()
  external double gx;

  @Float()
  external double gy;

  @Float()
  external double gz;

  @Int32()
  external int speciesIdx;

  @Uint8()
  external int tag;

  @Uint8()
  external int pad0;

  @Uint8()
  external int pad1;

  @Uint8()
  external int pad2;
}

class ActiveVoice {
  const ActiveVoice({
    required this.f0,
    required this.env,
    required this.gx,
    required this.gy,
    required this.gz,
    required this.speciesIdx,
    required this.tag,
  });

  final double f0;
  final double env;
  final double gx;
  final double gy;
  final double gz;
  final int speciesIdx;
  final int tag;
}

class SpeciesEntry {
  const SpeciesEntry({
    required this.slot,
    required this.speciesIdx,
    required this.nameEn,
    required this.nameZh,
    required this.syllables,
    required this.songs,
  });

  final int slot; // 1..SPECIES_COUNT
  final int speciesIdx; // 0..SPECIES_COUNT-1
  final String nameEn;
  final String nameZh;
  final int syllables;
  final int songs;

  String primaryName(bool isZh) => isZh ? nameZh : nameEn;
  String secondaryName(bool isZh) => isZh ? nameEn : nameZh;
}

class LyrebirdEngine {
  LyrebirdEngine._(this._lib) {
    _lbInit = _lib.lookupFunction<Int32 Function(), int Function()>('lb_init');
    _lbStart = _lib.lookupFunction<Int32 Function(), int Function()>(
      'lb_start',
    );
    _lbStop = _lib.lookupFunction<Void Function(), void Function()>('lb_stop');
    _lbDestroy = _lib.lookupFunction<Void Function(), void Function()>(
      'lb_destroy',
    );

    _lbSetSlot = _lib.lookupFunction<Void Function(Int32), void Function(int)>(
      'lb_set_slot',
    );
    _lbGetSlot = _lib.lookupFunction<Int32 Function(), int Function()>(
      'lb_get_slot',
    );
    _lbGetSlotCount = _lib.lookupFunction<Int32 Function(), int Function()>(
      'lb_get_slot_count',
    );
    _lbGetSpeciesCount = _lib.lookupFunction<Int32 Function(), int Function()>(
      'lb_get_species_count',
    );

    _lbGetLabel = _lib
        .lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>(
          'lb_get_label',
        );
    _lbGetSpeciesName = _lib
        .lookupFunction<
          Pointer<Utf8> Function(Int32),
          Pointer<Utf8> Function(int)
        >('lb_get_species_name');
    _lbGetSpeciesMeta = _lib
        .lookupFunction<
          Void Function(Int32, Pointer<Int32>, Pointer<Int32>),
          void Function(int, Pointer<Int32>, Pointer<Int32>)
        >('lb_get_species_meta');

    _lbSetMode = _lib.lookupFunction<Void Function(Int32), void Function(int)>(
      'lb_set_mode',
    );
    _lbGetMode = _lib.lookupFunction<Int32 Function(), int Function()>(
      'lb_get_mode',
    );

    _lbSetEnabled = _lib
        .lookupFunction<Void Function(Int32), void Function(int)>(
          'lb_set_enabled',
        );
    _lbGetEnabled = _lib.lookupFunction<Int32 Function(), int Function()>(
      'lb_get_enabled',
    );

    _lbSetFullPhysics = _lib
        .lookupFunction<Void Function(Int32), void Function(int)>(
          'lb_set_full_physics',
        );
    _lbGetFullPhysics = _lib.lookupFunction<Int32 Function(), int Function()>(
      'lb_get_full_physics',
    );

    _lbSetVolume = _lib
        .lookupFunction<Void Function(Float), void Function(double)>(
          'lb_set_volume',
        );
    _lbGetVolume = _lib.lookupFunction<Float Function(), double Function()>(
      'lb_get_volume',
    );

    _lbGetRosterSize = _lib.lookupFunction<Int32 Function(), int Function()>(
      'lb_get_roster_size',
    );
    _lbGetRosterSpecies = _lib
        .lookupFunction<
          Int32 Function(Pointer<Int32>, Int32),
          int Function(Pointer<Int32>, int)
        >('lb_get_roster_species');
    _lbSetFlockSize = _lib
        .lookupFunction<Void Function(Int32), void Function(int)>(
          'lb_set_flock_size',
        );
    _lbGetFlockSize = _lib.lookupFunction<Int32 Function(), int Function()>(
      'lb_get_flock_size',
    );
    _lbGetActiveVoices = _lib.lookupFunction<Int32 Function(), int Function()>(
      'lb_get_active_voices',
    );
    _lbGetDspLoad = _lib.lookupFunction<Float Function(), double Function()>(
      'lb_get_dsp_load',
    );
    _lbGetLastLevel = _lib.lookupFunction<Float Function(), double Function()>(
      'lb_get_last_level',
    );
    _lbGetSampleRate = _lib.lookupFunction<Int32 Function(), int Function()>(
      'lb_get_sample_rate',
    );

    _lbSnapshot = _lib
        .lookupFunction<
          Int32 Function(Pointer<_LbVoiceSnapshot>, Int32),
          int Function(Pointer<_LbVoiceSnapshot>, int)
        >('lb_snapshot');

    _snapshotBuf = calloc<_LbVoiceSnapshot>(maxVoices);
  }

  static const int maxVoices = 12;

  static LyrebirdEngine? _instance;
  static LyrebirdEngine get instance {
    if (_instance == null) {
      final lib = DynamicLibrary.open('liblyrebird_engine.so');
      _instance = LyrebirdEngine._(lib);
    }
    return _instance!;
  }

  final DynamicLibrary _lib;
  late final Pointer<_LbVoiceSnapshot> _snapshotBuf;

  late final int Function() _lbInit;
  late final int Function() _lbStart;
  late final void Function() _lbStop;
  late final void Function() _lbDestroy;

  late final void Function(int) _lbSetSlot;
  late final int Function() _lbGetSlot;
  late final int Function() _lbGetSlotCount;
  late final int Function() _lbGetSpeciesCount;

  late final Pointer<Utf8> Function() _lbGetLabel;
  late final Pointer<Utf8> Function(int) _lbGetSpeciesName;
  late final void Function(int, Pointer<Int32>, Pointer<Int32>)
  _lbGetSpeciesMeta;

  late final void Function(int) _lbSetMode;
  late final int Function() _lbGetMode;

  late final void Function(int) _lbSetEnabled;
  late final int Function() _lbGetEnabled;

  late final void Function(int) _lbSetFullPhysics;
  late final int Function() _lbGetFullPhysics;

  late final void Function(double) _lbSetVolume;
  late final double Function() _lbGetVolume;

  late final int Function() _lbGetRosterSize;
  late final int Function(Pointer<Int32>, int) _lbGetRosterSpecies;
  late final void Function(int) _lbSetFlockSize;
  late final int Function() _lbGetFlockSize;
  late final int Function() _lbGetActiveVoices;
  late final double Function() _lbGetDspLoad;
  late final double Function() _lbGetLastLevel;
  late final int Function() _lbGetSampleRate;

  late final int Function(Pointer<_LbVoiceSnapshot>, int) _lbSnapshot;

  List<SpeciesEntry>? _cachedSpecies;

  void init() => _lbInit();
  bool start() => _lbStart() != 0;
  void stop() => _lbStop();

  void dispose() {
    _lbDestroy();
    calloc.free(_snapshotBuf);
    _instance = null;
  }

  void setSlot(int slot) => _lbSetSlot(slot);
  int get slot => _lbGetSlot();
  int get slotCount => _lbGetSlotCount();
  int get speciesCount => _lbGetSpeciesCount();
  bool get isAllBirds => slot == 0;

  String get label => _lbGetLabel().toDartString();

  String speciesName(int speciesIdx) {
    if (speciesIdx < 0 || speciesIdx >= speciesCount) return '';
    return _lbGetSpeciesName(speciesIdx).toDartString();
  }

  String speciesNameZh(int speciesIdx) {
    if (speciesIdx < 0 || speciesIdx >= kSpeciesNamesZh.length) {
      return speciesName(speciesIdx);
    }
    return kSpeciesNamesZh[speciesIdx];
  }

  String speciesNameLocalized(int speciesIdx, bool isZh) {
    return isZh ? speciesNameZh(speciesIdx) : speciesName(speciesIdx);
  }

  List<SpeciesEntry> getAllSpecies() {
    if (_cachedSpecies != null) return _cachedSpecies!;
    final count = speciesCount;
    final pSyl = calloc<Int32>();
    final pSongs = calloc<Int32>();
    try {
      final list = <SpeciesEntry>[];
      for (var i = 0; i < count; i++) {
        _lbGetSpeciesMeta(i, pSyl, pSongs);
        final en = _lbGetSpeciesName(i).toDartString();
        final zh = i < kSpeciesNamesZh.length ? kSpeciesNamesZh[i] : en;
        list.add(
          SpeciesEntry(
            slot: i + 1,
            speciesIdx: i,
            nameEn: en,
            nameZh: zh,
            syllables: pSyl.value,
            songs: pSongs.value,
          ),
        );
      }
      _cachedSpecies = list;
      return list;
    } finally {
      calloc.free(pSyl);
      calloc.free(pSongs);
    }
  }

  void setSolo(bool solo) => _lbSetMode(solo ? 1 : 0);
  bool get isSolo => _lbGetMode() == 1;

  void setEnabled(bool on) => _lbSetEnabled(on ? 1 : 0);
  bool get isEnabled => _lbGetEnabled() != 0;

  void setFullPhysics(bool on) => _lbSetFullPhysics(on ? 1 : 0);
  bool get isFullPhysics => _lbGetFullPhysics() != 0;

  void setVolume(double v) => _lbSetVolume(v.clamp(0.0, 1.0));
  double get volume => _lbGetVolume();

  int get flockSize => _lbGetFlockSize();
  void setFlockSize(int count) => _lbSetFlockSize(count);

  int get rosterSize => _lbGetRosterSize();

  List<int> getRosterSpecies() {
    const maxCount = 24;
    final buf = calloc<Int32>(maxCount);
    try {
      final n = _lbGetRosterSpecies(buf, maxCount);
      return [for (var i = 0; i < n; i++) buf[i]];
    } finally {
      calloc.free(buf);
    }
  }

  int get activeVoices => _lbGetActiveVoices();
  double get dspLoad => _lbGetDspLoad();
  double get lastLevel => _lbGetLastLevel();
  int get sampleRate => _lbGetSampleRate();

  List<ActiveVoice> snapshot() {
    final count = _lbSnapshot(_snapshotBuf, maxVoices);
    if (count <= 0) return const [];
    final out = <ActiveVoice>[];
    for (var i = 0; i < count; i++) {
      final s = _snapshotBuf[i];
      out.add(
        ActiveVoice(
          f0: s.f0,
          env: s.env,
          gx: s.gx,
          gy: s.gy,
          gz: s.gz,
          speciesIdx: s.speciesIdx,
          tag: s.tag,
        ),
      );
    }
    return out;
  }
}
