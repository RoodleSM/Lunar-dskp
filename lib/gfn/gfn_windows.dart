import 'dart:io';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core_client.dart';

/// Login e biblioteca no Windows, feitos pelo núcleo do OpenNOW.
/// Os tokens ficam só no núcleo, que também vai criar as sessões de jogo.
class GfnWindows {
  static String? _attempt;
  static String? _linkAttempt;

  /// variante do jogo -> identificador dele no catálogo, exigido para criar a sessão
  static final catalogIds = <String, String>{};

  static Future<Map<String, dynamic>> _core(String method, [Map<String, dynamic> params = const {}]) async {
    await CoreClient.connect();
    return CoreClient.request(method, params);
  }

  static Future<Map<String, dynamic>> call(String method, [Map<String, dynamic> args = const {}]) async {
    switch (method) {
      case 'authState':
        // apaga o login antigo, que ficava salvo pelo próprio app
        await (await SharedPreferences.getInstance()).remove('gfn_win_session');
        final session = (await _core('auth.session.get'))['session'];
        return {'loggedIn': session != null, 'name': session?['user']?['displayName'] ?? ''};
      case 'loginStart':
        final r = await _core('auth.device.start');
        _attempt = '${r['attemptId']}';
        return {
          'userCode': r['userCode'],
          'verificationUri': r['verificationUri'],
          'verificationUriComplete': r['verificationUriComplete'],
          'interval': r['intervalSeconds'],
          'expiresAt': r['expiresAt'],
        };
      case 'loginPoll':
        return _poll();
      case 'library':
        return _library();
      // contas de lojas (Steam, Epic, Xbox...)
      case 'accountsList':
        final r = await _core('account.connections.list');
        return {
          'accounts': [
            for (final a in r['accounts'] as List)
              {
                ...Map<String, dynamic>.from(a as Map),
                'connected': a['isConnected'] == true,
                'expired': a['status'] == 'expired',
              }
          ]
        };
      case 'accountLinkStart':
        final r = await _core('account.connections.link.start', args);
        _linkAttempt = '${r['attemptId']}';
        return {'loginUrl': r['loginUrl']};
      case 'accountLinkPoll':
        final id = _linkAttempt;
        if (id == null) return {'status': 'none'};
        final r = await _core('account.connections.link.poll', {'attemptId': id});
        if (r['status'] == 'expired') {
          return {'status': 'error', 'message': 'O tempo para entrar na conta acabou. Tente de novo.'};
        }
        return r;
      case 'accountSync':
        return _core('account.connections.sync', args);
      case 'accountUnlink':
        final r = await _core('account.connections.unlink', args);
        if (r['ok'] != true) {
          throw PlatformException(code: 'accounts', message: 'Não foi possível confirmar a desconexão.');
        }
        return r;
      default:
        throw PlatformException(code: 'windows', message: 'Ainda não disponível no PC');
    }
  }

  static Future<Map<String, dynamic>> _poll() async {
    final id = _attempt;
    if (id == null) return {'status': 'expired'};
    final r = await _core('auth.device.poll', {'attemptId': id});
    final status = '${r['status']}';
    if (status == 'authorized') {
      await _core('auth.device.complete', {'attemptId': id, 'staySignedIn': true});
      _attempt = null;
    }
    return {'status': status == 'access_denied' ? 'denied' : status, 'interval': r['intervalSeconds'] ?? 5};
  }

  static Future<void> logout() async {
    _attempt = null;
    await _core('auth.logout');
  }

  static Future<bool> openUrl(String url) async {
    if (!url.startsWith('https://')) return false;
    await Process.run('rundll32', ['url.dll,FileProtocolHandler', url]);
    return true;
  }

  static Future<Map<String, dynamic>> _library() async {
    if ((await _core('auth.session.get'))['session'] == null) {
      throw PlatformException(code: 'auth', message: 'Entre de novo na sua conta NVIDIA.');
    }
    final games = <Map<String, dynamic>>[];
    var next = <String, dynamic>{};
    for (var page = 0; page < 30; page++) {
      final r = await _core('catalog.library.list', {'limit': 100, ...next});
      for (final g in r['games'] as List) {
        if (g['launchAppId'] == null) continue;
        catalogIds['${g['launchAppId']}'] = '${g['id']}';
        games.add({
          'appId': g['launchAppId'],
          'title': g['title'],
          'genres': g['genres'],
          'cover': g['imageUrl'] ?? '',
          'banner': g['heroImageUrl'] ?? '',
        });
      }
      if (r['hasNextPage'] != true) break;
      next = {
        'cursor': r['nextCursor'],
        'catalogRevision': r['catalogRevision'],
        'catalogContext': r['catalogContext'],
        'traversalId': r['traversalId'],
      };
    }
    return {'games': games};
  }
}
