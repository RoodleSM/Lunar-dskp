import 'package:flutter/material.dart';
import '../models.dart';
import '../state.dart';
import '../theme.dart';
import '../ui/art.dart';
import '../ui/avatar.dart';
import '../ui/widgets.dart';
import 'details.dart';
import 'profile_screen.dart';

/// Loja em formato de vitrine: destaque grande e fileiras horizontais.
class StoreScreen extends StatefulWidget {
  final AppState state;
  final bool search;
  const StoreScreen({super.key, required this.state, this.search = false});
  @override
  State<StoreScreen> createState() => _StoreScreenState();
}

class _StoreScreenState extends State<StoreScreen> {
  late final _ctl = TextEditingController(text: widget.state.query);
  CloudItem? _selected;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  /// Arte horizontal da Steam; jogos de outras lojas (ou sem a imagem) usam o SteamGridDB.
  Widget _steam(CloudItem g, String file) {
    final fallback = BannerArt(g, key: ValueKey('art-${g.id}'));
    final id = g.steamId;
    if (id == null) return fallback;
    return Image.network(
      'https://shared.steamstatic.com/store_item_assets/steam/apps/$id/$file',
      key: ValueKey('$file-$id'),
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      cacheWidth: file == 'header.jpg' ? 460 : 1280,
      errorBuilder: (_, __, ___) => fallback,
    );
  }

  /// Uma fileira por gênero, da maior para a menor; sem gênero vai para "Outros".
  List<MapEntry<String, List<CloudItem>>> _categories(List<CloudItem> games) {
    final map = <String, List<CloudItem>>{};
    for (final g in games) {
      (map[g.genre.isEmpty ? 'Outros' : g.genre] ??= []).add(g);
    }
    return map.entries.toList()
      ..sort((a, b) => a.key == 'Outros'
          ? 1
          : b.key == 'Outros'
              ? -1
              : b.value.length.compareTo(a.value.length));
  }

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 10, 24, 2),
        child: Text(text, style: const TextStyle(color: kInk, fontSize: 18, fontWeight: FontWeight.w700)),
      );

  Widget _round(IconData icon, VoidCallback onTap) => Tap(
        radius: 24,
        onTap: onTap,
        child: Container(
          width: 56,
          height: 44,
          decoration: BoxDecoration(color: const Color(0x99202433), borderRadius: BorderRadius.circular(24)),
          child: Icon(icon, color: kInk),
        ),
      );

  Widget _hero(AppState s, CloudItem? g, double height) => SizedBox(
        height: height,
        child: Stack(fit: StackFit.expand, children: [
          if (g != null)
            Align(
              alignment: Alignment.centerRight,
              child: FractionallySizedBox(widthFactor: .75, heightFactor: 1, child: _steam(g, 'library_hero.jpg')),
            ),
          const DecoratedBox(
              decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [kBg, kBg, Color(0x00000000)], stops: [0, .28, .65]))),
          const DecoratedBox(
              decoration: BoxDecoration(
                  gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00000000), Color(0x00000000), kBg],
                      stops: [0, .65, 1]))),
          if (g != null)
            Positioned(
              left: 24,
              bottom: 16,
              width: 340,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(g.title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kInk, fontSize: 30, fontWeight: FontWeight.w900, height: 1.05)),
                const SizedBox(height: 14),
                Row(children: [
                  LunarButton(
                      label: s.isOwned(g) ? 'Jogar' : 'Adquirir',
                      icon: s.isOwned(g) ? Icons.play_arrow_rounded : Icons.shopping_cart_outlined,
                      primary: !s.isOwned(g),
                      onTap: () => openCloud(context, s, g)),
                  const SizedBox(width: 12),
                  _round(Icons.more_horiz_rounded, () => showDetails(context, s, g)),
                ]),
              ]),
            ),
        ]),
      );

  Widget _row(AppState s, List<CloudItem> games, CloudItem? selected, String empty) => SizedBox(
        height: 98,
        child: games.isEmpty
            ? Padding(padding: const EdgeInsets.all(24), child: Text(empty, style: const TextStyle(color: kInkSoft)))
            : ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
                itemCount: games.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, i) {
                  final g = games[i];
                  void select() => setState(() => _selected = g);
                  return Focus(
                    canRequestFocus: false,
                    skipTraversal: true,
                    onFocusChange: (focused) {
                      if (focused) select();
                    },
                    // primeiro toque mostra no destaque; o segundo abre os detalhes
                    child: Tap(
                      radius: 12,
                      onTap: () => selected?.id == g.id ? showDetails(context, s, g) : select(),
                      child: Container(
                        width: 186,
                        foregroundDecoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: selected?.id == g.id ? kAccent : kRim, width: selected?.id == g.id ? 3 : 1),
                        ),
                        child: ClipRRect(borderRadius: BorderRadius.circular(12), child: _steam(g, 'header.jpg')),
                      ),
                    ),
                  );
                },
              ),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.state,
        builder: (context, _) {
          final s = widget.state;
          final games = s.store;
          final favs = s.favorites;
          final selected = _selected ?? games.firstOrNull ?? favs.firstOrNull;
          final loading = s.storeAll ? s.catalogAllLoading : s.freeLoading;
          final rows = [if (favs.isNotEmpty) MapEntry('Favoritos', favs), ..._categories(games)];
          return Scaffold(
            backgroundColor: kBg,
            body: SafeArea(
              child: LayoutBuilder(
                builder: (context, box) => Stack(children: [
                  // só monta as fileiras que estão na tela
                  ListView.builder(
                    padding: const EdgeInsets.only(bottom: 16),
                    itemCount: rows.length + 2,
                    itemBuilder: (context, i) {
                      if (i == 0) return _hero(s, selected, (box.maxHeight * .6).clamp(200, 520));
                      if (i == 1) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(24, 0, 24, 2),
                          child: Row(children: [
                            LunarButton(label: 'Gratuitos', primary: !s.storeAll, onTap: () => s.setStoreAll(false)),
                            const SizedBox(width: 8),
                            LunarButton(label: 'Todos', primary: s.storeAll, onTap: () => s.setStoreAll(true)),
                            const SizedBox(width: 12),
                            if (loading)
                              const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                            else if (games.isEmpty)
                              const Text('Nada encontrado.', style: TextStyle(color: kInkSoft)),
                          ]),
                        );
                      }
                      final row = rows[i - 2];
                      return Column(
                          key: ValueKey(row.key),
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [_title(row.key), _row(s, row.value, selected, '')]);
                    },
                  ),
                  Positioned(left: 16, top: 10, child: _round(Icons.arrow_back_rounded, () => Navigator.of(context).pop())),
                  Positioned(
                    right: 16,
                    top: 10,
                    child: Row(children: [
                      Container(
                        width: (box.maxWidth * .34).clamp(180, 420),
                        height: 44,
                        decoration: BoxDecoration(color: const Color(0xaa202433), borderRadius: BorderRadius.circular(24)),
                        child: TextField(
                          controller: _ctl,
                          autofocus: widget.search,
                          onChanged: (v) {
                            _selected = null;
                            s.setQuery(v);
                          },
                          textAlignVertical: TextAlignVertical.center,
                          decoration: const InputDecoration(
                              isCollapsed: true,
                              border: InputBorder.none,
                              prefixIcon: Icon(Icons.search_rounded, color: kInk),
                              hintText: 'Buscar jogos...'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Tap(
                        radius: 24,
                        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProfileScreen(state: s))),
                        child: LunarAvatar(state: s, size: 44),
                      ),
                    ]),
                  ),
                ]),
              ),
            ),
          );
        },
      );
}
