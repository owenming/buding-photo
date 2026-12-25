import 'dart:convert';
import 'dart:math';
import 'package:cryptography/cryptography.dart';
import 'records.dart';

final _component = RegExp(r'^[a-zA-Z0-9_\u3400-\u9fff-]+$');
bool validFamilyName(String text, {int max = 12}) =>
    text.length <= max && _component.hasMatch(text);

class FamilyAccess {
  FamilyAccess(
    this.app,
    this.name, {
    this.grant,
    this.direct = false,
    String? library,
  }) : library = library ?? _newId() {
    if (!validFamilyName(app, max: 50) ||
        !validFamilyName(name) ||
        !RegExp(r'^[0-9a-f]{24}$').hasMatch(this.library)) {
      throw const FormatException('家庭相册信息无效');
    }
  }

  static const storageKey = 'journal.family.v1';
  final String app, name, library;
  final DriveGrant? grant;
  final bool direct;
  bool get owner => grant == null || direct;
  String get root => '/apps/$app/布丁家庭相册';
  String get folder => '$root/$name上传';
  String get prefix => 'drive-family-$library-';

  static String _newId() {
    final random = Random.secure();
    return List.generate(
      12,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  Map<String, dynamic> toJson() => {
    'app': app,
    'name': name,
    'library': library,
    'direct': direct,
    if (grant != null)
      'grant': {
        'type': 'buding-drive-v1',
        'access_token': grant!.token,
        'expires_at': grant!.expires,
      },
  };

  factory FamilyAccess.read(String value) {
    final data = jsonDecode(value);
    return FamilyAccess(
      data['app'],
      data['name'],
      library: data['library'],
      direct: data['direct'] == true,
      grant: data['grant'] == null ? null : DriveGrant.from(data['grant']),
    );
  }
}

// The public request and encrypted reply may be scanned in person. No account
// secret is printed as a reusable QR. The recipient still holds a real Baidu
// access token after pairing, so this is only for trusted devices.
class FamilyPair {
  FamilyPair._(this._key, this.request);
  final SimpleKeyPair _key;
  final String request;
  static const _ask = 'buding-family-ask-1:';
  static const _answer = 'buding-family-reply-1:';
  static final _cipher = AesGcm.with256bits();
  static final _exchange = X25519();
  static Future<FamilyPair> start() async {
    final key = await _exchange.newKeyPair();
    final pub = await key.extractPublicKey();
    return FamilyPair._(key, _ask + base64UrlEncode(pub.bytes));
  }

  static Future<SecretKey> _derive(
    SimpleKeyPair local,
    List<int> remote,
  ) async {
    if (remote.length != 32) throw const FormatException();
    final secret = await _exchange.sharedSecretKey(
      keyPair: local,
      remotePublicKey: SimplePublicKey(remote, type: KeyPairType.x25519),
    );
    if ((await secret.extractBytes()).every((b) => b == 0)) {
      throw const FormatException();
    }
    return Hkdf(
      hmac: Hmac.sha256(),
      outputLength: 32,
    ).deriveKey(secretKey: secret, info: utf8.encode(_answer));
  }

  static Future<String> reply(
    String request,
    FamilyAccess owner,
    DriveGrant grant,
  ) async {
    if (!owner.owner || !request.startsWith(_ask) || request.length > 100) {
      throw const FormatException();
    }
    final local = await _exchange.newKeyPair();
    final pub = await local.extractPublicKey();
    final shared = await _derive(
      local,
      base64Url.decode(request.substring(_ask.length)),
    );
    final box = await _cipher.encrypt(
      utf8.encode(
        jsonEncode({
          'app': owner.app,
          'library': owner.library,
          'access_token': grant.token,
          'expires_at': grant.expires,
          'type': 'buding-drive-v1',
          'until': DateTime.now()
              .add(const Duration(minutes: 5))
              .millisecondsSinceEpoch,
        }),
      ),
      secretKey: shared,
    );
    final result =
        _answer + base64UrlEncode([...pub.bytes, ...box.concatenation()]);
    if (result.length > 2200) throw const FormatException();
    return result;
  }

  Future<FamilyAccess> accept(String reply, String name) async {
    if (!reply.startsWith(_answer) || reply.length > 2200) {
      throw const FormatException();
    }
    final bytes = base64Url.decode(reply.substring(_answer.length));
    if (bytes.length < 61) throw const FormatException();
    final secret = await _derive(_key, bytes.sublist(0, 32));
    final box = SecretBox.fromConcatenation(
      bytes.sublist(32),
      nonceLength: 12,
      macLength: 16,
    );
    final data = jsonDecode(
      utf8.decode(await _cipher.decrypt(box, secretKey: secret)),
    );
    if (data['until'] <= DateTime.now().millisecondsSinceEpoch) {
      throw const FormatException();
    }
    return FamilyAccess(
      data['app'],
      name,
      library: data['library'],
      grant: DriveGrant.from(data),
    );
  }
}
