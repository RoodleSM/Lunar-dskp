import 'package:flutter/services.dart';
import 'core_client.dart';

/// Reserva um servidor no Windows, acompanha a fila e abre o motor de vídeo.
class GfnSession {
  static int _run = 0;
  static Map<String, dynamic>? _session;

  static Future<void> start(String variantId, String catalogId, String title,
      void Function(String, Map<String, dynamic>) emit) async {
    final run = ++_run;
    try {
      await _release();
      emit('stage', {'stage': 'auth'});
      await CoreClient.connect();
      final auth = await CoreClient.request('auth.session.get', {});
      final account = auth['session'];
      if (account == null) throw PlatformException(code: 'auth', message: 'Entre de novo na sua conta NVIDIA.');
      if (run != _run) return;

      emit('stage', {'stage': 'session'});
      var result = await CoreClient.request(
          'session.create',
          {
            'appId': variantId,
            'variantId': variantId,
            'catalogAppId': catalogId,
            'title': title,
            'accountLinked': true,
            'scope': {
              'generation': auth['generation'],
              'userId': account['user']['userId'],
              'providerIdpId': account['provider']['idpId'],
            },
            // o que o futuro decodificador vai aceitar
            'runtimeCapabilities': {
              'protocolVersion': 8,
              'videoBackends': [
                {
                  'backend': 'd3d11',
                  'platform': 'windows',
                  'available': true,
                  'codecs': [
                    {'codec': 'H264', 'available': true}
                  ],
                }
              ],
            },
          },
          timeout: const Duration(seconds: 90),
          acknowledge: true);

      final limit = DateTime.now().add(const Duration(minutes: 30));
      while (true) {
        final s = Map<String, dynamic>.from(result['session'] as Map);
        _session = s;
        if (run != _run) return await _release();
        final phase = '${s['phase']}';
        if (phase == 'ready' || phase == 'streaming') break;
        if (phase == 'failed' || phase == 'finished') {
          throw PlatformException(code: 'session', message: 'O servidor encerrou a sessão.');
        }
        if (DateTime.now().isAfter(limit)) {
          throw PlatformException(code: 'session', message: 'A fila demorou demais.');
        }
        emit('queue', {'position': s['queuePosition'] ?? 0});
        await Future<void>.delayed(const Duration(seconds: 3));
        if (run != _run) return;
        result = await CoreClient.request(
            'session.poll', {'sessionId': s['sessionId'], 'streamingBaseUrl': s['streamingBaseUrl']});
      }
      // o vídeo abre numa janela própria do motor
      emit('stage', {'stage': 'signaling'});
      await CoreClient.request('streamer.start', {'session': _session}, timeout: const Duration(seconds: 60));
      var playing = false;
      while (run == _run) {
        await Future<void>.delayed(const Duration(seconds: 2));
        if (run != _run) return;
        final m = (await CoreClient.request('streamer.status.get', {}))['streamer'] as Map;
        final status = '${m['status']}';
        if (status == 'streaming' && !playing) {
          playing = true;
          emit('state', {'state': 'connected'});
        } else if (status == 'error' || status == 'stopped') {
          throw PlatformException(code: 'streamer', message: 'O motor de vídeo parou: ${m['message']}');
        }
      }
    } catch (e) {
      try {
        await _release();
      } catch (_) {}
      if (run == _run) emit('error', {'message': e is PlatformException ? '${e.message}' : '$e'});
    }
  }

  static Future<void> stop() async {
    _run++;
    await _release();
  }

  static Future<void> _release() async {
    final s = _session;
    if (s == null) return;
    try {
      await CoreClient.request('streamer.stop', {});
    } catch (_) {
      // o motor de vídeo pode nem ter começado
    }
    await CoreClient.request('session.stop', {
      'sessionId': s['sessionId'],
      'streamingBaseUrl': s['streamingBaseUrl'],
      'serverIp': s['serverIp'] ?? '',
    });
    _session = null;
  }
}
