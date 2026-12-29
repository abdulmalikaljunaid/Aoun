import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:quran_connect/core/services/qcf_font_disk_cache.dart';

/// Service to manage King Fahad Complex QCF v2 fonts for each Mushaf page (1–604).
///
/// Architecture for minimal app size (~25–30 MB instead of ~170 MB) with
/// 100% identical Mushaf typography:
/// - Pages 1–2 (`QCF2001.ttf`, `QCF2002.ttf`) are bundled in `pubspec.yaml`
///   for instant offline launch (Al-Fatiha & start of Al-Baqarah).
/// - Pages 3–604 are loaded lazily on demand:
///   1. Memory check (0 ms if already registered this session).
///   2. Persistent on-disk cache (`<appSupportDir>/qcf_fonts/`, < 5 ms,
///      works 100% offline forever once visited).
///   3. Network download from jsDelivr CDN (with GitHub Raw fallback),
///      saved atomically to disk and registered via Flutter's [FontLoader].
/// - Adjacent pages (`page - 2 .. page + 4`) are preloaded silently in the
///   background so turning pages feels instant.
class QCFFontService {
  static final QCFFontService _instance = QCFFontService._internal();
  factory QCFFontService() => _instance;
  QCFFontService._internal();

  static const int totalPages = 604;
  static const int _minValidFontBytes = 10 * 1024;

  /// Pages bundled directly in `pubspec.yaml` (Al-Fatiha & start of Al-Baqarah).
  static const Set<int> _bundledPages = <int>{1, 2};

  static const List<String> _cdnBases = <String>[
    'https://cdn.jsdelivr.net/gh/mustafa0x/qpc-fonts@master/mushaf-v2',
    'https://raw.githubusercontent.com/mustafa0x/qpc-fonts/master/mushaf-v2',
  ];

  final Set<int> _loadedPages = <int>{..._bundledPages};
  final Map<int, Future<bool>> _inFlightLoads = <int, Future<bool>>{};

  /// Synchronously checks whether [pageNumber]'s font is already registered in memory.
  bool isFontLoaded(int pageNumber) {
    if (pageNumber < 1 || pageNumber > totalPages) return false;
    return _loadedPages.contains(pageNumber);
  }

  /// Get font family name for a specific page.
  /// Returns the specific font for the page, or 'QCF2_001' as fallback.
  String getFontFamilyForPage(int pageNumber, {bool useFallback = false}) {
    if (pageNumber < 1 || pageNumber > totalPages) {
      return 'QCF2_001';
    }
    return 'QCF2_${pageNumber.toString().padLeft(3, '0')}';
  }

  /// Get font file path for a specific page.
  String getFontAssetPath(int pageNumber) {
    if (pageNumber < 1 || pageNumber > totalPages) {
      return 'assets/fonts/QCF2001.ttf';
    }
    final paddedNumber = pageNumber.toString().padLeft(3, '0');
    return 'assets/fonts/QCF2$paddedNumber.ttf';
  }

  /// Ensures [pageNumber]'s font is registered in Flutter's font engine,
  /// then preloads adjacent pages in the background.
  Future<bool> loadFontForPage(
    int pageNumber, {
    bool preloadNeighbors = true,
  }) async {
    if (pageNumber < 1 || pageNumber > totalPages) return false;

    final ok = await _loadSingleFont(pageNumber);
    if (ok && preloadNeighbors) {
      // Warm 2 pages behind and 4 pages ahead in the background.
      unawaited(preloadFonts(pageNumber - 2, pageNumber + 4));
    }
    return ok;
  }

  Future<bool> _loadSingleFont(int pageNumber) {
    if (_loadedPages.contains(pageNumber)) {
      return Future<bool>.value(true);
    }
    final existing = _inFlightLoads[pageNumber];
    if (existing != null) return existing;

    final future = _resolveAndRegisterFont(pageNumber).whenComplete(() {
      _inFlightLoads.remove(pageNumber);
    });
    _inFlightLoads[pageNumber] = future;
    return future;
  }

  Future<bool> _resolveAndRegisterFont(int pageNumber) async {
    // 1. Try persistent on-disk cache first (instant & 100% offline on mobile/desktop).
    Uint8List? bytes = await readCachedFontBytes(pageNumber);

    // 2. If not cached yet, fetch from CDN (with fallback) and persist to disk.
    if (bytes == null) {
      bytes = await _downloadFontBytes(pageNumber);
      if (bytes == null) return false;
      unawaited(writeCachedFontBytes(pageNumber, bytes));
    }

    // 3. Register with Flutter engine's FontLoader.
    try {
      final family = getFontFamilyForPage(pageNumber);
      final loader = FontLoader(family);
      loader.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
      await loader.load();
      _loadedPages.add(pageNumber);
      return true;
    } catch (e) {
      debugPrint('QCFFontService: FontLoader failed for page $pageNumber: $e');
      return false;
    }
  }

  Future<Uint8List?> _downloadFontBytes(int pageNumber) async {
    final padded = pageNumber.toString().padLeft(3, '0');
    final fileName = 'QCF2$padded.ttf';

    for (final base in _cdnBases) {
      final url = Uri.parse('$base/$fileName');
      try {
        final response = await http
            .get(url)
            .timeout(const Duration(seconds: 15));
        if (response.statusCode == 200 &&
            response.bodyBytes.length >= _minValidFontBytes) {
          return response.bodyBytes;
        }
      } catch (e) {
        debugPrint('QCFFontService: download failed ($url): $e');
      }
    }
    return null;
  }

  /// Preload fonts for a range of pages in the background.
  Future<void> preloadFonts(int startPage, int endPage) async {
    final clampedStart = startPage.clamp(1, totalPages);
    final clampedEnd = endPage.clamp(1, totalPages);
    for (var p = clampedStart; p <= clampedEnd; p++) {
      if (!_loadedPages.contains(p) && !_inFlightLoads.containsKey(p)) {
        unawaited(_loadSingleFont(p));
      }
    }
  }

  /// Returns the number of pages ready offline (bundled + cached on disk).
  Future<int> getCachedFontsCount() async {
    final diskCount = await countCachedFontFiles();
    return (_bundledPages.length + diskCount).clamp(0, totalPages);
  }

  /// Downloads and caches all 604 Mushaf page fonts for full offline reading.
  Future<bool> downloadAllFonts({
    void Function(int completed, int total)? onProgress,
    int concurrency = 6,
  }) async {
    var completed = 0;
    var cursor = 1;
    var allOk = true;

    Future<void> worker() async {
      while (true) {
        final page = cursor++;
        if (page > totalPages) return;
        final ok = await _loadSingleFont(page);
        if (!ok) {
          allOk = false;
        }
        completed++;
        onProgress?.call(completed, totalPages);
      }
    }

    await Future.wait(List.generate(concurrency, (_) => worker()));
    return allOk;
  }

  /// Clear in-memory tracking (and optionally disk cache).
  Future<void> clearCache({bool includeDisk = false}) async {
    _loadedPages
      ..clear()
      ..addAll(_bundledPages);
    _inFlightLoads.clear();
    if (includeDisk) {
      await clearCachedFontFiles();
    }
  }
}
