// ignore_for_file: avoid_print
import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart';

/// Model for a word position in the QCF page
class QCFWordPosition {
  final int wordId;
  final int surahNumber;
  final int verseNumber;
  final String codeV2; // Changed from codeV1
  final String textUthmani;
  final String charType;

  QCFWordPosition({
    required this.wordId,
    required this.surahNumber,
    required this.verseNumber,
    required this.codeV2,
    required this.textUthmani,
    required this.charType,
  });

  String get verseKey => '$surahNumber:$verseNumber';

  factory QCFWordPosition.fromJson(Map<String, dynamic> json) {
    // Parse verse_key "2:1" if available, or fallback
    int surah = 0;
    int verse = 0;
    if (json['verse_key'] != null) {
      final parts = (json['verse_key'] as String).split(':');
      if (parts.length == 2) {
        surah = int.tryParse(parts[0]) ?? 0;
        verse = int.tryParse(parts[1]) ?? 0;
      }
    } else {
      surah = json['surah_number'] as int? ?? 0;
      verse = json['verse_number'] as int? ?? 0;
    }

    return QCFWordPosition(
      wordId: json['word_id'] as int? ?? 0,
      surahNumber: surah,
      verseNumber: verse,
      codeV2: json['code_v2'] as String? ?? '', // V2 glyph
      textUthmani: json['text_uthmani'] as String? ?? '',
      charType: json['char_type'] as String? ?? 'word',
    );
  }
}

/// Model for a line in the Quran page
class QCFLine {
  final int lineNumber;
  final String glyphs; // Constructed from words
  final List<QCFWordPosition> words;

  QCFLine({
    required this.lineNumber,
    required this.glyphs,
    this.words = const [],
  });

  factory QCFLine.fromJson(Map<String, dynamic> json) {
    final wordsList =
        (json['words'] as List<dynamic>?)
            ?.map((w) => QCFWordPosition.fromJson(w))
            .toList() ??
        [];

    // Construct full line glyphs for decorative or legacy use
    // Using codeV2 from words
    final constructedGlyphs = wordsList.map((w) => w.codeV2).join(' ');

    return QCFLine(
      lineNumber: json['line_number'] as int,
      glyphs: constructedGlyphs,
      words: wordsList,
    );
  }

  bool get isEmpty => words.isEmpty;
}

/// Model for a complete Quran page with 15 lines
class QCFPageData {
  final int pageNumber;
  final List<QCFLine> lines; // Always 15 lines

  QCFPageData({required this.pageNumber, required this.lines});
}

/// Service to load and process Quran page data from the new QCF V2 mapping
class QCFPageService {
  static final QCFPageService _instance = QCFPageService._internal();
  factory QCFPageService() => _instance;
  QCFPageService._internal();

  // Cache pages as they are loaded
  final Map<int, QCFPageData> _cachedPages = {};

  // Track loading futures to dedup requests
  final Map<int, Future<QCFPageData>> _loadingPages = {};

  /// Load page data (Lazy load individual file)
  Future<QCFPageData> loadPage(int pageNumber) async {
    if (_cachedPages.containsKey(pageNumber)) {
      return _cachedPages[pageNumber]!;
    }

    if (_loadingPages.containsKey(pageNumber)) {
      return _loadingPages[pageNumber]!;
    }

    final future = _loadPageFromFile(pageNumber);
    _loadingPages[pageNumber] = future;

    try {
      final page = await future;
      _cachedPages[pageNumber] = page;
      _loadingPages.remove(pageNumber);
      return page;
    } catch (e) {
      _loadingPages.remove(pageNumber);
      rethrow;
    }
  }

  Future<QCFPageData> _loadPageFromFile(int pageNumber) async {
    try {
      final pageStr = pageNumber.toString().padLeft(3, '0');
      String jsonString;
      try {
        final byteData = await rootBundle.load(
          'assets/quran_data_v2/page_$pageStr.json.gz',
        );
        final bytes = byteData.buffer.asUint8List();
        final isGzip = bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b;
        final decodedBytes = isGzip ? GZipDecoder().decodeBytes(bytes) : bytes;
        jsonString = utf8.decode(decodedBytes);
      } catch (_) {
        // Fallback to uncompressed json if .gz is not available
        jsonString = await rootBundle.loadString(
          'assets/quran_data_v2/page_$pageStr.json',
        );
      }
      final Map<String, dynamic> jsonMap = json.decode(jsonString);

      final pageNum = jsonMap['page_number'] as int;
      final linesJson = jsonMap['lines'] as List;

      final lines = linesJson.map((l) => QCFLine.fromJson(l)).toList();

      return QCFPageData(pageNumber: pageNum, lines: lines);
    } catch (e) {
      print('QCFPageService: Error loading page $pageNumber: $e');
      rethrow;
    }
  }

  void clearCache() {
    _cachedPages.clear();
    _loadingPages.clear();
  }
}
