import 'dart:ui';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:quran/quran.dart' as quran;
import 'package:quran_connect/features/mushaf/theme/mushaf_theme_data.dart';
import 'package:quran_connect/features/mushaf/data/surah_opening_rules.dart';
import 'package:quran_connect/features/mushaf/data/juz_display_names.dart';
import 'package:quran_connect/features/mushaf/widgets/mushaf_painters.dart';

import 'package:quran_connect/core/services/bookmark_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:quran_connect/core/services/audio_provider.dart';

import 'package:quran_connect/core/services/qcf_page_service.dart';
import 'package:quran_connect/core/services/qcf_font_service.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:quran_connect/features/audio/widgets/advanced_audio_player.dart';
import 'package:quran_connect/features/mushaf/providers/mushaf_reading_mode_provider.dart'; // Import Reading Mode
import 'package:quran_connect/features/mushaf/providers/mushaf_provider.dart'; // Import Highlight Provider
import 'package:quran_connect/core/services/settings_service.dart'; // Import Settings
import 'package:quran_connect/main.dart'; // Import Global Theme Provider

// Portrait mushaf typography — maximum QCF clarity: larger glyphs, tight
// inter-line leading, minimal page margins so the 15-line block uses full height.
const double _kLineFontScale = 0.78;
const double _kLineHeightMultiplier = 1.06; // tighter gap between the 15 lines
const double _kPageVerticalMargin = 14.0; // breathing room at page top/bottom
const double _kPageSectionGap = 6.0;

final bookmarkServiceProvider = Provider<BookmarkService>(
  (ref) => BookmarkService(),
);

class MushafPage extends ConsumerStatefulWidget {
  final int pageNumber; // 1..604
  final bool isWirdMode;
  final bool revealAll;
  final bool showFrame;
  final bool isLandscape;
  final VoidCallback? onToggleUI;

  const MushafPage({
    super.key,
    required this.pageNumber,
    this.isWirdMode = false,
    this.revealAll = false,
    this.showFrame = true,
    this.isLandscape = false,
    this.onToggleUI,
  });

  @override
  ConsumerState<MushafPage> createState() => _MushafPageState();
}

