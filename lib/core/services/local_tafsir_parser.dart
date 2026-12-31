import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:quran_connect/core/models/tafsir_model.dart';

/// Parser for local Tafsir Mouaser file
class LocalTafsirParser {
  static Map<String, Tafsir>? _cache;
  static bool _isLoading = false;
  static const String _gzAssetPath = 'assets/tafsir_data/tafseerMouaser_v03.json.gz';
  static const String _csvAssetPath = 'assets/tafsir_data/tafseerMouaser_v03.csv';

  /// Get tafsir for a specific surah and ayah
  Future<Tafsir?> getTafsir(int surah, int ayah) async {
    await _loadIfNeeded();
    final key = '$surah:$ayah';
    final result = _cache?[key];
    if (result == null) {
      debugPrint('Tafsir not found for key: $key');
      debugPrint('Cache size: ${_cache?.length ?? 0}');
      // Debug: show some keys in cache
      if (_cache != null && _cache!.isNotEmpty) {
        final sampleKeys = _cache!.keys.take(5).toList();
        debugPrint('Sample keys in cache: $sampleKeys');
      }
    }
    return result;
  }

  /// Check if data is loaded
  bool get isLoaded => _cache != null;

  /// Get total number of loaded tafsirs
  int get count => _cache?.length ?? 0;

  /// Load Tafsir file from assets if not already loaded
  Future<void> _loadIfNeeded() async {
    if (_cache != null) return;
    if (_isLoading) {
      // Wait for ongoing load
      while (_isLoading) {
        await Future.delayed(const Duration(milliseconds: 100));
      }
      return;
    }

    _isLoading = true;
    try {
      // 1. Try loading compressed JSON first (50x faster and tiny footprint)
      try {
        debugPrint('Loading compressed Tafsir Mouaser from $_gzAssetPath');
        final ByteData gzData = await rootBundle.load(_gzAssetPath);
        final rawBytes = gzData.buffer.asUint8List();
        final isGzip =
            rawBytes.length >= 2 && rawBytes[0] == 0x1f && rawBytes[1] == 0x8b;
        final decompressed =
            isGzip ? GZipDecoder().decodeBytes(rawBytes) : rawBytes;
        final String jsonContent = utf8.decode(decompressed);
        final Map<String, dynamic> rawMap = json.decode(jsonContent);
        final Map<String, Tafsir> tafsirs = {};
        rawMap.forEach((key, val) {
          final parts = key.split(':');
          if (parts.length == 2) {
            final surah = int.tryParse(parts[0]) ?? 0;
            final ayah = int.tryParse(parts[1]) ?? 0;
            if (surah > 0 && ayah > 0) {
              tafsirs[key] = Tafsir(
                surah: surah,
                ayah: ayah,
                text: val as String,
                scholarName: 'التفسير الميسر',
                tafsirId: 1,
                language: 'Arabic',
              );
            }
          }
        });
        _cache = tafsirs;
        debugPrint('Loaded ${_cache!.length} tafsir entries from compressed json.gz');
        return;
      } catch (gzError) {
        debugPrint('Compressed tafsir not available ($gzError), attempting CSV fallback');
      }

      // 2. Fallback to raw CSV if compressed JSON is missing
      debugPrint('Loading local Tafsir Mouaser from CSV: $_csvAssetPath');
      final ByteData data = await rootBundle.load(_csvAssetPath);
      final String csvContent = utf8.decode(
        data.buffer.asUint8List(),
        allowMalformed: false,
      );
      _cache = await _parseCsv(csvContent);
      debugPrint('Loaded ${_cache!.length} tafsir entries from CSV file');
    } catch (e, stackTrace) {
      debugPrint('Error loading local Tafsir Mouaser: $e');
      debugPrint('Stack trace: $stackTrace');
      _cache = {}; // Empty cache to prevent retry loops
    } finally {
      _isLoading = false;
    }
  }

