import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../l10n/app_strings.dart';
import '../native/lyrebird_engine.dart';

class SpeciesPickerSheet extends StatefulWidget {
  const SpeciesPickerSheet({
    super.key,
    required this.species,
    required this.currentSlot,
    required this.strings,
    required this.favorites,
    required this.onToggleFavorite,
    required this.onSelectSlot,
  });

  final List<SpeciesEntry> species;
  final int currentSlot; // 1..SPECIES_COUNT
  final AppStrings strings;
  final Set<int> favorites;
  final ValueChanged<int> onToggleFavorite;
  final ValueChanged<int> onSelectSlot;

  @override
  State<SpeciesPickerSheet> createState() => _SpeciesPickerSheetState();
}

class _SpeciesPickerSheetState extends State<SpeciesPickerSheet> {
  static const double _itemExtent = 62.0;

  final TextEditingController _searchCtrl = TextEditingController();
  late List<SpeciesEntry> _filtered;
  late int _currentSlot;
  bool _onlyFavorites = false;
  bool _didInitialScroll = false;

  @override
  void initState() {
    super.initState();
    _filtered = widget.species;
    _currentSlot = widget.currentSlot;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _applyFilter() {
    final q = _searchCtrl.text.trim().toLowerCase();
    setState(() {
      _filtered = widget.species
          .where((s) {
            if (_onlyFavorites && !widget.favorites.contains(s.speciesIdx)) {
              return false;
            }
            if (q.isEmpty) return true;
            return s.nameZh.toLowerCase().contains(q) ||
                s.nameEn.toLowerCase().contains(q) ||
                '#${s.slot}'.contains(q);
          })
          .toList(growable: false);
    });
  }

  void _scrollToCurrentOnce(ScrollController controller) {
    if (_didInitialScroll) return;
    _didInitialScroll = true;
    final targetIdx = _filtered.indexWhere((s) => s.slot == _currentSlot);
    if (targetIdx < 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!controller.hasClients) return;
      final viewport = controller.position.viewportDimension;
      final desired =
          (targetIdx * _itemExtent) - (viewport - _itemExtent) * 0.35;
      final clamped = desired.clamp(
        controller.position.minScrollExtent,
        controller.position.maxScrollExtent,
      );
      controller.jumpTo(clamped);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.strings;

    return DraggableScrollableSheet(
      initialChildSize: 0.80,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, scrollController) {
        _scrollToCurrentOnce(scrollController);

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
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
                child: Row(
                  children: [
                    Text(
                      t.corpusTitle,
                      style: const TextStyle(
                        color: Color(0xFF1C2A1E),
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      t.speciesCountLabel(_filtered.length),
                      style: const TextStyle(
                        color: Color(0xFF6B7F6E),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => _applyFilter(),
                  style: const TextStyle(
                    color: Color(0xFF1C2A1E),
                    fontSize: 14,
                  ),
                  decoration: InputDecoration(
                    hintText: t.searchHint,
                    hintStyle: const TextStyle(
                      color: Color(0xFF8CA08F),
                      fontSize: 13,
                    ),
                    prefixIcon: const Icon(
                      Icons.search,
                      color: Color(0xFF6B7F6E),
                      size: 20,
                    ),
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(
                              Icons.close,
                              color: Color(0xFF6B7F6E),
                              size: 18,
                            ),
                            onPressed: () {
                              _searchCtrl.clear();
                              _applyFilter();
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: const Color(0xFFF0F6EE),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFD9E6D5)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFD9E6D5)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFF6BB86B)),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Row(
                  children: [
                    _FilterChip(
                      label: '${t.filterAll} (${widget.species.length})',
                      selected: !_onlyFavorites,
                      onTap: () {
                        _onlyFavorites = false;
                        _applyFilter();
                      },
                    ),
                    const SizedBox(width: 8),
                    _FilterChip(
                      label: '${t.filterFav} (${widget.favorites.length})',
                      selected: _onlyFavorites,
                      onTap: () {
                        _onlyFavorites = true;
                        _applyFilter();
                      },
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFE4EEE1)),
              Expanded(
                child: _filtered.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            _onlyFavorites ? t.emptyFav : t.emptySearch,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Color(0xFF7D9180),
                              fontSize: 13,
                            ),
                          ),
                        ),
                      )
                    : ListView.builder(
                        controller: scrollController,
                        physics: const BouncingScrollPhysics(),
                        cacheExtent: 600,
                        addAutomaticKeepAlives: false,
                        itemCount: _filtered.length,
                        itemExtent: _itemExtent,
                        itemBuilder: (context, index) {
                          final item = _filtered[index];
                          final selected = _currentSlot == item.slot;
                          final isFav = widget.favorites.contains(
                            item.speciesIdx,
                          );
                          return _SpeciesTile(
                            numberLabel: '#${item.slot}',
                            title: item.primaryName(t.isZh),
                            secondary: item.secondaryName(t.isZh),
                            subtitle: t.speciesMeta(item.syllables, item.songs),
                            selected: selected,
                            isFavorite: isFav,
                            onToggleFav: () {
                              HapticFeedback.selectionClick();
                              widget.onToggleFavorite(item.speciesIdx);
                              setState(() {
                                if (_onlyFavorites) _applyFilter();
                              });
                            },
                            onTap: () {
                              setState(() => _currentSlot = item.slot);
                              widget.onSelectSlot(item.slot);
                            },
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

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFE3F2DF) : const Color(0xFFF2F7F0),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? const Color(0xFF6BB86B) : const Color(0xFFD8E5D4),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? const Color(0xFF2F7A33) : const Color(0xFF657968),
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _SpeciesTile extends StatelessWidget {
  const _SpeciesTile({
    required this.numberLabel,
    required this.title,
    required this.secondary,
    required this.subtitle,
    required this.selected,
    required this.isFavorite,
    required this.onTap,
    required this.onToggleFav,
  });

  final String numberLabel;
  final String title;
  final String secondary;
  final String subtitle;
  final bool selected;
  final bool isFavorite;
  final VoidCallback onTap;
  final VoidCallback onToggleFav;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.only(left: 14, right: 10),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFE8F4E5) : Colors.transparent,
          border: const Border(
            bottom: BorderSide(color: Color(0xFFECF3EA), width: 1),
          ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 48,
              child: Text(
                numberLabel,
                style: TextStyle(
                  color: selected
                      ? const Color(0xFF3E8E41)
                      : const Color(0xFF8CA08F),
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
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: selected
                                ? const Color(0xFF1A2B1C)
                                : const Color(0xFF253527),
                            fontSize: 14.5,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          secondary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF7D9180),
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF8A9D8C),
                      fontSize: 11,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              const Padding(
                padding: EdgeInsets.only(right: 4),
                child: Icon(
                  Icons.graphic_eq,
                  color: Color(0xFF4CA450),
                  size: 18,
                ),
              ),
            IconButton(
              onPressed: onToggleFav,
              icon: Icon(
                isFavorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                color: isFavorite
                    ? const Color(0xFFE56464)
                    : const Color(0xFFA7B8A9),
                size: 19,
              ),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
      ),
    );
  }
}