class _MushafPageState extends ConsumerState<MushafPage>
    with AutomaticKeepAliveClientMixin {
  int _revealedCount = 0; // Tracks last revealed word ID in Wird mode
  bool _fontLoaded = false;
  bool _fontLoading = false;
  bool _fontFailed = false;
  late Future<QCFPageData> _pageDataFuture;

  // Search highlight state (auto-clears after timeout)
  int? _highlightSurah;
  int? _highlightAyah;
  bool _highlightListenerSetup = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    debugPrint('MushafPage: initState for page ${widget.pageNumber}');
    _initFontState();
    _pageDataFuture = QCFPageService().loadPage(widget.pageNumber);
  }

  @override
  void didUpdateWidget(MushafPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageNumber != widget.pageNumber) {
      _revealedCount = 0;
      _initFontState();
      _pageDataFuture = QCFPageService().loadPage(widget.pageNumber);
    } else if (oldWidget.revealAll && !widget.revealAll) {
      // Reset progressive reveal whenever the user toggles Hide Verses ON.
      _revealedCount = 0;
    }
  }

  void _initFontState() {
    final fontService = QCFFontService();
    if (fontService.isFontLoaded(widget.pageNumber)) {
      _fontLoaded = true;
      _fontLoading = false;
      _fontFailed = false;
      // Still warm neighboring pages in the background.
      fontService.preloadFonts(widget.pageNumber - 2, widget.pageNumber + 4);
    } else {
      _fontLoaded = false;
      _fontLoading = true;
      _fontFailed = false;
      _loadFont();
    }
  }

  Future<void> _loadFont() async {
    final requestedPage = widget.pageNumber;
    if (mounted && (!_fontLoading || _fontFailed)) {
      setState(() {
        _fontLoading = true;
        _fontFailed = false;
      });
    }
    final fontService = QCFFontService();
    final loaded = await fontService.loadFontForPage(requestedPage);
    if (!mounted || widget.pageNumber != requestedPage) return;
    setState(() {
      _fontLoaded = loaded;
      _fontLoading = false;
      _fontFailed = !loaded;
    });
  }

  void _showVerseOptions(int surah, int ayah, List<QCFWordPosition> words) {
    if (surah == 0 || ayah == 0) return;

    ref.read(audioPlaybackProvider.notifier).setAyah(surah, ayah);
    final fontFamily = QCFFontService().getFontFamilyForPage(widget.pageNumber);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder:
          (context) =>
              AdvancedAudioPlayer(words: words, fontFamily: fontFamily),
    );
  }

  void _revealNextVerse(QCFPageData pageData) {
    // Find the first word that is NOT yet revealed
    // We assume words are sorted by ID in lines/data
    final allWords = pageData.lines.expand((l) => l.words).toList();

    // Check if page is fully revealed
    if (allWords.isEmpty || allWords.last.wordId <= _revealedCount) {
      // Page done? Maybe toggle UI or do nothing
      widget.onToggleUI?.call();
      return;
    }

    final firstHiddenWord = allWords.firstWhere(
      (w) => w.wordId > _revealedCount,
      orElse: () => allWords.last,
    );

    // Identify the verse of this hidden word
    final currentSurah = firstHiddenWord.surahNumber;
    final currentVerse = firstHiddenWord.verseNumber;

    // Find the END of this verse (Max Word ID)
    final verseWords = allWords.where(
      (w) => w.surahNumber == currentSurah && w.verseNumber == currentVerse,
    );

    if (verseWords.isEmpty) return;

    final targetId = verseWords
        .map((w) => w.wordId)
        .reduce((max, id) => id > max ? id : max);

    setState(() {
      _revealedCount = targetId;
    });
  }

  void _handleWordTap(QCFWordPosition word, QCFPageData? pageData) {
    // When Hide Verses is active (!revealAll), tapping reveals the next verse.
    if (!widget.revealAll) {
      if (pageData != null) {
        _revealNextVerse(pageData);
      }
      return;
    }

    // Normal Mode: Show Premium Options
    if (pageData != null) {
      final allWords = pageData.lines.expand((l) => l.words).toList();
      final ayahWords =
          allWords
              .where(
                (w) =>
                    w.surahNumber == word.surahNumber &&
                    w.verseNumber == word.verseNumber,
              )
              .toList();

      _showVerseOptions(word.surahNumber, word.verseNumber, ayahWords);
    }
  }

  Future<void> _toggleTheme(WidgetRef ref) async {
    // Toggle Internal Reading Mode
    await ref.read(mushafReadingModeProvider.notifier).toggleMode();

    // Toggle Global App Theme
    final currentMode = ref.read(mushafReadingModeProvider);
    final settingsService = ref.read(settingsServiceProvider);
    final newThemeMode =
        currentMode == MushafReadingMode.night ? 'dark' : 'light';

    await settingsService.setThemeMode(newThemeMode);
    ref.invalidate(themeModeProvider);
  }

  void _setupHighlightListener() {
    if (_highlightListenerSetup) return;
    _highlightListenerSetup = true;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final mushafTheme = isDark ? MushafThemeData.dark : MushafThemeData.cream;
    final playback = ref.watch(audioPlaybackProvider);

    // Listen for search highlight changes
    _setupHighlightListener();
    ref.listen<HighlightedAyah?>(highlightedAyahProvider, (prev, next) {
      if (next != null && next.page == widget.pageNumber) {
        setState(() {
          _highlightSurah = next.surah;
          _highlightAyah = next.ayah;
        });
        // Auto-clear highlight after 4 seconds
        Future.delayed(const Duration(seconds: 4), () {
          if (mounted) {
            setState(() {
              _highlightSurah = null;
              _highlightAyah = null;
            });
            ref.read(highlightedAyahProvider.notifier).state = null;
          }
        });
      } else if (next == null && (_highlightSurah != null || _highlightAyah != null)) {
        setState(() {
          _highlightSurah = null;
          _highlightAyah = null;
        });
      }
    });

    // Also check initial state on first build (in case highlight was set before this page was built)
    final searchHighlight = ref.read(highlightedAyahProvider);
    if (searchHighlight != null &&
        searchHighlight.page == widget.pageNumber &&
        _highlightSurah == null) {
      // Schedule the highlight setup for after build
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            _highlightSurah = searchHighlight.surah;
            _highlightAyah = searchHighlight.ayah;
          });
          Future.delayed(const Duration(seconds: 4), () {
            if (mounted) {
              setState(() {
                _highlightSurah = null;
                _highlightAyah = null;
              });
              ref.read(highlightedAyahProvider.notifier).state = null;
            }
          });
        }
      });
    }

    // Determine effective highlight: search highlight takes priority over audio
    final effectiveSurah = _highlightSurah ?? playback.currentSurah;
    final effectiveAyah = _highlightAyah ?? playback.currentAyah;

    return FutureBuilder<QCFPageData>(
      future: _pageDataFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting ||
            _fontLoading) {
          return Container(
            color: mushafTheme.pageBackgroundColor,
            child: Center(
              child: CircularProgressIndicator(color: mushafTheme.textColor),
            ),
          );
        }

        if (_fontFailed) {
          return Container(
            color: mushafTheme.pageBackgroundColor,
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.wifi_off_rounded,
                    size: 40,
                    color: mushafTheme.textColor.withValues(alpha: 0.65),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'تحتاج للاتصال بالإنترنت لتحميل خط هذه الصفحة لأول مرة',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: mushafTheme.textColor,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'بعد تحميلها ستعمل معك دائماً بدون إنترنت',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: mushafTheme.textColor.withValues(alpha: 0.7),
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 18),
                  ElevatedButton.icon(
                    onPressed: _loadFont,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
            ),
          );
        }

        if (snapshot.hasError || !snapshot.hasData) {
          return Container(
            color: mushafTheme.pageBackgroundColor,
            child: Center(
              child: Text(
                'حدث خطأ في تحميل الصفحة',
                style: TextStyle(color: mushafTheme.textColor),
              ),
            ),
          );
        }

        final pageData = snapshot.data!;
        final fontFamily = QCFFontService().getFontFamilyForPage(
          widget.pageNumber,
          useFallback: !_fontLoaded,
        );

        // Metadata from quran package
        final pageDataMap = quran.getPageData(widget.pageNumber);
        int firstSurah = 1;
        int firstAyah = 1;
        if (pageDataMap.isNotEmpty) {
          final verseData = pageDataMap.first;
          firstSurah = verseData['surah'];
          firstAyah = verseData['start'];
        }

        return Container(
          color: mushafTheme.pageBackgroundColor,
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Material(
              type: MaterialType.transparency,
              child: _TwoFingerSwipeDetector(
                onSwipeUp: () => _toggleTheme(ref),
                onSwipeDown: () => _toggleTheme(ref),
                child: GestureDetector(
                  onTap: () {
                    // Global Tap Handling
                    // If in Wird Mode and there is hidden content, REVEAL NEXT VERSE.
                    // Otherwise, toggle UI.

                    bool hasHiddenContent = false;
                    if (!widget.revealAll) {
                      // Check if last word on page is still hidden
                      final allWords =
                          pageData.lines.expand((l) => l.words).toList();
                      if (allWords.isNotEmpty &&
                          allWords.last.wordId > _revealedCount) {
                        hasHiddenContent = true;
                      }
                    }

                    if (hasHiddenContent) {
                      _revealNextVerse(pageData);
                    } else {
                      widget.onToggleUI?.call();
                    }
                  },
                  child: Container(
                    color: Colors.transparent,
                    child: Stack(
                      children: [
                        widget.showFrame
                            ? _PageFrame(
                                theme: mushafTheme,
                                child: _MushafPageContent(
                                  pageData: pageData,
                                  pageNumber: widget.pageNumber,
                                  theme: mushafTheme,
                                  fontFamily: fontFamily,
                                  isWirdMode: widget.isWirdMode,
                                  isLandscape: widget.isLandscape,
                                  firstSurah: firstSurah,
                                  firstAyah: firstAyah,
                                  revealAll: widget.revealAll,
                                  revealedCount: _revealedCount,
                                  currentSurah: effectiveSurah,
                                  currentAyah: effectiveAyah,
                                  onWordTap: (w) => _handleWordTap(w, pageData),
                                ),
                              )
                            : _MushafPageContent(
                                pageData: pageData,
                                pageNumber: widget.pageNumber,
                                theme: mushafTheme,
                                fontFamily: fontFamily,
                                isWirdMode: widget.isWirdMode,
                                isLandscape: widget.isLandscape,
                                firstSurah: firstSurah,
                                firstAyah: firstAyah,
                                revealAll: widget.revealAll,
                                revealedCount: _revealedCount,
                                currentSurah: effectiveSurah,
                                currentAyah: effectiveAyah,
                                onWordTap: (w) => _handleWordTap(w, pageData),
                              ),
                              
                        // The Bookmark Ribbon Overlay
                        if (ref.watch(pageBookmarkProvider) == widget.pageNumber)
                          Positioned(
                            top: 0,
                            right: widget.pageNumber.isOdd ? 20.0 : null,
                            left: widget.pageNumber.isEven ? 20.0 : null,
                            child: IgnorePointer(
                              child: _BookmarkRibbon(theme: mushafTheme),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PageFrame extends StatelessWidget {
  final Widget child;
  final MushafThemeData theme;

  const _PageFrame({required this.child, required this.theme});

  @override
  Widget build(BuildContext context) {
    // Flat warm cream like the Wahi reference. The legacy paper-texture asset is
    // intentionally not drawn (the file is absent and added visual noise).
    return Container(
      color: theme.pageBackgroundColor,
      child: child,
    );
  }
}

class _BookmarkRibbon extends StatelessWidget {
  final MushafThemeData theme;
  
  const _BookmarkRibbon({required this.theme});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    
    // Antique Gold / Bright Gold from Aoun Design System
    final brandGold = isDark ? const Color(0xFFE6BE3B) : const Color(0xFFC5A021);
    
    final fillGradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        brandGold.withValues(alpha: 0.22),
        brandGold.withValues(alpha: 0.08),
      ],
    );
    final borderColor = brandGold.withValues(alpha: 0.40);
    final iconColor = brandGold.withValues(alpha: 0.85);

    const ribbonWidth = 18.0;
    const ribbonHeight = 32.0;

    return ClipPath(
      clipper: const _BookmarkRibbonClipper(),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
        child: CustomPaint(
          foregroundPainter: _BookmarkRibbonBorderPainter(
            borderColor: borderColor,
            strokeWidth: 0.8,
          ),
          child: Container(
            width: ribbonWidth,
            height: ribbonHeight,
            decoration: BoxDecoration(
              gradient: fillGradient,
            ),
            child: Align(
              alignment: const Alignment(0.0, -0.3),
              child: Icon(
                Icons.bookmark_rounded,
                color: iconColor,
                size: 11,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BookmarkRibbonClipper extends CustomClipper<Path> {
  const _BookmarkRibbonClipper();

  @override
  Path getClip(Size size) {
    final path = Path();
    path.moveTo(0, 0);
    path.lineTo(size.width, 0);
    path.lineTo(size.width, size.height - 5);
    path.lineTo(size.width / 2, size.height);
    path.lineTo(0, size.height - 5);
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _BookmarkRibbonBorderPainter extends CustomPainter {
  final Color borderColor;
  final double strokeWidth;

  const _BookmarkRibbonBorderPainter({
    required this.borderColor,
    this.strokeWidth = 0.8,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    path.moveTo(0, 0);
    path.lineTo(size.width, 0);
    path.lineTo(size.width, size.height - 5);
    path.lineTo(size.width / 2, size.height);
    path.lineTo(0, size.height - 5);
    path.close();

    final paint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _BookmarkRibbonBorderPainter oldDelegate) {
    return oldDelegate.borderColor != borderColor || oldDelegate.strokeWidth != strokeWidth;
  }
}

class _MushafPageContent extends StatelessWidget {
  final QCFPageData pageData;
  final int pageNumber;
  final MushafThemeData theme;
  final String fontFamily;
  final bool isWirdMode;
  final bool isLandscape;
  final int firstSurah;
  final int firstAyah;
  final bool revealAll;
  final int revealedCount;
  final int? currentSurah;
  final int? currentAyah;
  final Function(QCFWordPosition) onWordTap;

  const _MushafPageContent({
    required this.pageData,
    required this.pageNumber,
    required this.theme,
    required this.fontFamily,
    required this.isWirdMode,
    this.isLandscape = false,
    required this.firstSurah,
    required this.firstAyah,
    required this.revealAll,
    required this.revealedCount,
    required this.onWordTap,
    this.currentSurah,
    this.currentAyah,
  });

  @override
  Widget build(BuildContext context) {
    final juz = quran.getJuzNumber(firstSurah, firstAyah);
    final surahName = quran.getSurahNameArabic(firstSurah);

    if (isLandscape) {
      return _buildLandscapeLayout(juz, surahName);
    }

    return _buildPortraitLayout(juz, surahName);
  }

  /// Portrait: Standard 15-line fixed layout (unchanged)
  Widget _buildPortraitLayout(int juz, String surahName) {
    final horizontalPadding = 8.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        return Column(
          children: [
            const SizedBox(height: _kPageVerticalMargin),
            _PageHeader(juz: juz, surahName: surahName, theme: theme),
            const SizedBox(height: _kPageSectionGap),
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
                child: _LinesRenderer(
                  pageData: pageData,
                  theme: theme,
                  fontFamily: fontFamily,
                  isWirdMode: isWirdMode,
                  revealAll: revealAll,
                  revealedCount: revealedCount,
                  currentSurah: currentSurah,
                  currentAyah: currentAyah,
                  onWordTap: onWordTap,
                ),
              ),
            ),
            const SizedBox(height: _kPageSectionGap),
            _PageFooter(pageNumber: pageNumber, theme: theme),
            const SizedBox(height: _kPageVerticalMargin),
          ],
        );
      },
    );
  }

  /// Landscape: Immersive scrollable layout with larger text
  Widget _buildLandscapeLayout(int juz, String surahName) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return Column(
          children: [
            // Compact floating header
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 24, right: 24, bottom: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    juzDisplayName(juz),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: theme.textColor.withValues(alpha: 0.5),
                    ),
                  ),
                  Text(
                    _toArabicDigits(pageNumber),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: theme.textColor.withValues(alpha: 0.5),
                    ),
                  ),
                  Text(
                    surahName,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: theme.textColor.withValues(alpha: 0.5),
                    ),
                  ),
                ],
              ),
            ),
            // Scrollable lines with larger font
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: _LandscapeLinesRenderer(
                  pageData: pageData,
                  theme: theme,
                  fontFamily: fontFamily,
                  isWirdMode: isWirdMode,
                  revealAll: revealAll,
                  revealedCount: revealedCount,
                  currentSurah: currentSurah,
                  currentAyah: currentAyah,
                  onWordTap: onWordTap,
                ),
              ),
            ),
            const SizedBox(height: 6),
          ],
        );
      },
    );
  }
}