  /// Parse CSV content into Tafsir objects
  Future<Map<String, Tafsir>> _parseCsv(String csvContent) async {
    final Map<String, Tafsir> tafsirs = {};
    // Remove BOM if present and split by newlines
    String content = csvContent;
    if (content.startsWith('\uFEFF')) {
      content = content.substring(1);
    }
    final lines = content.split('\n');
    
    debugPrint('Total CSV lines: ${lines.length}');
    
    int successCount = 0;
    int errorCount = 0;
    
    // Skip header line (index 0)
    for (int i = 1; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;

      try {
        final tafsir = _parseCsvLine(line);
        if (tafsir != null) {
          final key = '${tafsir.surah}:${tafsir.ayah}';
          // Keep first occurrence if duplicate
          if (!tafsirs.containsKey(key)) {
            tafsirs[key] = tafsir;
            successCount++;
          } else {
            debugPrint('Duplicate entry for $key, keeping first');
          }
        } else {
          errorCount++;
          if (errorCount <= 5) {
            debugPrint('Failed to parse line $i: ${line.substring(0, line.length > 100 ? 100 : line.length)}');
          }
        }
      } catch (e) {
        errorCount++;
        if (errorCount <= 5) {
          debugPrint('Error parsing CSV line $i: $e');
        }
        // Continue with next line
      }
    }

    debugPrint('Parsed $successCount tafsir entries successfully, $errorCount errors');
    return tafsirs;
  }

  /// Parse a single CSV line into Tafsir object
  Tafsir? _parseCsvLine(String line) {
    try {
      // CSV format: id,jozz,page,sura_no,sura_name_en,sura_name_ar,line_start,line_end,aya_no,aya_text,aya_text_emlaey,aya_tafseer
      // Handle quoted fields that may contain commas
      final List<String> fields = _parseCsvFields(line);
      
      if (fields.length < 12) {
        debugPrint('Invalid CSV line (insufficient fields): ${fields.length}, expected 12');
        if (fields.isNotEmpty) {
          debugPrint('First field: ${fields[0]}, Last field: ${fields.length > 1 ? fields[fields.length - 1] : "N/A"}');
        }
        return null;
      }

      final surahStr = fields[3].trim(); // sura_no
      final ayahStr = fields[8].trim(); // aya_no
      final tafsirText = fields[11].trim(); // aya_tafseer

      final surah = int.tryParse(surahStr);
      final ayah = int.tryParse(ayahStr);

      if (surah == null || ayah == null || surah == 0 || ayah == 0) {
        if (surahStr.isNotEmpty || ayahStr.isNotEmpty) {
          debugPrint('Invalid surah or ayah: surah=$surahStr, ayah=$ayahStr');
        }
        return null;
      }

      if (tafsirText.isEmpty) {
        debugPrint('Empty tafsir text for surah=$surah, ayah=$ayah');
        return null;
      }

      // Clean and format HTML text - preserve structure but clean up
      final cleanedText = _cleanHtmlText(tafsirText);

      return Tafsir(
        surah: surah,
        ayah: ayah,
        text: cleanedText,
        scholarName: 'التفسير الميسر',
        tafsirId: 1,
        language: 'Arabic',
      );
    } catch (e, stackTrace) {
      debugPrint('Error parsing CSV line: $e');
      debugPrint('Stack trace: $stackTrace');
      return null;
    }
  }

  /// Parse CSV fields handling quoted strings
  List<String> _parseCsvFields(String line) {
    final List<String> fields = [];
    StringBuffer currentField = StringBuffer();
    bool inQuotes = false;

    for (int i = 0; i < line.length; i++) {
      final char = line[i];

      if (char == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          // Escaped quote (double quote)
          currentField.write('"');
          i++; // Skip next quote
        } else {
          // Toggle quote state
          inQuotes = !inQuotes;
        }
      } else if (char == ',' && !inQuotes) {
        // Field separator
        fields.add(currentField.toString());
        currentField.clear();
      } else {
        currentField.write(char);
      }
    }

    // Add last field
    fields.add(currentField.toString());

    return fields;
  }

  /// Clean HTML text - preserve structure but clean up unnecessary tags
  String _cleanHtmlText(String text) {
    // Replace HTML entities
    String cleaned = text
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&mdash;', '—')
        .replaceAll('&ndash;', '–');

    // Clean up span tags but preserve content
    // Match span tags with class='aya' or class="aya"
    final spanPatternSingle = RegExp(
      r"<span[^>]*class='aya'[^>]*>",
      caseSensitive: false,
    );
    final spanPatternDouble = RegExp(
      r'<span[^>]*class="aya"[^>]*>',
      caseSensitive: false,
    );
    cleaned = cleaned.replaceAll(spanPatternSingle, '');
    cleaned = cleaned.replaceAll(spanPatternDouble, '');
    cleaned = cleaned.replaceAll('</span>', '');

    // Remove other unnecessary HTML tags but keep structure
    cleaned = cleaned.replaceAll(
      RegExp(r'<[^>]+>'),
      '',
    );

    // Clean up multiple spaces
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();

    return cleaned;
  }

  /// Clear cache (for testing/debugging)
  static void clearCache() {
    _cache = null;
    _isLoading = false;
  }
}

