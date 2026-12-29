import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

/// Service to manage QCF v2 fonts for each Mushaf page (1–604).
///
/// - On Mobile (Android/iOS): fonts are bundled assets declared in `pubspec.yaml`.
/// - On Web (`kIsWeb`): fonts are loaded lazily on demand from jsDelivr CDN
///   (with browser HTTP + Service Worker caching) and adjacent pages are
///   preloaded in the background so initial PWA startup stays fast.
class QCFFontService {
  static final QCFFontService _instance = QCFFontService._internal();
  factory QCFFontService() => _instance;
  QCFFontService._internal();

  static const String _webFontCdnBase =
      'https://cdn.jsdelivr.net/gh/mustafa0x/qpc-fonts@master/mushaf-v2';

  final Set<int> _loadedWebPages = <int>{};
  final Map<int, Future<bool>> _inFlightWebLoads = <int, Future<bool>>{};

  /// Get font family name for a specific page.
  /// Returns the specific font for the page, or 'QCF2_001' as fallback.
  String getFontFamilyForPage(int pageNumber, {bool useFallback = false}) {
    if (pageNumber < 1 || pageNumber > 604) {
      return 'QCF2_001';
    }
    return 'QCF2_${pageNumber.toString().padLeft(3, '0')}';
  }

  /// Get font file path for a specific page.
  String getFontAssetPath(int pageNumber) {
    if (pageNumber < 1 || pageNumber > 604) {
      return 'assets/fonts/QCF2001.ttf';
    }
    final paddedNumber = pageNumber.toString().padLeft(3, '0');
    return 'assets/fonts/QCF2$paddedNumber.ttf';
  }

  /// Load font for a specific page.
  /// On mobile, fonts are bundled assets and immediately available.
  /// On web, fetches the page font lazily and preloads adjacent pages.
  Future<bool> loadFontForPage(int pageNumber) async {
    if (pageNumber < 1 || pageNumber > 604) return false;
    if (!kIsWeb) return true;

    final ok = await _loadSingleWebFont(pageNumber);
    if (ok) {
      // Warm adjacent pages in the background without blocking current render.
      if (pageNumber > 1) unawaited(_loadSingleWebFont(pageNumber - 1));
      if (pageNumber < 604) unawaited(_loadSingleWebFont(pageNumber + 1));
    }
    return ok;
  }

  Future<bool> _loadSingleWebFont(int pageNumber) {
    if (_loadedWebPages.contains(pageNumber)) {
      return Future<bool>.value(true);
    }
    final existing = _inFlightWebLoads[pageNumber];
    if (existing != null) return existing;

    final future = _fetchAndRegisterWebFont(pageNumber).whenComplete(() {
      _inFlightWebLoads.remove(pageNumber);
    });
    _inFlightWebLoads[pageNumber] = future;
    return future;
  }

  Future<bool> _fetchAndRegisterWebFont(int pageNumber) async {
    final padded = pageNumber.toString().padLeft(3, '0');
    final family = getFontFamilyForPage(pageNumber);
    final url = Uri.parse('$_webFontCdnBase/QCF2$padded.ttf');

    try {
      final response = await http.get(url);
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        return false;
      }
      final loader = FontLoader(family);
      loader.addFont(
        Future<ByteData>.value(ByteData.sublistView(response.bodyBytes)),
      );
      await loader.load();
      _loadedWebPages.add(pageNumber);
      return true;
    } catch (e) {
      debugPrint('QCFFontService: web font load failed for page $pageNumber: $e');
      return false;
    }
  }

  /// Preload fonts for a range of pages (useful for caching).
  Future<void> preloadFonts(int startPage, int endPage) async {
    if (!kIsWeb) return;
    final clampedStart = startPage.clamp(1, 604);
    final clampedEnd = endPage.clamp(1, 604);
    for (var p = clampedStart; p <= clampedEnd; p++) {
      unawaited(_loadSingleWebFont(p));
    }
  }

  /// Clear font cache tracking.
  void clearCache() {
    _loadedWebPages.clear();
    _inFlightWebLoads.clear();
  }
}
