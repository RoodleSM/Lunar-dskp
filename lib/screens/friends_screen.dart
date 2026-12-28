import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../session.dart';
import '../state.dart';
import '../ui/avatar.dart';
import '../ui/public_stats.dart';
import '../theme.dart';

const _glass = Color(0xd9060b1c); // preto azulado translúcido
Widget _close(BuildContext context) =>
    IconButton(tooltip: 'Fechar', icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.of(context).pop());

/// Painel lateral no mesmo formato do Suporte.
Future<void> showPanel(BuildContext context, Widget child) => showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Fechar',
      barrierColor: const Color(0x55000000),
      transitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (context, _, __) => Align(
        alignment: Alignment.centerRight,
        child: FractionallySizedBox(
          widthFactor: 0.5,
          heightFactor: 1,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: const BoxDecoration(border: Border(left: BorderSide(color: kAccent, width: 2))),
            child: child,
          ),
        ),
      ),
      transitionBuilder: (context, animation, _, child) => SlideTransition(
        position: Tween(begin: const Offset(0.5, 0), end: Offset.zero)
            .animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic)),
        child: FadeTransition(opacity: animation, child: child),
      ),
    );

typedef _Doc = QueryDocumentSnapshot<Map<String, dynamic>>;
FirebaseFirestore get _db => FirebaseFirestore.instance;
String _pair(String a, String b) => a.compareTo(b) < 0 ? '${a}_$b' : '${b}_$a';
Stream<QuerySnapshot<Map<String, dynamic>>> _mine(String me) =>
    _db.collection('friendships').where('users', arrayContains: me).snapshots();
String _other(Map<String, dynamic> f, String me) => (f['users'] as List).firstWhere((u) => u != me) as String;
bool _online(Map<String, dynamic>? u) {
  final seen = u?['seen'];
  return seen is Timestamp && DateTime.now().difference(seen.toDate()).inMinutes < 5;
}

Map<String, Object> _profile(AppState s) {
  final photo = s.photoBytes == null ? null : base64Encode(s.photoBytes!);
  return {
    'name': s.displayName,
    'bio': s.bio,
    'color': s.avatarColor,
    if (photo != null && photo.length <= 700000) 'photo': photo,
    'stats': statsMap(s),
  };
}

final _photos = <String, Uint8List>{};

/// Foto de perfil redonda; sem foto, mostra a inicial na cor escolhida.
Widget _avatar(Map<String, dynamic>? u, [double r = 22]) {
  final photo = u?['photo'] as String?;
  final name = '${u?['name'] ?? '?'}';
  return CircleAvatar(
    radius: r,
    backgroundColor: kAvatarColors[(u?['color'] as int? ?? 0) % kAvatarColors.length],
    backgroundImage: photo == null ? null : MemoryImage(_photos.putIfAbsent(photo, () => base64Decode(photo))),
    child: photo != null ? null : Text(name.characters.take(1).toString().toUpperCase(), style: const TextStyle(color: kInk)),
  );
}

/// Botão de amizade mostrado no perfil de outra pessoa.
class FriendButton extends StatefulWidget {
  final String me, other, name;
  const FriendButton({super.key, required this.me, required this.other, required this.name});
  @override
  State<FriendButton> createState() => _FriendButtonState();
}

class _FriendButtonState extends State<FriendButton> {
  late final _stream = _mine(widget.me);
  @override
  Widget build(BuildContext context) => StreamBuilder(
        stream: _stream,
        builder: (context, snap) {
          if (!snap.hasData) return const SizedBox.shrink();
          final id = _pair(widget.me, widget.other);
          final ref = _db.collection('friendships').doc(id);
          final f = snap.data!.docs.where((d) => d.id == id).firstOrNull?.data();
          final (label, VoidCallback action) = f == null
              ? (
                  'Adicionar amigo',
                  () => ref.set({
                        'users': [widget.me, widget.other]..sort(),
                        'from': widget.me,
                        'status': 'pending'
                      })
                )
              : f['status'] == 'accepted'
                  ? (
                      'Conversar',
                      () => showPanel(context, PrivateChat(id: id, me: widget.me, name: widget.name))
                    )
                  : f['from'] == widget.me
                      ? ('Cancelar pedido', () => ref.delete())
                      : ('Aceitar pedido', () => ref.update({'status': 'accepted'}));
          return Padding(
            padding: const EdgeInsets.only(top: 10),
            child: FilledButton(onPressed: action, child: Text(label)),
          );
        },
      );
}

