import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'data.dart';
import 'widgets.dart';

class ExploreScreen extends StatelessWidget {
  const ExploreScreen({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpace.m, AppSpace.m, AppSpace.m, 0),
              child: Row(
                children: [
                  Expanded(child: Text('Jelajah', style: Theme.of(context).textTheme.headlineMedium)),
                  TextButton.icon(
                    onPressed: () => context.push('/t/guides'),
                    icon: const Icon(Icons.hiking_rounded),
                    label: const Text('Cari pemandu'),
                  ),
                ],
              ),
            ),
            const TabBar(tabs: [Tab(text: 'Destinasi'), Tab(text: 'Negara'), Tab(text: 'Peta')]),
            const Expanded(child: TabBarView(children: [_Destinations(), _Countries(), _MapSearch()])),
          ],
        ),
      );
}

class _Destinations extends StatefulWidget {
  const _Destinations();

  @override
  State<_Destinations> createState() => _DestinationsState();
}

class _DestinationsState extends State<_Destinations> {
  String _search = '';
  final _interests = <String>{};

  @override
  Widget build(BuildContext context) {
    final query = {
      if (_search.isNotEmpty) 'q': _search,
      if (_interests.isNotEmpty) 'interests': _interests.join(','),
    };
    return PagedList(
      url: Uri(path: '/destinations', queryParameters: query.isEmpty ? null : query).toString(),
      itemBuilder: (item) => DestinationCard(Destination.fromJson(item)),
      empty: const EmptyState(icon: Icons.travel_explore_rounded, message: 'Belum ada destinasi'),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SearchField(
            hint: 'Cari destinasi atau negara',
            initial: _search,
            onSubmitted: (value) => setState(() => _search = value),
          ),
          const SizedBox(height: AppSpace.s),
          Wrap(
            spacing: AppSpace.s,
            children: [
              for (final MapEntry(:key, :value) in interestLabels.entries)
                FilterChip(
                  label: Text(value),
                  selected: _interests.contains(key),
                  onSelected: (on) => setState(() => on ? _interests.add(key) : _interests.remove(key)),
                ),
            ],
          ),
          // The server ranks matches first; it does not hide the rest.
          if (_interests.isNotEmpty) const Text('Yang sesuai minatmu ditaruh paling atas.'),
        ],
      ),
    );
  }
}

class _Countries extends ConsumerStatefulWidget {
  const _Countries();

  @override
  ConsumerState<_Countries> createState() => _CountriesState();
}

class _CountriesState extends ConsumerState<_Countries> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final provider = countriesProvider(_search);
    final value = ref.watch(provider);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(AppSpace.m),
          child: SearchField(
            hint: 'Cari negara',
            initial: _search,
            onSubmitted: (v) => setState(() => _search = v),
          ),
        ),
        Expanded(
          child: AsyncView(
            value: value,
            onRetry: () => ref.invalidate(provider),
            builder: (countries) => countries.isEmpty
                ? const EmptyState(icon: Icons.public_off_rounded, message: 'Negara nggak ditemukan')
                // The list is not paginated (every country at once), so build rows lazily.
                : ListView.builder(
                    itemCount: countries.length,
                    itemBuilder: (context, i) => ListTile(
                      leading: Text(countries[i].flag, style: Theme.of(context).textTheme.headlineSmall),
                      title: Text(countries[i].name),
                      onTap: () => context.push('/t/countries/${countries[i].id}'),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

class _MapSearch extends ConsumerStatefulWidget {
  const _MapSearch();

  @override
  ConsumerState<_MapSearch> createState() => _MapSearchState();
}

class _MapSearchState extends ConsumerState<_MapSearch> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    // The server wants at least two characters.
    final provider = _query.length < 2 ? null : mapSearchProvider(_query);
    return ListView(
      padding: const EdgeInsets.all(AppSpace.m),
      children: [
        SearchField(
          hint: 'Cari tempat di peta',
          initial: _query,
          onSubmitted: (v) => setState(() => _query = v),
        ),
        const SizedBox(height: AppSpace.m),
        if (provider == null)
          const EmptyState(icon: Icons.map_rounded, message: 'Ketik minimal 2 huruf untuk mencari tempat')
        else
          AsyncView(
            value: ref.watch(provider),
            onRetry: () => ref.invalidate(provider),
            builder: (places) => places.isEmpty
                ? const EmptyState(icon: Icons.wrong_location_rounded, message: 'Tempat nggak ditemukan')
                : CardGrid(
                    children: [
                      for (final p in places)
                        Card(
                          key: ValueKey('${p.name}|${p.lat}|${p.lng}'),
                          child: Padding(
                            padding: const EdgeInsets.all(AppSpace.m),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(p.name, style: Theme.of(context).textTheme.titleMedium),
                                if (p.address != null) Text(p.address!),
                                if (p.rating != null) Text('★ ${p.rating} di Google Maps'),
                                RouteActions(p),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
      ],
    );
  }
}
