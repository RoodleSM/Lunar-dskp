import 'package:flutter/material.dart';
import '../gfn/gfn.dart';

/// Envia os dedos para o jogo como tela de toque de verdade.
class NativeTouchLayer extends StatefulWidget {
  /// Proporção do vídeo; nulo quando a imagem está esticada na tela toda.
  final double? aspect;
  const NativeTouchLayer({super.key, this.aspect});
  @override
  State<NativeTouchLayer> createState() => _NativeTouchLayerState();
}

// fases do protocolo
const _down = 1, _up = 2, _move = 4, _cancel = 8;

class _NativeTouchLayerState extends State<NativeTouchLayer> {
  final _slots = <int, int>{}; // dedo do Android -> número do dedo no jogo
  final _last = <int, Offset>{};

  void _send(int slot, int phase, Offset p) =>
      Gfn.touch(slot, phase, (p.dx * 65535).round(), (p.dy * 65535).round()).catchError((_) {});

  @override
  void dispose() {
    _slots.forEach((id, slot) => _send(slot, _cancel, _last[id] ?? Offset.zero));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        var rect = Offset.zero & box.biggest;
        final a = widget.aspect;
        if (a != null) {
          final size = applyBoxFit(BoxFit.contain, Size(a, 1), box.biggest).destination;
          rect = Alignment.center.inscribe(size, rect);
        }
        Offset norm(Offset p) => Offset(((p.dx - rect.left) / rect.width).clamp(0.0, 1.0),
            ((p.dy - rect.top) / rect.height).clamp(0.0, 1.0));
        void end(PointerEvent e, int phase) {
          final slot = _slots.remove(e.pointer);
          _last.remove(e.pointer);
          if (slot != null) _send(slot, phase, norm(e.localPosition));
        }

        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            if (!rect.contains(e.localPosition)) return;
            var slot = 0;
            while (_slots.containsValue(slot)) {
              slot++;
            }
            if (slot >= 8) return;
            _slots[e.pointer] = slot;
            _last[e.pointer] = norm(e.localPosition);
            _send(slot, _down, _last[e.pointer]!);
          },
          onPointerMove: (e) {
            final slot = _slots[e.pointer];
            if (slot == null) return;
            _last[e.pointer] = norm(e.localPosition);
            _send(slot, _move, _last[e.pointer]!);
          },
          onPointerUp: (e) => end(e, _up),
          onPointerCancel: (e) => end(e, _cancel),
          child: const SizedBox.expand(),
        );
      });
}
