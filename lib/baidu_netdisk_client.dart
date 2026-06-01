import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class BaiduPhoto {
  const BaiduPhoto({
    required this.fsId,
    required this.title,
    required this.date,
    required this.previewUrl,
    required this.originalUrl,
    required this.note,
  });

  final int fsId;
  final String title;
  final String date;
  final String previewUrl;
  final String originalUrl;
  final String note;

  String displayUrl({required bool highQuality}) {
    if (highQuality && originalUrl.isNotEmpty) return originalUrl;
    return previewUrl.isNotEmpty ? previewUrl : originalUrl;
  }
}

class BaiduToken {
  const BaiduToken({
    required this.accessToken,
    required this.refreshToken,
    required this.expireTimeSeconds,
  });

  final String accessToken;
  final String refreshToken;
  final int expireTimeSeconds;

  bool get expiresSoon {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return now + 300 >= expireTimeSeconds;
  }
}

class _PhotoDraft {
  const _PhotoDraft({
    required this.fsId,
    required this.title,
    required this.date,
    required this.previewUrl,
    required this.note,
  });

  final int fsId;
  final String title;
  final String date;
  final String previewUrl;
  final String note;
}

class BaiduNetdiskClient {
  const BaiduNetdiskClient({http.Client? httpClient})
    : _httpClient = httpClient;

  static const appKey = 'IPWAQnPDCPhkqs83NMqIFhtjGtkUzXEg';
  static const secretKey = 'd2Kxa58GmKzS4q8GIB3dsngZmeszYpd5';

  static const _initialAccessToken =
      '121.8e0d21c7799281f77eaffe0544d0fc9f.YGUi_sfqEsJOSqVztQIPhXUNmFOSEoByc0ogOwO.3y1VeA';
  static const _initialRefreshToken =
      '122.cc1d376c3421f9983b62716d86ce0a7e.YDs3nA49f24chqfYBXTY4B2xCSCSutIJo5NxMP8.yn6OKw';
  static const _initialSavedAtMilliseconds = 1780244065370;
  static const _initialExpiresInSeconds = 2592000;

  static const _accessTokenKey = 'baidu_access_token';
  static const _refreshTokenKey = 'baidu_refresh_token';
  static const _expireTimeKey = 'baidu_expire_time';

  final http.Client? _httpClient;

  Future<List<BaiduPhoto>> listPhotosRecursively({
    required String directory,
    int maxDepth = 6,
    int maxPhotos = 500,
  }) async {
    final client = _httpClient ?? http.Client();
    final shouldClose = _httpClient == null;

    try {
      final token = await _getValidToken(client);
      final drafts = <_PhotoDraft>[];
      await _scanDirectory(
        client: client,
        accessToken: token.accessToken,
        directory: directory,
        depth: 0,
        maxDepth: maxDepth,
        maxPhotos: maxPhotos,
        photos: drafts,
        visited: <String>{},
      );
      final originalUrls = await _loadOriginalUrls(
        client: client,
        accessToken: token.accessToken,
        fsIds: drafts.map((photo) => photo.fsId).toList(),
      );
      return drafts
          .map(
            (photo) => BaiduPhoto(
              fsId: photo.fsId,
              title: photo.title,
              date: photo.date,
              previewUrl: photo.previewUrl,
              originalUrl: originalUrls[photo.fsId] ?? '',
              note: photo.note,
            ),
          )
          .toList();
    } finally {
      if (shouldClose) client.close();
    }
  }

  Future<BaiduToken> _getValidToken(http.Client client) async {
    final prefs = await SharedPreferences.getInstance();
    var token = _readStoredToken(prefs) ?? _initialToken;
    await _storeToken(prefs, token);
    if (!token.expiresSoon) return token;

    token = await _refreshToken(client, token.refreshToken);
    await _storeToken(prefs, token);
    return token;
  }

  BaiduToken? _readStoredToken(SharedPreferences prefs) {
    final accessToken = prefs.getString(_accessTokenKey);
    final refreshToken = prefs.getString(_refreshTokenKey);
    final expireTime = prefs.getInt(_expireTimeKey);
    if (accessToken == null ||
        accessToken.isEmpty ||
        refreshToken == null ||
        refreshToken.isEmpty ||
        expireTime == null) {
      return null;
    }
    return BaiduToken(
      accessToken: accessToken,
      refreshToken: refreshToken,
      expireTimeSeconds: expireTime,
    );
  }

  BaiduToken get _initialToken {
    final savedAtSeconds = _initialSavedAtMilliseconds ~/ 1000;
    return BaiduToken(
      accessToken: _initialAccessToken,
      refreshToken: _initialRefreshToken,
      expireTimeSeconds: savedAtSeconds + _initialExpiresInSeconds,
    );
  }

  Future<void> _storeToken(SharedPreferences prefs, BaiduToken token) async {
    await prefs.setString(_accessTokenKey, token.accessToken);
    await prefs.setString(_refreshTokenKey, token.refreshToken);
    await prefs.setInt(_expireTimeKey, token.expireTimeSeconds);
  }

  Future<BaiduToken> _refreshToken(
    http.Client client,
    String refreshToken,
  ) async {
    final uri = Uri.https('openapi.baidu.com', '/oauth/2.0/token', {
      'grant_type': 'refresh_token',
      'refresh_token': refreshToken,
      'client_id': appKey,
      'client_secret': secretKey,
    });
    final response = await client.get(uri);
    final payload = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200 || payload['error'] != null) {
      if (payload['error'] == 'expired_token') {
        throw const BaiduNetdiskException('百度授权已失效，需要重新授权一次。');
      }
      throw BaiduNetdiskException('刷新百度授权失败：${response.body}');
    }

