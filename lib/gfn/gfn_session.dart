import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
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
      final scope = {
        'generation': auth['generation'],
        'userId': account['user']['userId'],
        'providerIdpId': account['provider']['idpId'],
      };
      await _recover(variantId, scope);
      if (run != _run) return;
      var result = await CoreClient.request(
          'session.create',
          {
            'appId': variantId,
            'variantId': variantId,
            'catalogAppId': catalogId,
            'title': title,
            'accountLinked': true,
            'scope': scope,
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
      _handle = await _windowHandle();
      var area = _surface();
      if (area == null) throw PlatformException(code: 'window', message: 'Restaure a janela do app e tente de novo.');
      await CoreClient.request('streamer.start', {'session': _session, 'surface': area},
          timeout: const Duration(seconds: 60));
      var playing = false;
      while (run == _run) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (run != _run) return;
        // o vídeo acompanha a janela: maximizar, restaurar ou redimensionar
        final next = _surface();
        if (next != null && '$next' != '$area') {
          area = next;
          await CoreClient.request('streamer.surface.update', {'surface': next});
        }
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

  /// Consulta as sessões da conta. É isso que destrava o núcleo depois de uma reserva
  /// sem resposta. Uma sobra do mesmo jogo é encerrada; de outro jogo, só avisa.
  static Future<void> _recover(String variantId, Map<String, dynamic> scope) async {
    Future<List> list() async {
      final r = await CoreClient.request('session.remote.list', {'scope': scope},
          timeout: const Duration(seconds: 60));
      return r['sessions'] as List? ?? const [];
    }

    final List open;
    try {
      open = await list();
    } on PlatformException catch (e) {
      if (e.code != 'session_discovery_failed') rethrow;
      return; // não deu para consultar: a criação da sessão dirá se há algo pendente
    }
    if (open.isEmpty) return;
    if (open.any((x) => '${x['appId']}' != variantId)) {
      throw PlatformException(
          code: 'session', message: 'Há outro jogo aberto na sua conta. Encerre no GeForce NOW oficial e tente de novo.');
    }
    for (final x in open) {
      await CoreClient.request(
          'session.stop',
          {
            'sessionId': x['sessionId'],
            'streamingBaseUrl': x['streamingBaseUrl'],
            'serverIp': x['serverIp'] ?? '',
            'scope': scope,
          },
          timeout: const Duration(seconds: 60));
    }
    await list(); // confirma o encerramento e limpa o registro pendente
  }

  static String _handle = '';

  static Future<String> _windowHandle() async {
    final found = await Process.run(
        'powershell', ['-NoProfile', '-Command', '(Get-Process -Id $pid).MainWindowHandle']);
    final handle = '${found.stdout}'.trim();
    if ((int.tryParse(handle) ?? 0) == 0) {
      throw PlatformException(code: 'window', message: 'Não encontrei a janela do app.');
    }
    return handle;
  }

  /// Maior retângulo 16:9 que cabe abaixo da faixa do botão de sair, centralizado.
  /// null = janela minimizada.
  static Map<String, dynamic>? _surface() {
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final top = (64 * view.devicePixelRatio).round();
    final maxWidth = view.physicalSize.width.round();
    final maxHeight = view.physicalSize.height.round() - top;
    if (maxWidth < 128 || maxHeight < 72) return null;
    var width = maxWidth;
    var height = width * 9 ~/ 16;
    if (height > maxHeight) {
      height = maxHeight;
      width = height * 16 ~/ 9;
    }
    final area = {
      'x': (maxWidth - width) ~/ 2,
      'y': top + (maxHeight - height) ~/ 2,
      'width': width,
      'height': height,
    };
    return {
      'windowHandle': _handle,
      'visible': true,
      'rect': area,
      'screenRect': area,
      'deviceScaleFactor': view.devicePixelRatio.clamp(0.5, 8.0),
    };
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
