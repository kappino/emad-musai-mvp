import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/artwork.dart';
import '../providers/curator_auth_provider.dart';
import '../repositories/museum_repository.dart';
import '../widgets/status_badge.dart';
import 'artwork_detail_screen.dart';
import 'curator_dashboard_screen.dart';
import 'curator_login_screen.dart';
import 'route_map_screen.dart';

class CatalogScreen extends StatefulWidget {
  const CatalogScreen({super.key});

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final _searchCtrl = TextEditingController();
  final Set<int> _selectedIds = {};
  List<Artwork> _artworks = [];
  int? _floorFilter;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = context.read<MuseumRepository>();
      final items = await repo.getArtworks(
        floor: _floorFilter,
        query: _searchCtrl.text,
      );
      if (!mounted) return;
      setState(() {
        _artworks = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _toggleSelection(int id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  void _openRoute() {
    if (_selectedIds.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RouteMapScreen(artworkIds: _selectedIds.toList()),
      ),
    );
  }

  Future<void> _openCuratorArea() async {
    final auth = context.read<CuratorAuthProvider>();
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => auth.isLoggedIn
            ? const CuratorDashboardScreen()
            : const CuratorLoginScreen(),
      ),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.read<MuseumRepository>();
    final auth = context.watch<CuratorAuthProvider>();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('MusAI · MANN Napoli'),
            Text(
              'Guida AI · ${repo.backendLabel}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: _openCuratorArea,
            icon: Icon(
              auth.isLoggedIn ? Icons.admin_panel_settings : Icons.lock_outline,
            ),
            label: Text(auth.isLoggedIn ? 'Curatore' : 'Area Museo'),
          ),
        ],
      ),
      floatingActionButton: _selectedIds.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _openRoute,
              icon: const Icon(Icons.alt_route),
              label: Text('Percorso (${_selectedIds.length} opere)'),
            ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: TextField(
              controller: _searchCtrl,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _load(),
              decoration: InputDecoration(
                hintText:
                    'Cerca opera, autore o sala (es. Ercole, Caracalla)...',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                suffixIcon: _searchCtrl.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchCtrl.clear();
                          _load();
                        },
                      ),
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                FilterChip(
                  label: const Text('Tutti i piani'),
                  selected: _floorFilter == null,
                  onSelected: (_) {
                    setState(() => _floorFilter = null);
                    _load();
                  },
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('Piano Terra · Farnese'),
                  selected: _floorFilter == 0,
                  onSelected: (_) {
                    setState(() => _floorFilter = 0);
                    _load();
                  },
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('Primo Piano · Pompei & Mosaici'),
                  selected: _floorFilter == 1,
                  onSelected: (_) {
                    setState(() => _floorFilter = 1);
                    _load();
                  },
                ),
              ],
            ),
          ),
          if (_selectedIds.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
              child: Row(
                children: [
                  Icon(
                    Icons.tips_and_updates_outlined,
                    size: 16,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Seleziona le opere focus per generare il percorso sala per sala.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: RefreshIndicator(onRefresh: _load, child: _buildList()),
          ),
        ],
      ),
    );
  }

  Widget _buildList() {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('Riprova')),
            ],
          ),
        ),
      );
    }
    if (_loading && _artworks.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_artworks.isEmpty) {
      return const Center(child: Text('Nessuna opera trovata.'));
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 92),
      itemCount: _artworks.length,
      itemBuilder: (context, index) {
        final art = _artworks[index];
        final selected = _selectedIds.contains(art.id);
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ArtworkDetailScreen(artwork: art),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 96,
                  height: 112,
                  child: art.imageUrl.isEmpty
                      ? const ColoredBox(
                          color: Color(0xFFE5E7EB),
                          child: Icon(Icons.museum, size: 36),
                        )
                      : Image.network(
                          art.imageUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const ColoredBox(
                            color: Color(0xFFE5E7EB),
                            child: Icon(Icons.museum, size: 36),
                          ),
                        ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                art.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            Checkbox(
                              value: selected,
                              visualDensity: VisualDensity.compact,
                              onChanged: (_) => _toggleSelection(art.id),
                            ),
                          ],
                        ),
                        Text(
                          '${art.floorLabel} · ${art.room}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 6),
                        StatusBadge(artwork: art),
                        const SizedBox(height: 6),
                        Text(
                          art.summary,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
