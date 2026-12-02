enum AppLang { zh, en }

class AppStrings {
  const AppStrings(this.lang);

  final AppLang lang;

  bool get isZh => lang == AppLang.zh;

  String get tabRadio => isZh ? '合唱' : 'Chorus';
  String get tabSpecies => isZh ? '独奏' : 'Solo';

  String get radioTitle => isZh ? '百鸟合唱' : 'Dawn Chorus';
  String get radioSub => isZh ? '全部 2,423 种鸟' : '2,423 songbird species';
  String flockSizeLabel(int n) => isZh ? '随机 $n 种' : '$n random';
  String flockOptionLabel(int n) => isZh ? '随机 $n 种鸟' : '$n random species';
  String get shuffleRoster => isZh ? '换一批' : 'New Flock';
  String get currentFlockTitle => isZh ? '当前鸟群' : 'Current Flock';
  String get currentFlockTooltip => isZh ? '查看当前鸟群' : 'Current flock';

  String get paused => isZh ? '已暂停' : 'PAUSED';
  String get viewGalaxy => isZh ? '星系' : 'Galaxy';
  String get viewSpec => isZh ? '频谱' : 'Spec';
  String get viewInfo => isZh ? '百科' : 'Wiki';
  String get wikiLinkLabel => isZh ? '维基百科' : 'Wikipedia';
  String get imageLinkLabel => isZh ? 'Bird Album 图鉴' : 'Bird Album';
  String get imageLoading => isZh ? '图片加载中…' : 'Loading image…';
  String get imageLoadFailed =>
      isZh ? '图片加载失败，点击重试' : 'Failed to load · Tap to retry';
  String speciesFallbackBio(String name, int syllables, int songs) => isZh
      ? '$name · 收录 $syllables 个鸣叫音节、$songs 段鸣唱，点击下方可查阅维基百科详情。'
      : '$name · $syllables syllables, $songs songs. Tap Wikipedia below for more.';
  String get langToggle => isZh ? 'EN' : '中文';

  String get randomTooltip => isZh ? '随机一种鸟' : 'Random species';
  String get prevTooltip => isZh ? '上一只' : 'Previous';
  String get nextTooltip => isZh ? '下一只' : 'Next';
  String get playPauseTooltip => isZh ? '播放 / 暂停' : 'Play / Pause';
  String get playlistTooltip => isZh ? '鸟类名录' : 'Species list';

  String get corpusTitle => isZh ? '鸟类名录' : 'Species';
  String speciesCountLabel(int n) => isZh ? '$n 种' : '$n species';
  String get searchHint => isZh
      ? '搜索鸟名（中文 / 英文，如 山雀、夜莺、Wren）'
      : 'Search birds (English or Chinese)...';
  String get filterAll => isZh ? '全部' : 'All';
  String get filterFav => isZh ? '已收藏' : 'Favorites';
  String get emptyFav => isZh
      ? '还没有收藏任何鸟类，点击右侧爱心即可收藏'
      : 'No favorites yet. Tap the heart icon to save birds.';
  String get emptySearch => isZh ? '没有找到匹配的鸟类' : 'No matching species found';

  String speciesMeta(int syllables, int songs) => isZh
      ? '$syllables 音节 · $songs 段鸣唱'
      : '$syllables syllables · $songs songs';

  String audioStartError() =>
      isZh ? '音频输出启动失败，请重试。' : 'Audio output failed to start.';

  String nativeLoadError(Object e) =>
      isZh ? '音频引擎加载失败：\n$e' : 'Failed to load audio engine:\n$e';
}
