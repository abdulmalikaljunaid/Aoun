import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

const int _minValidFontBytes = 10 * 1024; // 10 KB sanity check

Directory? _cachedDir;

Future<Directory> _getFontsDir() async {
  if (_cachedDir != null && _cachedDir!.existsSync()) {
    return _cachedDir!;
  }
  final baseDir = await getApplicationSupportDirectory();
  final dir = Directory('${baseDir.path}${Platform.pathSeparator}qcf_fonts');
  if (!dir.existsSync()) {
    await dir.create(recursive: true);
  }
  _cachedDir = dir;
  return dir;
}

String _fontFileName(int pageNumber) =>
    'QCF2${pageNumber.toString().padLeft(3, '0')}.ttf';

/// Reads cached QCF2 font bytes from persistent device storage, or null if missing.
Future<Uint8List?> readCachedFontBytes(int pageNumber) async {
  try {
    final dir = await _getFontsDir();
    final file = File('${dir.path}${Platform.pathSeparator}${_fontFileName(pageNumber)}');
    if (!await file.exists()) return null;
    final length = await file.length();
    if (length < _minValidFontBytes) {
      await file.delete().catchError((_) => file);
      return null;
    }
    return await file.readAsBytes();
  } catch (e) {
    debugPrint('QCFFontDiskCache: read failed for page $pageNumber: $e');
    return null;
  }
}

/// Atomically writes QCF2 font bytes to persistent device storage.
Future<void> writeCachedFontBytes(int pageNumber, Uint8List bytes) async {
  if (bytes.length < _minValidFontBytes) return;
  try {
    final dir = await _getFontsDir();
    final targetPath = '${dir.path}${Platform.pathSeparator}${_fontFileName(pageNumber)}';
    final tempFile = File('$targetPath.part');
    await tempFile.writeAsBytes(bytes, flush: true);
    final targetFile = File(targetPath);
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    await tempFile.rename(targetPath);
  } catch (e) {
    debugPrint('QCFFontDiskCache: write failed for page $pageNumber: $e');
  }
}

/// Counts how many QCF2 page fonts are currently cached on disk.
Future<int> countCachedFontFiles() async {
  try {
    final dir = await _getFontsDir();
    if (!await dir.exists()) return 0;
    var count = 0;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File && entity.path.endsWith('.ttf')) {
        count++;
      }
    }
    return count;
  } catch (_) {
    return 0;
  }
}

/// Clears all downloaded QCF2 fonts from disk cache.
Future<void> clearCachedFontFiles() async {
  try {
    final dir = await _getFontsDir();
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
    _cachedDir = null;
  } catch (e) {
    debugPrint('QCFFontDiskCache: clear failed: $e');
  }
}