class _PageHeader extends StatelessWidget {
  final int juz;
  final String surahName;
  final MushafThemeData theme;

  const _PageHeader({
    required this.juz,
    required this.surahName,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            juzDisplayName(juz),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: theme.textColor,
            ),
          ),
          Text(
            surahName,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: theme.textColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _PageFooter extends StatelessWidget {
  final int pageNumber;
  final MushafThemeData theme;

  const _PageFooter({required this.pageNumber, required this.theme});

  @override
  Widget build(BuildContext context) {
    return MushafPageNumberFrame(
      number: _toArabicDigits(pageNumber),
      theme: theme,
    );
  }
}

class _LinesRenderer extends StatelessWidget {
  final QCFPageData pageData;
  final MushafThemeData theme;
  final String fontFamily;
  final bool isWirdMode;
  final bool revealAll;
  final int revealedCount;
  final int? currentSurah;
  final int? currentAyah;
  final Function(QCFWordPosition) onWordTap;

  const _LinesRenderer({
    required this.pageData,
    required this.theme,
    required this.fontFamily,
    required this.isWirdMode,
    required this.revealAll,
    required this.revealedCount,
    required this.onWordTap,
    this.currentSurah,
    this.currentAyah,
  });

  @override
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final lineHeight = constraints.maxHeight / 15;
        final fontSize = (lineHeight * _kLineFontScale).clamp(16.0, 50.0);

        return Column(
          children: List.generate(15, (index) {
            if (index >= pageData.lines.length) return const SizedBox.shrink();
            final line = pageData.lines[index];

            if (line.words.isEmpty) {
              return _SurahOpeningLine(
                pageData: pageData,
                index: index,
                lineHeight: lineHeight,
                theme: theme,
              );
            }

            // --- Standard Text Line ---
            return Container(
              height: lineHeight,
              width: double.infinity,
              alignment: Alignment.center,
              child: _LineWidget(
                line: line,
                theme: theme,
                fontFamily: fontFamily,
                fontSize: fontSize,
                lineHeightMultiplier: _kLineHeightMultiplier,
                isWirdMode: isWirdMode,
                revealAll: revealAll,
                revealedCount: revealedCount,
                currentSurah: currentSurah,
                currentAyah: currentAyah,
                onWordTap: onWordTap,
              ),
            );
          }),
        );
      },
    );
  }
}

