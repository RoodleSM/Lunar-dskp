import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Login e biblioteca no Windows (porte de GfnAuth.kt e GfnLibrary.kt).
class GfnWindows {
  static const _clientId = 'q61ddeJrVt7O90Nl-P-N7I36yctih4Ml6FyXLrb6j-U';
  static const _lcars = 'ec7e38d4-03af-4b58-b131-cfb0495903ab';
  static const _version = '2.0.87.131';
  static const _origin = 'https://play.geforcenow.com';
  static const _ua = 'Mozilla/5.0 (X11; Linux x86_64; Steam Deck) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36';
  static const _key = 'gfn_win_session';

  static Map<String, dynamic>? _challenge;

  static Future<Map<String, dynamic>> call(String method) async {
    switch (method) {
      case 'authState':
        final s = await _session();
        return {'loggedIn': s != null, 'name': s?['name'] ?? ''};
      case 'loginStart':
        return _loginStart();
      case 'loginPoll':
        return _loginPoll();
      case 'library':
        return _library();
      default:
        throw PlatformException(code: 'windows', message: 'Ainda não disponível no PC');
    }
  }

  static Future<void> logout() async {
    _challenge = null;
    await (await SharedPreferences.getInstance()).remove(_key);
  }

  static Future<bool> openUrl(String url) async {
    if (!url.startsWith('https://')) return false;
    await Process.run('rundll32', ['url.dll,FileProtocolHandler', url]);
    return true;
  }

