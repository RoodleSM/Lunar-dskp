import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';

/// Conversa com o núcleo do OpenNOW (programa auxiliar) por linhas JSON.
class CoreClient {
  static Process? _process;
  static int _id = 0;
  static final _pending = <String, Completer<Map<String, dynamic>>>{};
  static String? _version;

  /// Abre o núcleo, se preciso, e devolve a versão dele.
  static Future<String> connect() async {
    if (_process != null && _version != null) return _version!;
    final folder = File(Platform.resolvedExecutable).parent.path;
    final exe = File('$folder\\opennow-core.exe');
    if (!exe.existsSync()) {
      throw PlatformException(code: 'core', message: 'opennow-core.exe não está na pasta do app');
    }
    final p = await Process.start(exe.path, const []);
    _process = p;
    p.stderr.drain<void>();
    p.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(_read, onDone: () {
      _process = null;
      _version = null;
      for (final c in _pending.values) {
        c.completeError(PlatformException(code: 'core', message: 'O motor fechou'));
      }
      _pending.clear();
    });
    final hello = await request('core.hello', {'protocolVersion': 6, 'shell': 'lunar', 'shellVersion': '1.0.0'});
    return _version = '${hello['coreVersion']}';
  }

  static Future<Map<String, dynamic>> request(String method, Map<String, dynamic> params,
      {Duration timeout = const Duration(seconds: 40), bool acknowledge = false}) {
    final p = _process;
    if (p == null) throw PlatformException(code: 'core', message: 'O motor não está aberto');
    final id = '${++_id}';
    final done = Completer<Map<String, dynamic>>();
    _pending[id] = done;
    p.stdin.add(utf8.encode('${jsonEncode({'type': 'request', 'id': id, 'method': method, 'params': params})}\n'));
    return done.future.then((result) {
      // sem esta confirmação o núcleo cancela a sessão recém-criada
      if (acknowledge) p.stdin.add(utf8.encode('${jsonEncode({'type': 'ack', 'id': id})}\n'));
      return result;
    }).timeout(timeout, onTimeout: () {
      _pending.remove(id);
      throw PlatformException(code: 'core', message: 'O motor não respondeu');
    });
  }

  static void _read(String line) {
    final dynamic m;
    try {
      m = jsonDecode(line);
    } catch (_) {
      return;
    }
    if (m is! Map || m['type'] != 'response') return;
    final c = _pending.remove('${m['id']}');
    if (c == null) return;
    if (m['ok'] == true) {
      c.complete(Map<String, dynamic>.from(m['result'] as Map? ?? {}));
    } else {
      c.completeError(PlatformException(code: '${m['error']?['code']}', message: '${m['error']?['message']}'));
    }
  }
}