/// Landscape-optimized renderer: scrollable, larger text, better spacing
class _LandscapeLinesRenderer extends StatelessWidget {
  final QCFPageData pageData;
  final MushafThemeData theme;
  final String fontFamily;
  final bool isWirdMode;
  final bool revealAll;
  final int revealedCount;
  final int? currentSurah;
  final int? currentAyah;
  final Function(QCFWordPosition) onWordTap;

  const _LandscapeLinesRenderer({
    required this.pageData,
    required this.theme,
    required this.fontFamily,
    required this.isWirdMode,
    required this.revealAll,
    required this.revealedCount,
    required this.onWordTap,
    this.currentSurah,
    this.currentAyah,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // In landscape, show ~4 lines at a time for maximum readability, scrollable
        final visibleLines = 4.0;
        final lineHeight = constraints.maxHeight / visibleLines;
        final fontSize = (lineHeight * 0.58).clamp(36.0, 90.0);

        final children = List.generate(pageData.lines.length, (index) {
          final line = pageData.lines[index];

          if (line.words.isEmpty) {
            return _SurahOpeningLine(
              pageData: pageData,
              index: index,
              lineHeight: lineHeight,
              theme: theme,
            );
          }

          // Standard text line with larger font
          return Container(
            height: lineHeight,
            width: double.infinity,
            alignment: Alignment.center,
            child: _LineWidget(
              line: line,
              theme: theme,
              fontFamily: fontFamily,
              fontSize: fontSize,
              lineHeightMultiplier: 2.2, // Extra spacing in landscape for clarity
              isWirdMode: isWirdMode,
              revealAll: revealAll,
              revealedCount: revealedCount,
              currentSurah: currentSurah,
              currentAyah: currentAyah,
              onWordTap: onWordTap,
            ),
          );
        });

        return SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Column(children: children),
        );
      },
    );
  }
}