/// Mantém o card da tela principal com os amigos reais e marca que você está online.
class FriendsCard extends StatefulWidget {
  final AppState state;
  final Widget Function(String subtitle, List<String> names, VoidCallback open) builder;
  const FriendsCard({super.key, required this.state, required this.builder});
  @override
  State<FriendsCard> createState() => _FriendsCardState();
}

class _FriendsCardState extends State<FriendsCard> {
  String? _me;
  List<_Doc> _links = [], _users = [];
  final _subs = <StreamSubscription<Object?>>[];
  Timer? _beat;

  @override
  void initState() {
    super.initState();
    _connect();
    _beat = Timer.periodic(const Duration(minutes: 2), (_) => _connect());
  }

  Future<void> _connect() async {
    try {
      final me = await entrar();
      if (!mounted) return;
      if (me != _me) {
        for (final s in _subs) {
          s.cancel();
        }
        _me = me;
        _subs
          ..clear()
          ..add(_mine(me).listen((q) => setState(() => _links = q.docs), onError: (_) {}))
          ..add(_db.collection('users').limit(200).snapshots().listen((q) => setState(() => _users = q.docs), onError: (_) {}));
      }
      await _db.collection('users').doc(me).set({..._profile(widget.state), 'seen': FieldValue.serverTimestamp()}, SetOptions(merge: true));
    } catch (_) {
      // sem internet: tenta de novo no próximo ciclo
    }
  }

  @override
  void dispose() {
    _beat?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final users = {for (final d in _users) d.id: d.data()};
    final online = <String>[];
    var requests = 0;
    for (final d in _links) {
      final f = d.data();
      final u = users[_other(f, _me!)];
      if (f['status'] == 'accepted' && _online(u)) online.add('${u!['name'] ?? '?'}');
      if (f['status'] == 'pending' && f['from'] != _me) requests++;
    }
    return widget.builder(
      requests > 0 ? '$requests pedido(s) de amizade' : '${online.length} online',
      online.take(3).toList(),
      () {
        final me = _me;
        if (me == null) return;
        showPanel(context, FriendsScreen(me: me));
      },
    );
  }
}

class FriendsScreen extends StatefulWidget {
  final String me;
  const FriendsScreen({super.key, required this.me});
  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  late final _links = _mine(widget.me);
  String? _chatId, _chatName;
  final _users = _db.collection('users').limit(200).snapshots();

