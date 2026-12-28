import 'package:flutter/material.dart';
import '../gfn/gfn.dart';
import '../theme.dart';

/// Teclado de PC sobre o jogo. Envia códigos de tecla do Windows.
class GameKeyboard extends StatefulWidget {
  final VoidCallback onClose;
  const GameKeyboard({super.key, required this.onClose});
  @override
  State<GameKeyboard> createState() => _GameKeyboardState();
}

/// rótulo, código, largura
typedef _K = (String, int, int);

List<_K> _letters(String s) => [for (final c in s.split('')) (c, c.codeUnitAt(0), 10)];

final List<List<_K>> _rows = [
  [('Esc', 0x1B, 13), for (var i = 0; i < 12; i++) ('F${i + 1}', 0x70 + i, 10), ('Del', 0x2E, 13)],
  [
    ('~\n`', 0xC0, 11),
    for (final (i, s) in '!@#\$%^&*()'.split('').indexed) ('$s\n${(i + 1) % 10}', 0x30 + (i + 1) % 10, 10),
    ('_\n-', 0xBD, 10), ('+\n=', 0xBB, 10), ('←', 0x08, 17),
  ],
  [('Tab', 0x09, 16), ..._letters('QWERTYUIOP'), ('{\n[', 0xDB, 9), ('}\n]', 0xDD, 9), ('|\n\\', 0xDC, 10)],
  [('Caps', 0x14, 20), ..._letters('ASDFGHJKL'), (':\n;', 0xBA, 9), ('"\n\'', 0xDE, 9), ('↵', 0x0D, 16)],
  [('⇧ Shift', 0xA0, 26), ..._letters('ZXCVBNM'), ('<\n,', 0xBC, 10), ('>\n.', 0xBE, 10), ('?\n/', 0xBF, 9), ('⇧ Shift', 0xA1, 21)],
  [
    ('Ctrl', 0xA2, 14), ('⊞', 0x5B, 13), ('Alt', 0xA4, 16), ('', 0x20, 57), ('Alt', 0xA5, 14),
    ('Fn', 0, 11), ('≡', 0x5D, 10), ('Ctrl', 0xA3, 13),
  ],
];

/// Shift, Ctrl, Alt e Windows ficam presos até a próxima tecla.
const _sticky = {0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5, 0x5B};

class _GameKeyboardState extends State<GameKeyboard> {
  final _down = <int>{};
  bool _clear = false; // Fn: teclado transparente

  void _send(int vk, bool down) => Gfn.key(vk, down).catchError((_) {});

  void _press(int vk) {
    if (vk == 0) {
      setState(() => _clear = !_clear);
    } else if (_sticky.contains(vk) && _down.contains(vk)) {
      _release(vk, force: true);
    } else {
      setState(() => _down.add(vk));
      _send(vk, true);
    }
  }

  void _release(int vk, {bool force = false}) {
    if (!_down.contains(vk) || (_sticky.contains(vk) && !force)) return;
    _send(vk, false);
    setState(() => _down.remove(vk));
    if (!_sticky.contains(vk)) {
      for (final m in _down.where(_sticky.contains).toList()) {
        _release(m, force: true);
      }
    }
  }

  @override
  void dispose() {
    for (final vk in _down) {
      _send(vk, false);
    }
    super.dispose();
  }

  Widget _key(_K k) => Expanded(
        flex: k.$3,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (_) => _press(k.$2),
          onPointerUp: (_) => _release(k.$2),
          onPointerCancel: (_) => _release(k.$2),
          child: Container(
            margin: const EdgeInsets.all(2),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _down.contains(k.$2) ? kAccent : const Color(0xff1b1d24),
              borderRadius: BorderRadius.circular(6),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(k.$1,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: k.$2 == 0 ? kAccent : kInk, fontSize: 14, height: 1.1)),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.bottomCenter,
        child: Opacity(
          opacity: _clear ? .55 : 1,
          child: FractionallySizedBox(
            heightFactor: .62,
            widthFactor: 1,
            child: Material(
              color: const Color(0xf00a0b10),
              child: Column(children: [
                SizedBox(
                  height: 28,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: GestureDetector(
                      onTap: widget.onClose,
                      child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 16), child: Icon(Icons.keyboard_hide_rounded)),
                    ),
                  ),
                ),
                for (final row in _rows)
                  Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final k in row) _key(k)])),
              ]),
            ),
          ),
        ),
      );
}
