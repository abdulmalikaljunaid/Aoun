import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:quran_connect/core/services/qcf_font_disk_cache.dart';

/// Service to manage King Fahad Complex QCF v2 fonts for each Mushaf page (1–604).
///
/// Architecture for minimal APK/IPA size (~39 MB instead of ~167 MB) with
/// instant zero-spinner reading and 100% identical Mushaf typography:
/// - Pages 1–2 (`QCF2001.ttf`, `QCF2002.ttf`) are bundled in `pubspec.yaml`
///   for instant offline launch (Al-Fatiha & start of Al-Baqarah).
/// - On app startup ([startBackgroundSync]), silently downloads the remaining
///   fonts to permanent disk storage (`<appSupportDir>/qcf_fonts/`) in smart
///   priority order (Last-read page → Sunan surahs → Juz Amma → Al-Baqarah →
///   rest of Mushaf) with gentle concurrency and zero RAM bloat.
/// - Whenever the user actively reads a page ([loadFontForPage]), loads it
///   immediately (from memory in 0 ms, from disk in < 5 ms, or from CDN) and
///   preloads neighboring pages (`page - 3 .. page + 6`) into memory.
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
  final Set<int> _inFlightDiskCaches = <int>{};
  bool _backgroundSyncRunning = false;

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

  /// Starts a silent, resumable background sync that caches all 604 Mushaf
  /// fonts to disk in smart priority order while the user browses the app.
  ///
  /// Safe to call on app startup:
  /// - No-op on Web (`kIsWeb`).
  /// - No-op if already running or if all 604 fonts are already cached on disk.
  /// - Disk-only (does not register all 604 fonts in RAM), keeping memory tiny.
  Future<void> startBackgroundSync({
    int? priorityPage,
    int concurrency = 3,
  }) async {
    if (kIsWeb || _backgroundSyncRunning) return;
    _backgroundSyncRunning = true;

    try {
      final cachedOnDisk = await listCachedFontPages();
      final alreadyReady = <int>{..._bundledPages, ...cachedOnDisk};
      if (alreadyReady.length >= totalPages) {
        debugPrint('QCFFontService: all $totalPages Mushaf fonts cached offline.');
        return;
      }

      final queue = _buildPriorityQueue(
        alreadyReady: alreadyReady,
        priorityPage: priorityPage,
      );
      if (queue.isEmpty) return;

      debugPrint(
        'QCFFontService: silent background sync starting for ${queue.length} pages '
        '(${alreadyReady.length}/$totalPages already ready).',
      );

      var cursor = 0;
      Future<void> worker() async {
        while (true) {
          if (cursor >= queue.length) return;
          final page = queue[cursor++];
          // Yield briefly if user is actively loading a page so foreground reads win.
          if (_inFlightLoads.isNotEmpty) {
            await Future<void>.delayed(const Duration(milliseconds: 250));
          }
          await _cacheFontToDiskOnly(page);
        }
      }

      await Future.wait(List.generate(concurrency, (_) => worker()));
      debugPrint('QCFFontService: silent background sync pass finished.');
    } catch (e) {
      debugPrint('QCFFontService: background sync error (non-fatal): $e');
    } finally {
      _backgroundSyncRunning = false;
    }
  }

  /// Builds the smart download order:
  /// 1. User's last-read page + next 15 pages
  /// 2. All Sunan surahs (Al-Kahf, Al-Mulk, As-Sajdah, Al-Insan, Ar-Rahman,
  ///    Al-Waqiah, Yasin, Ayat Al-Kursi, end of Al-Baqarah)
  /// 3. Juz Amma (pages 582–604)
  /// 4. Start of Mushaf / Al-Baqarah (pages 3–21)
  /// 5. Remaining pages (1–604)
  List<int> _buildPriorityQueue({
    required Set<int> alreadyReady,
    int? priorityPage,
  }) {
    final added = <int>{...alreadyReady};
    final ordered = <int>[];

    void addPage(int p) {
      if (p >= 1 && p <= totalPages && added.add(p)) {
        ordered.add(p);
      }
    }

    void addRange(int start, int end) {
      for (var p = start; p <= end; p++) {
        addPage(p);
      }
    }

    // 1. User's last-read page + surrounding pages
    if (priorityPage != null && priorityPage >= 1 && priorityPage <= totalPages) {
      addRange(priorityPage, (priorityPage + 15).clamp(1, totalPages));
      addRange((priorityPage - 3).clamp(1, totalPages), priorityPage);
    }

    // 2. Sunan Surahs (frequently opened from Home & Sunan tab)
    addRange(293, 304); // Al-Kahf
    addRange(562, 564); // Al-Mulk
    addRange(415, 417); // As-Sajdah
    addRange(578, 580); // Al-Insan
    addRange(531, 537); // Ar-Rahman & Al-Waqiah
    addRange(440, 445); // Yasin
    addPage(42);        // Ayat Al-Kursi
    addPage(49);        // Last 2 ayahs of Al-Baqarah

    // 3. Juz Amma (pages 582–604)
    addRange(582, 604);

    // 4. Start of Mushaf (Juz 1)
    addRange(3, 21);

    // 5. All remaining pages sequentially
    addRange(1, totalPages);

    return ordered;
  }

  Future<void> _cacheFontToDiskOnly(int pageNumber) async {
    if (_bundledPages.contains(pageNumber) ||
        _inFlightDiskCaches.contains(pageNumber)) {
      return;
    }
    _inFlightDiskCaches.add(pageNumber);
    try {
      final existing = await readCachedFontBytes(pageNumber);
      if (existing != null) return;
      final bytes = await _downloadFontBytes(pageNumber);
      if (bytes != null) {
        await writeCachedFontBytes(pageNumber, bytes);
      }
    } catch (_) {
      // Silently ignore — will retry on next app session or on demand.
    } finally {
      _inFlightDiskCaches.remove(pageNumber);
    }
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
      // Warm 3 pages behind and 6 pages ahead into memory so swipes are instant.
      unawaited(preloadFonts(pageNumber - 3, pageNumber + 6));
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
    // 1. Try persistent on-disk cache first (< 5 ms & 100% offline on mobile/desktop).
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

  /// Preload fonts for a range of pages into memory in the background.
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

  /// Downloads and caches all 604 Mushaf page fonts to disk for full offline reading.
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
        await _cacheFontToDiskOnly(page);
        final ok = _bundledPages.contains(page) ||
            (await readCachedFontBytes(page)) != null;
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