  static Future<String> _deviceId() async {
    final p = await SharedPreferences.getInstance();
    var id = p.getString('gfn_win_device');
    if (id == null) {
      final r = Random.secure();
      id = List.generate(32, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
      await p.setString('gfn_win_device', id);
    }
    return id;
  }

  /// Devolve (status HTTP, corpo JSON). Com [form] ou [json] faz POST.
  static Future<(int, dynamic)> _http(String url,
      {Map<String, String>? form, Object? json, Map<String, String> headers = const {}}) async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final post = form != null || json != null;
      final req = await c.openUrl(post ? 'POST' : 'GET', Uri.parse(url));
      req.headers.set('user-agent', _ua);
      req.headers.set('accept', 'application/json');
      req.headers.set('origin', _origin);
      req.headers.set('referer', '$_origin/');
      headers.forEach(req.headers.set);
      if (post) {
        req.headers.set('content-type', form != null ? 'application/x-www-form-urlencoded' : 'application/json');
        req.add(utf8.encode(form != null ? Uri(queryParameters: form).query : jsonEncode(json)));
      }
      final res = await req.close().timeout(const Duration(seconds: 30));
      final text = await res.transform(utf8.decoder).join();
      dynamic body;
      try {
        body = jsonDecode(text);
      } catch (_) {}
      return (res.statusCode, body);
    } finally {
      c.close();
    }
  }

  static Never _fail(String message, [String code = 'gfn']) => throw PlatformException(code: code, message: message);

  static Future<Map<String, dynamic>> _loginStart() async {
    final (ps, pb) = await _http('https://pcs.geforcenow.com/v1/serviceUrls');
    if (ps != 200) _fail('Falha ao listar provedores (HTTP $ps)');
    final list = (pb['gfnServiceInfo']['gfnServiceEndpoints'] as List);
    final prov = list.firstWhere((e) => e['loginProviderCode'] == 'NVIDIA', orElse: () => list.first);
    final id = await _deviceId();
    final (s, o) = await _http('https://login.nvidia.com/device/authorize', form: {
      'client_id': _clientId,
      'scope': 'openid consent email tk_client age',
      'device_id': id,
      'display_name': 'Ryzen',
      'idp_id': '${prov['idpId']}',
    }, headers: {
      'x-device-id': id,
      'nv-client-id': _clientId,
      'nv-client-streamer': 'WEBRTC',
      'nv-client-type': 'BROWSER',
      'nv-device-os': 'STEAMOS',
      'nv-device-type': 'CONSOLE',
    });
    if (s != 200) _fail('A NVIDIA recusou o pedido de login (HTTP $s)');
    final expires = DateTime.now().millisecondsSinceEpoch + ((o['expires_in'] ?? 600) as num).toInt() * 1000;
    _challenge = {'code': o['device_code'], 'expires': expires, 'interval': o['interval'] ?? 5, 'base': prov['streamingServiceUrl']};
    return {
      'userCode': o['user_code'],
      'verificationUri': o['verification_uri'],
      'verificationUriComplete': o['verification_uri_complete'],
      'interval': _challenge!['interval'],
      'expiresAt': expires,
    };
  }

  static Future<Map<String, dynamic>> _loginPoll() async {
    final c = _challenge;
    if (c == null || DateTime.now().millisecondsSinceEpoch > c['expires']) return {'status': 'expired'};
    final (s, o) = await _http('https://login.nvidia.com/token', form: {
      'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
      'device_code': '${c['code']}',
      'client_id': _clientId,
    });
    if (s != 200) {
      final error = o is Map ? o['error'] : null;
      if (error == 'slow_down') c['interval'] = (c['interval'] as num) + 5;
      final status = switch (error) {
        'authorization_pending' => 'pending',
        'slow_down' => 'slow_down',
        'expired_token' => 'expired',
        'access_denied' => 'denied',
        _ => 'error',
      };
      return {'status': status, 'interval': c['interval']};
    }
    await _save(o, c['base'] as String);
    _challenge = null;
    return {'status': 'authorized', 'interval': c['interval']};
  }

  static Future<Map<String, dynamic>> _save(dynamic o, String base, [Map<String, dynamic>? old]) async {
    final token = (o['id_token'] ?? o['access_token']) as String;
    final claims = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(token.split('.')[1])))) as Map;
    final s = <String, dynamic>{
      'token': token,
      'refresh': o['refresh_token'] ?? old?['refresh'],
      'expires': DateTime.now().millisecondsSinceEpoch + ((o['expires_in'] ?? 3600) as num).toInt() * 1000,
      'user': claims['sub'],
      'name': claims['preferred_username'] ?? claims['email']?.toString().split('@').first ?? old?['name'] ?? 'Usuário',
      'base': base,
    };
    await (await SharedPreferences.getInstance()).setString(_key, jsonEncode(s));
    return s;
  }

  /// Sessão salva, renovada quando está perto de vencer. null = precisa entrar de novo.
  static Future<Map<String, dynamic>?> _session() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return null;
    final s = jsonDecode(raw) as Map<String, dynamic>;
    final left = (s['expires'] as int) - DateTime.now().millisecondsSinceEpoch;
    if (left > 5 * 60 * 1000) return s;
    if (s['refresh'] == null) return left > 0 ? s : null;
    final (status, o) = await _http('https://login.nvidia.com/token',
        form: {'grant_type': 'refresh_token', 'refresh_token': '${s['refresh']}', 'client_id': _clientId});
    if (status == 200) return _save(o, s['base'] as String, s);
    if (status == 400 || status == 401) return null;
    throw const HttpException('Não foi possível renovar o login');
  }

  static Future<Map<String, dynamic>> _library() async {
    final s = await _session();
    if (s == null) _fail('Entre de novo na sua conta NVIDIA.', 'auth');
    final auth = 'GFNJWT ${s['token']}';
    final headers = {
      'authorization': auth,
      'nv-client-id': _lcars,
      'nv-client-type': 'NATIVE',
      'nv-client-version': _version,
      'nv-client-streamer': 'NVIDIA-CLASSIC',
      'nv-device-os': 'WINDOWS',
      'nv-device-type': 'DESKTOP',
      'x-device-id': await _deviceId(),
    };
    var base = s['base'] as String;
    if (!base.endsWith('/')) base = '$base/';
    final (vs, vb) = await _http('${base}v2/serverInfo', headers: headers);
    if (vs != 200) _fail('Falha ao descobrir a região da conta (HTTP $vs)', vs == 401 ? 'auth' : 'library');
    final vpc = vb['requestStatus']['serverId'];

    const query = r'query GetLibraryApps($vpcId: String!, $locale: String!, $sortString: String!, $fetchCount: Int!, $cursor: String!, $filters: AppFilterFields!) { apps(vpcId: $vpcId, language: $locale, orderBy: $sortString, first: $fetchCount, after: $cursor, filters: $filters) { pageInfo { hasNextPage endCursor } items { id title genres images { GAME_BOX_ART TV_BANNER } variants { id appStore gfn { library { status selected } } } } } }';
    final games = <Map<String, dynamic>>[];
    var cursor = '';
    for (var page = 0; page < 30; page++) {
      final (status, o) = await _http('https://games.geforce.com/graphql', headers: headers, json: {
        'query': query,
        'variables': {
          'vpcId': vpc,
          'locale': 'pt_BR',
          'sortString': 'variants.gfn.library.lastPlayedDate:DESC,computedValues.libraryAddedDate:DESC,sortName:ASC',
          'fetchCount': 100,
          'cursor': cursor,
          'filters': {'variants': {'gfn': {'library': {'status': {'notEquals': 'NOT_OWNED'}}}}},
        },
      });
      final data = o is Map ? o['data'] : null;
      final apps = data is Map ? data['apps'] : null;
      if (apps == null) _fail('A NVIDIA não devolveu a biblioteca (HTTP $status)', status == 401 ? 'auth' : 'library');
      for (final app in apps['items'] as List) {
        final owned = (app['variants'] as List).where((v) {
          final st = v['gfn']?['library']?['status'];
          return st != null && st != 'NOT_OWNED';
        }).toList();
        if (owned.isEmpty) continue;
        final v = owned.firstWhere((v) => v['gfn']['library']['selected'] == true, orElse: () => owned.first);
        String image(String k) {
          final i = app['images']?[k];
          return '${i is List ? (i.isEmpty ? '' : i.first) : i ?? ''}';
        }
        games.add({'appId': v['id'], 'title': app['title'], 'genres': app['genres'], 'cover': image('GAME_BOX_ART'), 'banner': image('TV_BANNER')});
      }
      if (apps['pageInfo']['hasNextPage'] != true) break;
      cursor = apps['pageInfo']['endCursor'];
    }
    return {'games': games};
  }
}
