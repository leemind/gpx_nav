import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// A flutter_map [TileProvider] that persists downloaded tiles to the app's
/// own storage, rather than a platform cache directory the OS is free to
/// clear (which is what flutter_map's built-in caching uses, and what
/// tripped this project up in an earlier attempt with a heavier plugin).
/// Once a tile's been downloaded, it stays available offline indefinitely -
/// the whole point on a ride where cell coverage is patchy and there's no
/// chance to re-fetch a missing tile.
///
/// It's deliberately simple: a tile that's already on disk is used
/// directly, with no network request at all - so there's nothing to fail,
/// and no "fresher" version to trade it for. OSM base tiles don't change
/// often enough to justify that trade anyway. Only a tile that's never been
/// seen before touches the network - if that fails (no signal, timeout,
/// server error), there's nothing to fall back to for that one tile, and
/// flutter_map shows its usual error/placeholder for it.
///
/// Clearing the cache is a manual action (see [clearCache]) - it never
/// expires or shrinks on its own.
class PersistentTileProvider extends TileProvider {
  PersistentTileProvider({super.headers});

  static Directory? _cacheDir;

  static Future<Directory> _ensureCacheDir() async {
    final existing = _cacheDir;
    if (existing != null) return existing;

    // Application support, not temporary/cache directories - those are the
    // ones an OS may clear under storage pressure without asking.
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}/tile_cache');
    await dir.create(recursive: true);
    return _cacheDir = dir;
  }

  static String _fileNameFor(String url) {
    // Tile URLs are already unique per tile (z/x/y baked into the path) -
    // just make the URL filesystem-safe to use directly as a filename.
    return '${url.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_')}.tile';
  }

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    final url = getTileUrl(coordinates, options);
    return _PersistentTileImage(url: url, headers: headers);
  }

  /// Deletes every cached tile. There's no automatic expiry, so this is the
  /// only way the cache shrinks - wire it to a settings/debug action if you
  /// want one exposed in the UI.
  static Future<void> clearCache() async {
    final dir = await _ensureCacheDir();
    if (await dir.exists()) await dir.delete(recursive: true);
    _cacheDir = null;
  }

  /// Total size of everything cached so far, in bytes - handy for a
  /// settings screen ("X MB of map data cached").
  static Future<int> cacheSizeBytes() async {
    final dir = await _ensureCacheDir();
    if (!await dir.exists()) return 0;

    var total = 0;
    await for (final entity in dir.list()) {
      if (entity is File) total += await entity.length();
    }
    return total;
  }
}

class _PersistentTileImage extends ImageProvider<_PersistentTileImage> {
  final String url;
  final Map<String, String> headers;

  const _PersistentTileImage({required this.url, required this.headers});

  @override
  Future<_PersistentTileImage> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture(this);
  }

  @override
  ImageStreamCompleter loadImage(_PersistentTileImage key, ImageDecoderCallback decode) {
    return MultiFrameImageStreamCompleter(
      codec: _load(decode),
      scale: 1.0,
      debugLabel: url,
    );
  }

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final dir = await PersistentTileProvider._ensureCacheDir();
    final file = File('${dir.path}/${PersistentTileProvider._fileNameFor(url)}');

    if (await file.exists()) {
      final cached = await file.readAsBytes();
      return decode(await ui.ImmutableBuffer.fromUint8List(cached));
    }

    final response =
        await http.get(Uri.parse(url), headers: headers).timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode} for tile', uri: Uri.parse(url));
    }

    final bytes = response.bodyBytes;
    // Write to a temp file then rename, so a crash mid-write can't leave a
    // corrupt file that fails to decode forever after.
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(file.path);

    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) => other is _PersistentTileImage && other.url == url;

  @override
  int get hashCode => url.hashCode;
}
