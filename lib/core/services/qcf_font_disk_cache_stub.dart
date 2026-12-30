import 'dart:typed_data';

/// Web/non-IO stub: browser HTTP cache handles persistence on web.
Future<Uint8List?> readCachedFontBytes(int pageNumber) async => null;

Future<void> writeCachedFontBytes(int pageNumber, Uint8List bytes) async {}

Future<int> countCachedFontFiles() async => 0;

Future<Set<int>> listCachedFontPages() async => <int>{};

Future<void> clearCachedFontFiles() async {}
