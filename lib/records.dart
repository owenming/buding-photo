import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'photo.dart';

class Moment {
  Moment(this.id, this.title, this.date, this.text, this.photos);
  final String id, title, text;
  final DateTime date;
  final List<String> photos;
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'date': date.toIso8601String(),
    'text': text,
    'photos': photos,
  };
  factory Moment.from(String data) {
    final m = jsonDecode(data);
    return Moment(
      m['id'],
      m['title'],
      DateTime.parse(m['date']),
      m['text'],
      List<String>.from(m['photos']),
    );
  }
}

class Records {
  Records(this.prefs) {
    final cached = prefs.getString('fields');
    if (cached != null) {
      merge(jsonDecode(cached));
    } else {
      for (final id in prefs.getStringList('hearts') ?? <String>[]) {
        fields['favorite:$id'] = {'time': 1, 'value': '1'};
      }
      if (prefs.getString('birthday')?.isNotEmpty == true) {
        fields['birthday'] = {'time': 1, 'value': prefs.getString('birthday')};
      }
    }
  }
  final SharedPreferences prefs;
  final fields = <String, dynamic>{};
  String? operator [](String key) => fields[key]?['value'];
  void put(String key, String? value) {
    final now = DateTime.now().millisecondsSinceEpoch;
    fields[key] = {
      'time': now > (fields[key]?['time'] ?? 0) ? now : fields[key]['time'] + 1,
      'value': value,
    };
    persist();
  }

  Future<bool> persist() => prefs.setString('fields', jsonEncode(fields));
  List<Moment> get events => [
    for (final k in fields.keys)
      if (k.startsWith('event:') && this[k] != null) Moment.from(this[k]!),
  ]..sort((a, b) => b.date.compareTo(a.date));
  List<String> get order =>
      List<String>.from(jsonDecode(this['order'] ?? '[]'));
  void merge(Map<String, dynamic> data, {bool restore = false}) {
    final valid = <String, dynamic>{};
    for (final MapEntry(:key, :value) in data.entries) {
      if (!RegExp(
            r'^(favorite:|note:|event:|pin:|cover:|birthday$|order$)',
          ).hasMatch(key) ||
          value is! Map ||
          value['time'] is! int) {
        throw const FormatException();
      }
      final v = value['value'];
      if (v != null) {
        if (v is! String) throw const FormatException();
        if (key.startsWith('event:')) {
          final event = Moment.from(v);
          if (key != 'event:${event.id}' ||
              event.date.year < 1800 ||
              event.date.year >= 2200) {
            throw const FormatException();
          }
        }
        if (key == 'order') List<String>.from(jsonDecode(v));
        if (key == 'birthday') {
          final b = DateTime.parse(v);
          if (b.year < 1900 || daysFrom(b, DateTime.now()) < 0) {
            throw const FormatException();
          }
        }
      }
      if (restore || value['time'] > (fields[key]?['time'] ?? 0)) {
        valid[key] = {
          'value': v,
          'time': restore
              ? (DateTime.now().millisecondsSinceEpoch).clamp(
                  (fields[key]?['time'] ?? 0) + 1,
                  9007199254740991,
                )
              : value['time'],
        };
      }
    }
    fields.addAll(valid);
  }
}

/// Optional access-token renewal for installations with an HTTPS backend.
class Bridge {
  Bridge(this.url, this.drive) {
    final uri = Uri.parse(url);
    if (uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.scheme != 'https' &&
            !(uri.scheme == 'http' &&
                ['127.0.0.1', 'localhost'].contains(uri.host))) {
      throw const FormatException('请使用 HTTPS 地址');
    }
    if (drive.length < 32) throw const FormatException('网盘密钥至少 32 个字符');
  }
  final String url, drive;
  Map<String, dynamic> toJson() => {'url': url, 'drive': drive};
  factory Bridge.from(Map data) => Bridge(data['url'], data['drive']);
  Future<Map<String, dynamic>> access() async {
    final client = http.Client();
    try {
      final req = http.Request('POST', Uri.parse(url).resolve('/v4/access'))
        ..followRedirects = false
        ..headers.addAll({
          'Authorization': 'Bearer $drive',
          'Content-Type': 'application/json',
        })
        ..bodyBytes = utf8.encode('{}');
      final response = await client
          .send(req)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 24));
      if (response.statusCode != 200) {
        throw const FormatException('请检查服务、授权和密钥');
      }
      return jsonDecode(utf8.decode(response.bodyBytes));
    } finally {
      client.close();
    }
  }
}

DateTime civil(DateTime d) => DateTime.utc(d.year, d.month, d.day);
int daysFrom(DateTime a, DateTime b) => civil(b).difference(civil(a)).inDays;
String age(DateTime birth, DateTime when) {
  final days = daysFrom(birth, when);
  if (days < 0) return '出生前 ${-days} 天';
  int months = (when.year - birth.year) * 12 + when.month - birth.month;
  if (when.day < birth.day &&
      when.day < DateTime(when.year, when.month + 1, 0).day) {
    months--;
  }
  if (months < 1) return '第 ${days + 1} 天';
  return [
    if (months >= 12) '${months ~/ 12}岁',
    if (months % 12 != 0) '${months % 12}个月',
  ].join();
}

int countdown(DateTime birth, DateTime now) {
  DateTime inYear(int y) => DateTime(
    y,
    birth.month,
    birth.day.clamp(1, DateTime(y, birth.month + 1, 0).day),
  );
  final today = daysFrom(now, inYear(now.year));
  return today >= 0 ? today : daysFrom(now, inYear(now.year + 1));
}

List<Photo> memories(List<Photo> items, DateTime now) {
  final distances = <int, List<Photo>>{};
  for (final p in items) {
    final d = p.date;
    if (d == null || daysFrom(d, now) < 180) continue;
    final gap = [
      for (int y = now.year - 1; y <= now.year + 1; y++)
        daysFrom(now, DateTime(y, d.month, d.day)).abs(),
    ].reduce((a, b) => a < b ? a : b);
    if (gap <= 7) (distances[gap] ??= []).add(p);
  }
  if (distances.isEmpty) return [];
  return distances[(distances.keys.toList()..sort()).first]!;
}

String greeting(DateTime now, DateTime? birthday) {
  if (birthday != null && countdown(birthday, now) == 0) return '生日快乐，布丁！';
  final day = now.month * 100 + now.day;
  return const {
        101: '新年快乐，布丁！',
        601: '儿童节快乐！',
        1001: '国庆快乐！',
        1224: '平安夜快乐！',
        1225: '圣诞快乐！',
      }[day] ??
      (now.hour < 6
          ? '晚安，布丁'
          : now.hour < 12
          ? '早安，布丁'
          : now.hour < 18
          ? '下午好，布丁'
          : '晚上好，布丁');
}

class DriveGrant {
  const DriveGrant._(this.token, this.expires);
  final String token;
  final int expires;
  factory DriveGrant.from(dynamic data) {
    if (data is! Map ||
        data['type'] != 'buding-drive-v1' ||
        data['access_token'] is! String ||
        data['expires_at'] is! int) {
      throw const FormatException('请扫描布丁手账的网盘授权码');
    }
    final token = data['access_token'] as String;
    final expires = data['expires_at'] as int;
    if (token.length < 16 ||
        token.length > 2048 ||
        token.contains(RegExp(r'[^A-Za-z0-9._~+/=-]'))) {
      throw const FormatException('授权码格式无效');
    }
    if (expires <= DateTime.now().millisecondsSinceEpoch) {
      throw const FormatException('授权已过期，请重新生成授权码');
    }
    return DriveGrant._(token, expires);
  }
}