/// Resolves the surah-opening decoration for a reserved empty line.
///
/// Scans forward for the surah whose first verse follows [index], measures the
/// surrounding consecutive empty-line block, and delegates the slot decision to
/// [resolveOpeningSlot] so portrait and landscape stay in sync.
({SurahOpeningSlot slot, int? surah}) _resolveOpening(
  QCFPageData pageData,
  int index,
) {
  int? surah;
  var isFirstVerse = false;

  for (var i = index; i < pageData.lines.length; i++) {
    if (pageData.lines[i].words.isNotEmpty) {
      final parts = pageData.lines[i].words.first.verseKey.split(':');
      if (parts.length == 2) {
        surah = int.tryParse(parts[0]);
        isFirstVerse = parts[1] == '1';
      }
      break;
    }
  }

  if (surah == null || !isFirstVerse) {
    return (slot: SurahOpeningSlot.none, surah: null);
  }

  var blockStart = index;
  while (blockStart > 0 && pageData.lines[blockStart - 1].words.isEmpty) {
    blockStart--;
  }
  var blockEnd = index;
  while (blockEnd + 1 < pageData.lines.length &&
      pageData.lines[blockEnd + 1].words.isEmpty) {
    blockEnd++;
  }

  final slot = resolveOpeningSlot(
    surah: surah,
    relativeIndex: index - blockStart,
    blockSize: blockEnd - blockStart + 1,
  );
  return (slot: slot, surah: surah);
}