  @override
  Widget build(BuildContext context) {
    final chat = _chatId;
    if (chat != null) {
      return PrivateChat(id: chat, me: widget.me, name: _chatName!, onBack: () => setState(() => _chatId = null));
    }
    return Scaffold(
      backgroundColor: _glass,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: Colors.transparent,
        title: const Text('Amigos'),
        actions: [_close(context)],
      ),
      body: SafeArea(
          left: false,
          child: StreamBuilder(
            stream: _users,
            builder: (context, us) => StreamBuilder(
              stream: _links,
              builder: (context, ls) {
                if (ls.hasError) return const Center(child: Text('Não foi possível carregar.'));
                if (!ls.hasData) return const Center(child: CircularProgressIndicator());
                final users = {for (final d in us.data?.docs ?? <_Doc>[]) d.id: d.data()};
                if (ls.data!.docs.isEmpty) {
                  return const Center(child: Text('Abra o perfil de alguém na Comunidade e toque em Adicionar amigo.'));
                }
                return ListView(padding: const EdgeInsets.all(16), children: [
                  for (final d in ls.data!.docs) _tile(d, users[_other(d.data(), widget.me)]),
                ]);
              },
            ),
          )),
    );
  }

  Widget _tile(_Doc d, Map<String, dynamic>? u) {
    final f = d.data();
    final name = '${u?['name'] ?? 'Jogador'}';
    final accepted = f['status'] == 'accepted';
    final incoming = !accepted && f['from'] != widget.me;
    return Card(
      color: kCard.withAlpha(150),
      child: ListTile(
        leading: Stack(children: [
          _avatar(u),
          if (_online(u)) const Positioned(right: 0, bottom: 0, child: Icon(Icons.circle, size: 13, color: kOnline)),
        ]),
        title: Text(name),
        subtitle: Text(accepted ? 'Toque para conversar' : incoming ? 'Quer ser seu amigo' : 'Pedido enviado'),
        onTap: accepted
            ? () => setState(() {
                  _chatId = d.id;
                  _chatName = name;
                })
            : null,
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (incoming)
            IconButton(tooltip: 'Aceitar', icon: const Icon(Icons.check_rounded), onPressed: () => d.reference.update({'status': 'accepted'})),
          IconButton(tooltip: 'Remover', icon: const Icon(Icons.person_remove_rounded), onPressed: () => d.reference.delete()),
        ]),
      ),
    );
  }
}

class PrivateChat extends StatefulWidget {
  final String id, me, name;
  final VoidCallback? onBack;
  const PrivateChat({super.key, required this.id, required this.me, required this.name, this.onBack});
  @override
  State<PrivateChat> createState() => _PrivateChatState();
}

class _PrivateChatState extends State<PrivateChat> {
  final _text = TextEditingController();
  late final _col = _db.collection('friendships').doc(widget.id).collection('msgs');
  late final _stream = _col.orderBy('at', descending: true).limit(100).snapshots();

  late final _friend = _db.collection('users').doc(widget.id.split('_').firstWhere((u) => u != widget.me)).snapshots();

  Future<void> _send() async {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    _text.clear();
    try {
      await _col.add({'from': widget.me, 'text': t, 'at': FieldValue.serverTimestamp()});
    } catch (_) {
      if (!mounted) return;
      _text.text = t;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Mensagem não enviada.')));
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: _glass,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: widget.onBack == null
              ? null
              : IconButton(tooltip: 'Voltar', icon: const Icon(Icons.arrow_back_rounded), onPressed: widget.onBack),
          title: StreamBuilder(
            stream: _friend,
            builder: (context, snap) => Row(children: [
              _avatar(snap.data?.data() ?? {'name': widget.name}, 18),
              const SizedBox(width: 10),
              Expanded(child: Text(widget.name, overflow: TextOverflow.ellipsis)),
            ]),
          ),
          backgroundColor: Colors.transparent,
          actions: [_close(context)],
        ),
        body: SafeArea(
          left: false,
          child: Column(children: [
            Expanded(
              child: StreamBuilder(
                stream: _stream,
                builder: (context, snap) {
                  final docs = snap.data?.docs ?? <_Doc>[];
                  return ListView(reverse: true, padding: const EdgeInsets.all(12), children: [
                    for (final d in docs)
                      Align(
                        alignment: d.data()['from'] == widget.me ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 420),
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                              color: d.data()['from'] == widget.me ? kAccent : kCard, borderRadius: BorderRadius.circular(16)),
                          child: Text('${d.data()['text']}'),
                        ),
                      ),
                  ]);
                },
              ),
            ),
            TextField(
              controller: _text,
              maxLength: 1000,
              onSubmitted: (_) => _send(),
              decoration: InputDecoration(
                hintText: 'Mensagem',
                counterText: '',
                contentPadding: const EdgeInsets.all(14),
                suffixIcon: IconButton(icon: const Icon(Icons.send_rounded, color: kAccent), onPressed: _send),
              ),
            ),
          ]),
        ),
      );
}
