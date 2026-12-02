import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/species_guide.dart';
import '../l10n/app_strings.dart';
import '../native/lyrebird_engine.dart';

class SpeciesInfoView extends StatefulWidget {
  const SpeciesInfoView({
    super.key,
    required this.species,
    required this.guide,
    required this.strings,
  });

  final SpeciesEntry species;
  final SpeciesGuideEntry? guide;
  final AppStrings strings;

  @override
  State<SpeciesInfoView> createState() => _SpeciesInfoViewState();
}

class _SpeciesInfoViewState extends State<SpeciesInfoView> {
  int _retryVersion = 0;
  String? _remoteBio;
  bool _loadingBio = false;

  @override
  void initState() {
    super.initState();
    _maybeLoadRemoteBio();
  }

  @override
  void didUpdateWidget(covariant SpeciesInfoView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.species.speciesIdx != widget.species.speciesIdx ||
        oldWidget.strings.isZh != widget.strings.isZh ||
        oldWidget.guide != widget.guide) {
      if (oldWidget.species.speciesIdx != widget.species.speciesIdx) {
        _retryVersion = 0;
      }
      _remoteBio = null;
      _maybeLoadRemoteBio();
    }
  }

  Future<void> _maybeLoadRemoteBio() async {
    final g = widget.guide;
    if (g == null || g.birdAlbumSlug.isEmpty) return;
    final isZh = widget.strings.isZh;
    if (isZh && g.descZh.isNotEmpty) return;

    final cached = SpeciesGuideStore.cachedRemoteBio(g.birdAlbumSlug, isZh);
    if (cached != null) {
      setState(() {
        _remoteBio = cached;
        _loadingBio = false;
      });
      return;
    }

    final targetIdx = widget.species.speciesIdx;
    setState(() => _loadingBio = true);
    final fetched = await SpeciesGuideStore.fetchRemoteBio(g, isZh);
    if (!mounted ||
        widget.species.speciesIdx != targetIdx ||
        widget.strings.isZh != isZh) {
      return;
    }
    setState(() {
      _remoteBio = fetched;
      _loadingBio = false;
    });
  }

  Future<void> _openUrl(String url) async {
    if (url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  void _retryImage(String url) {
    HapticFeedback.selectionClick();
    if (url.isNotEmpty) {
      PaintingBinding.instance.imageCache.evict(NetworkImage(url));
    }
    setState(() {
      _retryVersion++;
    });
    _maybeLoadRemoteBio();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.strings;
    final g = widget.guide;
    if (g == null) {
      return Center(child: _LoadingView(label: t.imageLoading));
    }

    final taxonomy = [
      if (g.scientific.isNotEmpty) g.scientific,
      if (g.family.isNotEmpty) g.family,
    ].join('  ·  ');

    final primaryDesc = (t.isZh && g.descZh.isNotEmpty)
        ? g.descZh
        : (_remoteBio ?? '');
    final funFact = t.isZh ? g.funFactZh : '';
    final imgUrl = g.imageUrl;
    final effectiveUrl = _retryVersion == 0
        ? imgUrl
        : '$imgUrl?r=$_retryVersion';

    return Container(
      color: Colors.transparent,
      padding: const EdgeInsets.fromLTRB(26, 8, 26, 12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Compact bird illustration (4/5 size, tight vertical spacing)
          SizedBox(
            height: 196,
            width: double.infinity,
            child: imgUrl.isEmpty
                ? _ErrorView(
                    label: t.imageLoadFailed,
                    onRetry: () => _retryImage(effectiveUrl),
                  )
                : Image.network(
                    effectiveUrl,
                    key: ValueKey(
                      '${widget.species.speciesIdx}_$_retryVersion',
                    ),
                    fit: BoxFit.contain,
                    loadingBuilder: (context, child, progress) {
                      if (progress == null) return child;
                      double? ratio;
                      final expected = progress.expectedTotalBytes;
                      if (expected != null && expected > 0) {
                        ratio = progress.cumulativeBytesLoaded / expected;
                      }
                      return _LoadingView(
                        label: t.imageLoading,
                        progress: ratio,
                      );
                    },
                    errorBuilder: (context, _, __) => _ErrorView(
                      label: t.imageLoadFailed,
                      onRetry: () => _retryImage(effectiveUrl),
                    ),
                  ),
          ),

          const SizedBox(height: 12),

          if (taxonomy.isNotEmpty)
            Text(
              taxonomy,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFF758A77),
                fontSize: 12,
                letterSpacing: 0.4,
                fontStyle: FontStyle.italic,
              ),
            ),

          const SizedBox(height: 10),

          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 136),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (primaryDesc.isNotEmpty)
                    Text(
                      primaryDesc,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFF203022),
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        height: 1.6,
                      ),
                    )
                  else if (_loadingBio)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF6BB86B),
                        ),
                      ),
                    )
                  else
                    Text(
                      t.speciesFallbackBio(
                        widget.species.primaryName(t.isZh),
                        widget.species.syllables,
                        widget.species.songs,
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFF667B68),
                        fontSize: 12.5,
                        height: 1.55,
                      ),
                    ),
                  if (funFact.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      funFact,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFF637866),
                        fontSize: 12,
                        height: 1.55,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _TextLink(
                label: t.wikiLinkLabel,
                onTap: () => _openUrl(g.wikiUrl(t.isZh)),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  '·',
                  style: TextStyle(color: Color(0xFFB5C7B6), fontSize: 13),
                ),
              ),
              _TextLink(
                label: t.imageLinkLabel,
                onTap: () => _openUrl(g.birdAlbumUrl(t.isZh)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LoadingView extends StatelessWidget {
  const _LoadingView({required this.label, this.progress});

  final String label;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(
              value: progress,
              strokeWidth: 2.2,
              color: const Color(0xFF6BB86B),
              backgroundColor: const Color(0xFFDCEADB),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            label,
            style: const TextStyle(color: Color(0xFF6D8270), fontSize: 11.5),
          ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.label, required this.onRetry});

  final String label;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onRetry,
      behavior: HitTestBehavior.opaque,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.refresh_rounded,
              color: Color(0xFF55A858),
              size: 30,
            ),
            const SizedBox(height: 8),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF627564), fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

class _TextLink extends StatelessWidget {
  const _TextLink({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: const TextStyle(
                color: Color(0xFF568B59),
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(width: 3),
            const Icon(
              Icons.open_in_new_rounded,
              color: Color(0xFF7CA37E),
              size: 11,
            ),
          ],
        ),
      ),
    );
  }
}