    final accessToken = payload['access_token'];
    final nextRefreshToken = payload['refresh_token'];
    final expiresIn = payload['expires_in'];
    if (accessToken is! String ||
        accessToken.isEmpty ||
        nextRefreshToken is! String ||
        nextRefreshToken.isEmpty ||
        expiresIn is! int) {
      throw BaiduNetdiskException('刷新百度授权失败：${response.body}');
    }

    final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return BaiduToken(
      accessToken: accessToken,
      refreshToken: nextRefreshToken,
      expireTimeSeconds: nowSeconds + expiresIn,
    );
  }

  Future<void> _scanDirectory({
    required http.Client client,
    required String accessToken,
    required String directory,
    required int depth,
    required int maxDepth,
    required int maxPhotos,
    required List<_PhotoDraft> photos,
    required Set<String> visited,
  }) async {
    if (depth > maxDepth ||
        photos.length >= maxPhotos ||
        visited.contains(directory)) {
      return;
    }
    visited.add(directory);

    final items = await _listDirectory(client, accessToken, directory);
    final folders = <String>[];

    for (final item in items) {
      if (item['isdir'] == 1) {
        final path = item['path'];
        if (path is String && path.isNotEmpty) folders.add(path);
        continue;
      }
      if (_isImage(item)) {
        final photo = _toDraft(item);
        if (photo.previewUrl.isNotEmpty || photo.fsId > 0) photos.add(photo);
        if (photos.length >= maxPhotos) return;
      }
    }

    for (final folder in folders) {
      await _scanDirectory(
        client: client,
        accessToken: accessToken,
        directory: folder,
        depth: depth + 1,
        maxDepth: maxDepth,
        maxPhotos: maxPhotos,
        photos: photos,
        visited: visited,
      );
      if (photos.length >= maxPhotos) return;
    }
  }

  Future<List<Map<String, dynamic>>> _listDirectory(
    http.Client client,
    String accessToken,
    String directory,
  ) async {
    final uri = Uri.https('pan.baidu.com', '/rest/2.0/xpan/file', {
      'method': 'list',
      'access_token': accessToken,
      'dir': directory,
      'start': '0',
      'limit': '100',
      'web': '1',
    });
    final response = await client.get(uri);
    final payload = jsonDecode(response.body) as Map<String, dynamic>;
    final errno = payload['errno'];
    if (response.statusCode != 200 || (errno is int && errno != 0)) {
      throw BaiduNetdiskException('读取百度网盘目录失败：$directory，返回：${response.body}');
    }
    final list = payload['list'];
    if (list is! List) return const [];
    return list.whereType<Map<String, dynamic>>().toList();
  }

  Future<Map<int, String>> _loadOriginalUrls({
    required http.Client client,
    required String accessToken,
    required List<int> fsIds,
  }) async {
    final result = <int, String>{};
    final validIds = fsIds.where((id) => id > 0).toList();
    for (var start = 0; start < validIds.length; start += 50) {
      final batch = validIds.skip(start).take(50).toList();
      final uri = Uri.https('pan.baidu.com', '/rest/2.0/xpan/multimedia', {
        'method': 'filemetas',
        'access_token': accessToken,
        'fsids': jsonEncode(batch),
        'dlink': '1',
        'thumb': '0',
        'extra': '0',
      });
      final response = await client.get(uri);
      final payload = jsonDecode(response.body) as Map<String, dynamic>;
      final errno = payload['errno'];
      if (response.statusCode != 200 || (errno is int && errno != 0)) {
        continue;
      }
      final list = payload['list'];
      if (list is! List) continue;
      for (final item in list.whereType<Map<String, dynamic>>()) {
        final fsId = item['fs_id'];
        final dlink = item['dlink'];
        if (fsId is int && dlink is String && dlink.isNotEmpty) {
          result[fsId] = dlink;
        }
      }
    }
    return result;
  }

  static bool _isImage(Map<String, dynamic> item) {
    final filename = (item['server_filename'] ?? '').toString().toLowerCase();
    return filename.endsWith('.jpg') ||
        filename.endsWith('.jpeg') ||
        filename.endsWith('.png') ||
        filename.endsWith('.webp') ||
        filename.endsWith('.gif') ||
        filename.endsWith('.heic') ||
        filename.endsWith('.heif') ||
        filename.endsWith('.livp');
  }

  static _PhotoDraft _toDraft(Map<String, dynamic> item) {
    final thumbs = item['thumbs'];
    final modified = item['server_mtime'];
    final fsIdValue = item['fs_id'];
    return _PhotoDraft(
      fsId: fsIdValue is int ? fsIdValue : int.tryParse('$fsIdValue') ?? 0,
      title: (item['server_filename'] ?? '照片').toString(),
      date: modified is int
          ? DateTime.fromMillisecondsSinceEpoch(
              modified * 1000,
            ).toIso8601String().substring(0, 10).replaceAll('-', '.')
          : '百度网盘',
      previewUrl: thumbs is Map<String, dynamic>
          ? (thumbs['url3'] ?? thumbs['url2'] ?? thumbs['url1'] ?? '')
                .toString()
          : '',
      note: (item['path'] ?? '').toString(),
    );
  }
}

class BaiduNetdiskException implements Exception {
  const BaiduNetdiskException(this.message);

  final String message;

  @override
  String toString() => message;
}
