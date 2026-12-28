import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../session.dart';
import 'notices.dart';

typedef _Snap = QuerySnapshot<Map<String, dynamic>>;

/// Avisa de posts, mensagens de amigos e respostas do suporte enquanto o app está rodando.
Future<void> startSocialNotices() async {
  try {
    await entrar();
  } catch (_) {
    Timer(const Duration(minutes: 1), startSocialNotices); // sem internet: tenta depois
    return;
  }
  final db = FirebaseFirestore.instance;
  final subs = <StreamSubscription<Object?>>[];
  final chats = <String, StreamSubscription<Object?>>{};
  String? current;

  FirebaseAuth.instance.authStateChanges().listen((user) {
    final me = user?.uid;
    if (me == current) return;
    current = me;
    for (final s in [...subs, ...chats.values]) {
      s.cancel();
    }
    subs.clear();
    chats.clear();
    if (me == null) return;
    final since = Timestamp.now();

    StreamSubscription<Object?> watch(Query<Map<String, dynamic>> q, void Function(String id, Map<String, dynamic> m) onNew) =>
        q.where('at', isGreaterThan: since).orderBy('at').limitToLast(5).snapshots().listen((_Snap s) {
          for (final c in s.docChanges) {
            final m = c.doc.data();
            if (c.type == DocumentChangeType.added && m != null) onNew(c.doc.id, m);
          }
        }, onError: (_) {});

    subs.add(watch(db.collection('posts'), (id, m) {
      if (m['uid'] == me) return;
      Notices.instance.addSocial(Notice('post-$id', '${m['name']} publicou',
          '${m['text']}'.isEmpty ? '📷 Foto' : '${m['text']}'));
    }));

    subs.add(watch(db.collection('chats').doc(me).collection('msgs'), (id, m) {
      if (m['from'] != 'agent') return;
      Notices.instance.addSocial(Notice('sup-$id', 'Suporte respondeu', '${m['text']}'));
    }));

    subs.add(db.collection('friendships').where('users', arrayContains: me).snapshots().listen((s) {
      for (final d in s.docs) {
        final f = d.data();
        final other = (f['users'] as List).firstWhere((u) => u != me) as String;
        if (f['status'] == 'pending' && f['from'] != me) {
          Notices.instance.addSocial(Notice('friend-${d.id}', 'Pedido de amizade', 'Toque no card de amigos para aceitar.'));
        }
        if (f['status'] != 'accepted' || chats.containsKey(d.id)) continue;
        chats[d.id] = watch(d.reference.collection('msgs'), (id, m) async {
          if (m['from'] == me) return;
          final user = await db.collection('users').doc(other).get();
          Notices.instance.addSocial(Notice('msg-$id', '${user.data()?['name'] ?? 'Amigo'}', '${m['text']}'));
        });
      }
    }, onError: (_) {}));
  });
}