/// Renders the decoration for a reserved empty line at a surah opening:
/// the ornamental header, the basmalah, both stacked (when a single empty line
/// is reserved), or plain spacing.
class _SurahOpeningLine extends StatelessWidget {
  final QCFPageData pageData;
  final int index;
  final double lineHeight;
  final MushafThemeData theme;

  const _SurahOpeningLine({
    required this.pageData,
    required this.index,
    required this.lineHeight,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    final opening = _resolveOpening(pageData, index);
    final surah = opening.surah;

    if (surah == null) return SizedBox(height: lineHeight);

    switch (opening.slot) {
      case SurahOpeningSlot.header:
        return _centered(_SurahHeaderWidget(surahNumber: surah, theme: theme));
      case SurahOpeningSlot.basmalah:
        return _centered(_BasmalahWidget(theme: theme));
      case SurahOpeningSlot.headerWithBasmalah:
        // Only one empty line is reserved for this opening, so scale the header
        // and basmalah together to fit a single line height without overflow.
        return SizedBox(
          height: lineHeight,
          width: double.infinity,
          child: LayoutBuilder(
            builder: (context, constraints) => FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                width: constraints.maxWidth,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _SurahHeaderWidget(surahNumber: surah, theme: theme),
                    _BasmalahWidget(theme: theme),
                  ],
                ),
              ),
            ),
          ),
        );
      case SurahOpeningSlot.none:
        return SizedBox(height: lineHeight);
    }
  }

  Widget _centered(Widget child) => Container(
        height: lineHeight,
        width: double.infinity,
        alignment: Alignment.center,
        child: child,
      );
}

class _SurahHeaderWidget extends StatelessWidget {
  final int surahNumber;
  final MushafThemeData theme;

  const _SurahHeaderWidget({required this.surahNumber, required this.theme});

