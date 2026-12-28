import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../session.dart';
import '../state.dart';
import '../theme.dart';

/// Caixa de login e criação de conta, usada no perfil e na entrada da Comunidade.
class AccountCard extends StatefulWidget {
  final AppState state;
  const AccountCard({super.key, required this.state});
  @override
  State<AccountCard> createState() => _AccountCardState();
}

class _AccountCardState extends State<AccountCard> {
  final _email = TextEditingController(), _pass = TextEditingController();
  late final Future<String> _ready = entrar();
  bool _busy = false;
  String? _msg;

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _restore(String uid) async {
    final data = (await FirebaseFirestore.instance.collection('users').doc(uid).get()).data();
    if (data == null || data['name'] == null) return;
    final s = widget.state;
    s.saveProfile('${data['name']}', '${data['bio'] ?? ''}', s.status);
    s.setAvatarColor(data['color'] as int? ?? 0);
    if (data['photo'] != null) s.setPhoto(base64Decode(data['photo'] as String));
  }

  Future<void> _run(Future<String> Function(FirebaseAuth auth, String email, String pass) action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _msg = null;
    });
    String msg;
    try {
      await entrar();
      msg = await action(FirebaseAuth.instance, _email.text.trim(), _pass.text);
    } on FirebaseAuthException catch (e) {
      msg = switch (e.code) {
        'email-already-in-use' => 'Esse e-mail já tem conta. Toque em Entrar.',
        'weak-password' => 'A senha precisa de pelo menos 6 caracteres.',
        'invalid-email' || 'missing-email' => 'Digite um e-mail válido.',
        'invalid-credential' || 'wrong-password' || 'user-not-found' => 'E-mail ou senha incorretos.',
        _ => 'Não deu certo (${e.code}).',
      };
    } catch (_) {
      msg = 'Sem conexão. Tente de novo.';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _msg = msg;
      });
    }
  }

  void _enter() => _run((auth, email, pass) async {
        final uid = (await auth.signInWithEmailAndPassword(email: email, password: pass)).user!.uid;
        await _restore(uid);
        return 'Você entrou.';
      });

  // quem já usava o app mantém o mesmo perfil e os posts
  void _create() => _run((auth, email, pass) async {
        if (email.isEmpty || pass.isEmpty) return 'Preencha e-mail e senha.';
        final user = auth.currentUser;
        if (user != null && user.isAnonymous) {
          await user.linkWithCredential(EmailAuthProvider.credential(email: email, password: pass));
        } else {
          await auth.createUserWithEmailAndPassword(email: email, password: pass);
        }
        return 'Conta criada.';
      });

  void _reset() => _run((auth, email, pass) async {
        await auth.sendPasswordResetEmail(email: email);
        return 'Enviamos o link de nova senha para o seu e-mail.';
      });

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
        future: _ready,
        builder: (context, ready) {
          if (!ready.hasData) return const SizedBox.shrink();
          return StreamBuilder<User?>(
            stream: FirebaseAuth.instance.userChanges(),
            builder: (context, snap) {
              final user = snap.data;
              final logged = user != null && !user.isAnonymous;
              return Card(
                color: kCard,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: logged
                      ? Text('Conta: ${user.email}')
                      : Column(mainAxisSize: MainAxisSize.min, children: [
                          const Text('Entre ou crie sua conta',
                              style: TextStyle(color: kInk, fontSize: 18, fontWeight: FontWeight.w700)),
                          TextField(
                              controller: _email,
                              keyboardType: TextInputType.emailAddress,
                              decoration: const InputDecoration(labelText: 'E-mail')),
                          TextField(controller: _pass, obscureText: true, decoration: const InputDecoration(labelText: 'Senha')),
                          const SizedBox(height: 12),
                          Wrap(spacing: 10, runSpacing: 8, alignment: WrapAlignment.center, children: [
                            FilledButton(onPressed: _busy ? null : _enter, child: const Text('Entrar')),
                            OutlinedButton(onPressed: _busy ? null : _create, child: const Text('Criar conta')),
                            TextButton(onPressed: _busy ? null : _reset, child: const Text('Esqueci a senha')),
                          ]),
                          if (_msg != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_msg!)),
                        ]),
                ),
              );
            },
          );
        },
      );
}

/// Só mostra [child] para quem está com a conta conectada.
class AccountGate extends StatefulWidget {
  final AppState state;
  final Widget child;
  const AccountGate({super.key, required this.state, required this.child});
  @override
  State<AccountGate> createState() => _AccountGateState();
}

class _AccountGateState extends State<AccountGate> {
  late Future<String> _ready = entrar();

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
        future: _ready,
        builder: (context, ready) {
          if (ready.hasData) {
            return StreamBuilder<User?>(
              stream: FirebaseAuth.instance.userChanges(),
              initialData: FirebaseAuth.instance.currentUser,
              builder: (context, snap) {
                final user = snap.data;
                if (user != null && !user.isAnonymous) return KeyedSubtree(key: ValueKey(user.uid), child: widget.child);
                return _page(AccountCard(state: widget.state));
              },
            );
          }
          return _page(ready.hasError
              ? FilledButton(onPressed: () => setState(() => _ready = entrar()), child: const Text('Sem conexão. Tentar de novo'))
              : const CircularProgressIndicator());
        },
      );

  Widget _page(Widget body) => Scaffold(
        backgroundColor: kBg,
        appBar: AppBar(title: const Text('Comunidade'), backgroundColor: kBg),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: body),
          ),
        ),
      );
}
