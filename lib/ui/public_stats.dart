import 'package:flutter/material.dart';
import '../screens/profile_screen.dart';
import '../models.dart';
import '../screens/details.dart';
import '../state.dart';
import '../theme.dart';
import 'art.dart';
import 'widgets.dart';

/// O que os outros veem no seu perfil. Vai junto do documento do usuário no Firebase.
Map<String, Object> statsMap(AppState s) {
  List<Map<String, Object>> games(List<CloudItem> list) => [
        for (final g in list.take(8))
          {
            'title': g.title,
            'cover': g.cover,
            'appId': g.appId,
            'gfnId': g.gfnId,
            'banner': g.banner,
            'time': s.playSecondsOf(g),
          }
      ];
  return {
    'time': s.totalPlaySeconds,
    'sessions': s.sessions,
    'opened': s.played.length,
    'favCount': s.favs.length,
    'recent': games(s.recentGames),
    'favorites': games(s.favorites),
  };
}

const _soft = TextStyle(color: kInkSoft, fontSize: 12);

/// Cartões de estatísticas, jogos e conquistas de outra pessoa.
class PublicStats extends StatelessWidget {
  final AppState state;
  final Map<String, dynamic>? stats;
  const PublicStats({super.key, required this.state, required this.stats});

  int _n(String key) => (stats?[key] as num?)?.toInt() ?? 0;

  Widget _title(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 0, 8),
        child: Text(t, style: const TextStyle(color: kInk, fontSize: 15, fontWeight: FontWeight.w800)),
      );

  Widget _stat(IconData icon, String value, String label) => LunarPanel(
        padding: const EdgeInsets.all(12),
        child: SizedBox(
          width: 100,
          child: Column(children: [
            Icon(icon, color: kAccent, size: 20),
            const SizedBox(height: 6),
            Text(value, maxLines: 1, style: const TextStyle(color: kInk, fontSize: 15, fontWeight: FontWeight.w800)),
            Text(label, style: _soft),
          ]),
        ),
      );

  Widget _games(BuildContext context, String key) {
    final list = (stats?[key] as List?) ?? const [];
    if (list.isEmpty) return const Text('Nada por aqui ainda.', style: _soft);
    return SizedBox(
      height: 130,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: list.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final m = Map<String, dynamic>.from(list[i] as Map);
          final g = CloudItem('${m['title']}', '${m['cover'] ?? ''}', '${m['appId'] ?? '0'}', '', '${m['gfnId'] ?? ''}',
              '${m['banner'] ?? ''}');
          final time = (m['time'] as num?)?.toInt() ?? 0;
          return SizedBox(
            width: 96,
            child: Column(children: [
              Tap(
                onTap: () => showDetails(context, state, g),
                child: SizedBox(
                    width: 96, height: 96, child: ClipRRect(borderRadius: BorderRadius.circular(13), child: SquareArt(g))),
              ),
              const SizedBox(height: 4),
              Text(g.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: kInk, fontSize: 11)),
              if (time >= 60) Text(formatPlayTime(time), style: const TextStyle(color: kInkSoft, fontSize: 10)),
            ]),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (stats == null) {
      return const Padding(
          padding: EdgeInsets.all(16), child: Text('Essa pessoa ainda não atualizou o app.', style: _soft));
    }
    final got = [
      if (_n('sessions') >= 1) 'Decolagem',
      if (_n('opened') >= 5) 'Explorador',
      if (_n('favCount') >= 5) 'Colecionador',
      if (_n('sessions') >= 20) 'Frequente',
      if (_n('time') >= 36000) 'Maratonista',
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 12),
      Wrap(spacing: 10, runSpacing: 10, children: [
        _stat(Icons.schedule_rounded, formatPlayTime(_n('time')), 'Tempo jogado'),
        _stat(Icons.play_circle_outline_rounded, '${_n('sessions')}', 'Sessões'),
        _stat(Icons.sports_esports_outlined, '${_n('opened')}', 'Jogos abertos'),
        _stat(Icons.favorite_border, '${_n('favCount')}', 'Favoritos'),
      ]),
      _title('Jogados recentemente'),
      _games(context, 'recent'),
      _title('Favoritos'),
      _games(context, 'favorites'),
      _title('Conquistas (${got.length} de 5)'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final name in got) Chip(avatar: const Icon(Icons.emoji_events_rounded, size: 16), label: Text(name)),
      ]),
    ]);
  }
}