  @override
  Widget build(BuildContext context) {
    final surahName = quran.getSurahNameArabic(surahNumber);
    final frameColor = theme.surahHeaderColor;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return LayoutBuilder(
      builder: (context, constraints) {
        final bannerHeight = 44.0;
        final bannerWidth = constraints.maxWidth - 40;

        return Container(
          width: double.infinity,
          margin: const EdgeInsets.symmetric(horizontal: 20),
          height: bannerHeight,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Symmetric ornamental banner frame (gold border only)
              CustomPaint(
                size: Size(bannerWidth, bannerHeight),
                painter: _SurahBannerPainter(
                  fillColor: frameColor.withValues(alpha: isDark ? 0.16 : 0.10),
                  borderColor: frameColor,
                  isDark: isDark,
                ),
              ),

              // Surah name centered inside the banner — reads in text color so
              // it stays sharp (black on cream / white on night).
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'سُورَةُ $surahName',
                    textAlign: TextAlign.center,
                    textDirection: TextDirection.rtl,
                    style: GoogleFonts.amiri(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: theme.textColor,
                      height: 1.4,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Custom painter for the ornamental Surah banner frame
/// Draws a rectangular cartouche with decorative pointed/curved ends
class _SurahBannerPainter extends CustomPainter {
  final Color fillColor;
  final Color borderColor;
  final bool isDark;

  _SurahBannerPainter({
    required this.fillColor,
    required this.borderColor,
    required this.isDark,
  });

  /// Builds a perfectly mirror-symmetric cartouche: flat top/bottom edges with
  /// identical pointed lobes on the left and right. [inset] shrinks the shape
  /// uniformly so the same geometry can draw the inner decorative border.
  Path _bannerPath(double w, double h, double lobeW, double inset) {
    final top = inset;
    final bottom = h - inset;
    final midY = h / 2;
    final left = inset;
    final right = w - inset;
    final leftBase = lobeW;
    final rightBase = w - lobeW;

    return Path()
      ..moveTo(leftBase, top)
      ..lineTo(rightBase, top)
      // right lobe out to the tip then back
      ..quadraticBezierTo(rightBase + lobeW * 0.5, top, right, midY)
      ..quadraticBezierTo(rightBase + lobeW * 0.5, bottom, rightBase, bottom)
      ..lineTo(leftBase, bottom)
      // left lobe out to the tip then back
      ..quadraticBezierTo(leftBase - lobeW * 0.5, bottom, left, midY)
      ..quadraticBezierTo(leftBase - lobeW * 0.5, top, leftBase, top)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final lobeW = 20.0;

    final outerPath = _bannerPath(w, h, lobeW, 0);

    // Fill.
    canvas.drawPath(
      outerPath,
      Paint()
        ..color = fillColor
        ..style = PaintingStyle.fill,
    );

    // Outer border.
    canvas.drawPath(
      outerPath,
      Paint()
        ..color = borderColor.withValues(alpha: isDark ? 0.8 : 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round,
    );

    // Inner decorative border, uniformly inset for symmetry.
    final innerPath = _bannerPath(w, h, lobeW + 2.0, 3.0);
    canvas.drawPath(
      innerPath,
      Paint()
        ..color = borderColor.withValues(alpha: isDark ? 0.4 : 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..strokeJoin = StrokeJoin.round,
    );

    // Decorative diamond accents centered at each lobe tip.
    final dotPaint = Paint()
      ..color = borderColor.withValues(alpha: isDark ? 0.9 : 0.8)
      ..style = PaintingStyle.fill;
    _drawDiamond(canvas, Offset(lobeW * 0.45, h * 0.5), 2.5, dotPaint);
    _drawDiamond(canvas, Offset(w - lobeW * 0.45, h * 0.5), 2.5, dotPaint);
  }

  void _drawDiamond(Canvas canvas, Offset center, double radius, Paint paint) {
    final path = Path()
      ..moveTo(center.dx, center.dy - radius)
      ..lineTo(center.dx + radius, center.dy)
      ..lineTo(center.dx, center.dy + radius)
      ..lineTo(center.dx - radius, center.dy)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _SurahBannerPainter oldDelegate) =>
      fillColor != oldDelegate.fillColor ||
      borderColor != oldDelegate.borderColor ||
      isDark != oldDelegate.isDark;
}

class _BasmalahWidget extends StatelessWidget {
  final MushafThemeData theme;
  const _BasmalahWidget({required this.theme});

  @override
  Widget build(BuildContext context) {
    // Tint the basmalah with the reading text color so the opening block reads
    // cohesively (ink-black on cream, white on night) rather than gold-only.
    final basmalahColor = theme.textColor;

    return SizedBox(
      height: 45,
      width: double.infinity,
      child: ColorFiltered(
        colorFilter: ColorFilter.mode(basmalahColor, BlendMode.srcIn),
        child: FittedBox(
          fit: BoxFit.contain,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 40),
            child: Text(
              '\uFDFD', // Unicode Basmala ligature — renders full calligraphic بسم الله الرحمن الرحيم
              textAlign: TextAlign.center,
              style: GoogleFonts.amiriQuran(
                fontSize: 60,
                height: 1.5,
              ),
            ),
          ),
        ),
      ),
    );
  }
}




class _LineWidget extends StatelessWidget {
  final QCFLine line;
  final MushafThemeData theme;
  final String fontFamily;
  final double fontSize;
  final double lineHeightMultiplier;
  final bool isWirdMode;
  final bool revealAll;
  final int revealedCount;
  final int? currentSurah;
  final int? currentAyah;
  final Function(QCFWordPosition) onWordTap;

  const _LineWidget({
    required this.line,
    required this.theme,
    required this.fontFamily,
    required this.fontSize,
    this.lineHeightMultiplier = 1.6,
    required this.isWirdMode,
    required this.revealAll,
    required this.revealedCount,
    required this.onWordTap,
    this.currentSurah,
    this.currentAyah,
  });

  @override
  Widget build(BuildContext context) {
    // Style configuration
    final textStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: fontSize,
      color: theme.textColor,
      height: lineHeightMultiplier,
    );

    if (line.isEmpty) {
      if (line.glyphs.isEmpty) return const SizedBox.shrink();
      // Render decorative line (header/footer) without interactivity
      return Text(
        line.glyphs,
        textScaler: TextScaler.noScaling,
        style: textStyle,
        textAlign: TextAlign.center,
        textDirection: TextDirection.rtl,
      );
    }

    // Main Quranic text line with interactivity wrapped in FittedBox
    return SizedBox(
      width: double.infinity,
      child: FittedBox(
        fit: BoxFit.scaleDown, // Only shrink if too wide
        child: RichText(
          textAlign: TextAlign.justify,
          textDirection: TextDirection.rtl,
          textScaler: TextScaler.noScaling,
          softWrap: false,
          text: TextSpan(
            style: textStyle,
            children:
                line.words.map<InlineSpan>((word) {
                  // Word is hidden whenever Hide Verses is active (!revealAll),
                  // word has not yet been progressively revealed, and it is not
                  // a verse-end medallion.
                  final isHidden =
                      !revealAll &&
                      word.wordId > revealedCount &&
                      word.charType != 'end';

                  final isActive =
                      currentSurah != null &&
                      currentAyah != null &&
                      word.surahNumber == currentSurah &&
                      word.verseNumber == currentAyah;

                  // Verse-end markers render as a decorative medallion with the
                  // verse number centered, matching the Wahi reference.
                  if (word.charType == 'end') {
                    final number = word.textUthmani.isNotEmpty
                        ? word.textUthmani
                        : _toArabicDigits(word.verseNumber);
                    return WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: fontSize * 0.04,
                        ),
                        child: GestureDetector(
                          onLongPress: () => onWordTap(word),
                          child: MushafVerseMarker(
                            number: number,
                            size: fontSize * 0.84,
                            theme: theme,
                          ),
                        ),
                      ),
                    );
                  }

                  var text = word.codeV2;
                  // Add space for justification logic
                  text += " ";

                  return TextSpan(
                    text: text,
                    style: TextStyle(
                      backgroundColor:
                          isActive
                              ? theme.primaryColorAccent.withValues(alpha: 0.25)
                              : Colors.transparent,
                      color:
                          isHidden
                              ? Colors.transparent
                              : isActive
                              ? theme.primaryColorAccent
                              : theme.textColor,
                      shadows:
                          isActive
                              ? [
                                Shadow(
                                  color: theme.primaryColorAccent.withValues(alpha: 
                                    0.6,
                                  ),
                                  blurRadius: 15,
                                ),
                              ]
                              : null,
                    ),
                    recognizer:
                        LongPressGestureRecognizer()
                          ..onLongPress = () => onWordTap(word),
                  );
                }).toList(),
          ),
        ),
      ),
    );
  }
}

String _toArabicDigits(int value) {
  const westernDigits = '0123456789';
  const arabicDigits = '٠١٢٣٤٥٦٧٨٩';
  var str = value.toString();
  for (var i = 0; i < westernDigits.length; i++) {
    str = str.replaceAll(westernDigits[i], arabicDigits[i]);
  }
  return str;
}

// Custom 2-Finger Swipe Detector
class _TwoFingerSwipeDetector extends StatefulWidget {
  final Widget child;
  final VoidCallback onSwipeUp;
  final VoidCallback onSwipeDown;

  const _TwoFingerSwipeDetector({
    required this.child,
    required this.onSwipeUp,
    required this.onSwipeDown,
  });

  @override
  State<_TwoFingerSwipeDetector> createState() =>
      _TwoFingerSwipeDetectorState();
}

class _TwoFingerSwipeDetectorState extends State<_TwoFingerSwipeDetector> {
  final Map<int, Offset> _pointers = {};
  DateTime? _lastSwipeTime;
  static const _swipeCooldown = Duration(milliseconds: 500);
  static const _minSwipeDistance = 50.0;

  void _onPointerDown(PointerDownEvent event) {
    _pointers[event.pointer] = event.position;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_pointers.containsKey(event.pointer)) return;

    // We strictly want 2 fingers
    if (_pointers.length != 2) return;

    final startParams = _pointers[event.pointer]!;
    final diff = event.position.dy - startParams.dy;

    // Check if enough distance moved
    if (diff.abs() > _minSwipeDistance) {
      final now = DateTime.now();
      if (_lastSwipeTime == null ||
          now.difference(_lastSwipeTime!) > _swipeCooldown) {
        if (diff > 0) {
          widget.onSwipeDown();
        } else {
          widget.onSwipeUp();
        }
        _lastSwipeTime = now;
      }
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    _pointers.remove(event.pointer);
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _pointers.remove(event.pointer);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: widget.child,
    );
  }
}
