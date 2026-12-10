import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'data.dart';
import 'widgets.dart';

const _weatherLabels = {'summary': 'Ringkasan', 'temperature': 'Suhu', 'best_season': 'Musim terbaik'};

/// Label above text, for the free-form facts of a country, destination or place.
Widget _fact(BuildContext context, String label, String text) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Text(label, style: Theme.of(context).textTheme.labelLarge), Text(text)],
      ),
    );

class CountryScreen extends ConsumerWidget {
  const CountryScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = countryProvider((id: id, userId: currentUserId(ref)));
    final value = ref.watch(provider);
    return ExplorePage(
      title: value.value?.name ?? 'Negara',
      child: AsyncView(
        value: value,
        onRetry: () => ref.invalidate(provider),
        builder: (c) => ListView(
          padding: const EdgeInsets.all(AppSpace.m),
          children: [
            Text('${c.flag} ${c.name}'.trim(), style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: AppSpace.m),
            for (final MapEntry(:key, :value) in c.facts.entries) _fact(context, key, value),
            if (c.emergencyNumbers.isNotEmpty)
              Section(title: 'Nomor darurat', children: [
                for (final MapEntry(:key, :value) in c.emergencyNumbers.entries) _fact(context, key, value),
              ]),
            if (c.visa != null) Section(title: 'Visa', children: [VisaCard(c.visa!)]),
            if (c.popular.isNotEmpty)
              Section(title: 'Destinasi populer', children: [
                CardGrid(children: [for (final d in c.popular) DestinationCard(d)]),
              ]),
          ],
        ),
      ),
    );
  }
}

class DestinationScreen extends ConsumerWidget {
  const DestinationScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(destinationProvider(id));
    return ExplorePage(
      title: value.value?.name ?? 'Destinasi',
      child: AsyncView(
        value: value,
        onRetry: () => ref.invalidate(destinationProvider(id)),
        builder: (d) => PagedList(
          url: '/destinations/$id/tourist-places',
          empty: const EmptyState(icon: Icons.place_rounded, message: 'Belum ada tempat wisata'),
          itemBuilder: (item) => _PlaceCard(Place.fromJson(item)),
          header: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Photo(d.photoUrl),
              const SizedBox(height: AppSpace.m),
              Text(d.name, style: Theme.of(context).textTheme.headlineMedium),
              if (d.tags.isNotEmpty) Text(d.tags.map((t) => interestLabels[t] ?? t).join(' · ')),
              if (d.description != null) Text(d.description!),
              Wrap(
                spacing: AppSpace.s,
                children: [
                  if (d.countryId != null)
                    TextButton.icon(
                      onPressed: () => context.push('/t/countries/${d.countryId}'),
                      icon: const Icon(Icons.public_rounded),
                      label: Text(d.countryName ?? 'Info negara'),
                    ),
                  if (d.mapsUrl != null) LinkButton(label: 'Buka peta', url: d.mapsUrl!, icon: Icons.map_rounded),
                ],
              ),
              FilledButton.icon(
                onPressed: () => context.push('/t/guides?destination_id=$id'),
                icon: const Icon(Icons.hiking_rounded),
                label: const Text('Cari pemandu'),
              ),
              if (d.transportation != null || d.weather.isNotEmpty)
                Section(title: 'Info perjalanan', children: [
                  if (d.transportation != null) _fact(context, 'Transportasi', d.transportation!),
                  for (final MapEntry(:key, :value) in d.weather.entries)
                    _fact(context, _weatherLabels[key] ?? key, value),
                ]),
              const Section(title: 'Tempat wisata', children: []),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlaceCard extends StatelessWidget {
  const _PlaceCard(this.place);

  final Place place;

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/t/places/${place.id}'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Photo(place.photoUrl, icon: Icons.place_rounded),
              ListTile(
                title: Text(place.name),
                subtitle: Text([?place.category, if (place.rating != null) '★ ${place.rating}'].join(' · ')),
              ),
            ],
          ),
        ),
      );
}

class PlaceScreen extends ConsumerWidget {
  const PlaceScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(placeProvider(id));
    return ExplorePage(
      title: value.value?.name ?? 'Tempat wisata',
      child: AsyncView(
        value: value,
        onRetry: () => ref.invalidate(placeProvider(id)),
        builder: (p) => ListView(
          padding: const EdgeInsets.all(AppSpace.m),
          children: [
            Photo(p.photoUrl, icon: Icons.place_rounded),
            const SizedBox(height: AppSpace.m),
            Text(p.name, style: Theme.of(context).textTheme.headlineMedium),
            if (p.category != null || p.rating != null)
              Text([?p.category, if (p.rating != null) '★ ${p.rating}'].join(' · ')),
            if (p.description != null) Text(p.description!),
            RouteActions(p),
            if (p.mapsUrl != null) Align(
              alignment: Alignment.centerLeft,
              child: LinkButton(label: 'Buka peta', url: p.mapsUrl!, icon: Icons.map_rounded),
            ),
            Section(title: 'Keramaian', children: [_CrowdCard(p.crowd)]),
            Section(title: 'Info', children: [
              if (p.address != null) _fact(context, 'Alamat', p.address!),
              if (p.cost != null && p.currency != null)
                _fact(context, 'Perkiraan biaya', formatMoney(p.cost!, p.currency!)),
              for (final MapEntry(:key, :value) in p.openingHours.entries) _fact(context, 'Buka $key', value),
              if (p.phone != null) _fact(context, 'Telepon', p.phone!),
              if (p.website != null)
                Align(alignment: Alignment.centerLeft, child: LinkButton(label: 'Situs web', url: p.website!)),
            ]),
          ],
        ),
      ),
    );
  }
}

class _CrowdCard extends StatelessWidget {
  const _CrowdCard(this.crowd);

  final Crowd crowd;

  @override
  Widget build(BuildContext context) {
    final known = crowd.source == 'estimated' || crowd.source == 'actual';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(crowdText(crowd), style: Theme.of(context).textTheme.titleMedium),
            if (crowd.source == 'estimated') const Text('Berdasarkan pola kunjungan hari ini, bukan data langsung.'),
            if (known)
              for (final point in crowd.typical)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.s),
                  child: Row(
                    children: [
                      SizedBox(width: AppSpace.xl + AppSpace.m, child: Text(point.hour)),
                      Expanded(child: LinearProgressIndicator(value: point.percent / 100)),
                      const SizedBox(width: AppSpace.s),
                      Text('${point.percent}%'),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
