import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../auth/auth.dart';
import 'data.dart';

const _photoHeight = 140.0;
const _twoColumns = 560.0;

/// Frame of the pages outside the shells.
class ExplorePage extends StatelessWidget {
  const ExplorePage({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: Breakpoints.maxContent),
              child: child,
            ),
          ),
        ),
      );
}

/// One column on a phone, up to three on a wide screen.
class CardGrid extends StatelessWidget {
  const CardGrid({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final columns = box.maxWidth >= Breakpoints.wide ? 3 : (box.maxWidth >= _twoColumns ? 2 : 1);
        final width = (box.maxWidth - AppSpace.s * (columns - 1)) / columns;
        return Wrap(
          spacing: AppSpace.s,
          runSpacing: AppSpace.s,
          children: [for (final child in children) SizedBox(width: width, child: child)],
        );
      });
}

class Section extends StatelessWidget {
  const Section({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.l, bottom: AppSpace.s),
            child: Text(title, style: Theme.of(context).textTheme.titleLarge),
          ),
          ...children,
        ],
      );
}

class Photo extends StatelessWidget {
  const Photo(this.url, {super.key, this.icon = Icons.landscape_rounded});

  final String? url;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final placeholder = ColoredBox(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: Center(child: Icon(icon, size: AppSpace.xl)),
    );
    return SizedBox(
      height: _photoHeight,
      width: double.infinity,
      child: url == null
          ? placeholder
          : Image.network(url!, fit: BoxFit.cover, errorBuilder: (_, _, _) => placeholder),
    );
  }
}

class DestinationCard extends StatelessWidget {
  const DestinationCard(this.destination, {super.key});

  final Destination destination;

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/t/destinations/${destination.id}'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Photo(destination.photoUrl),
              ListTile(
                title: Text(destination.name),
                subtitle: destination.tags.isEmpty
                    ? null
                    : Text(destination.tags.map((t) => interestLabels[t] ?? t).join(' · ')),
              ),
            ],
          ),
        ),
      );
}

/// "Belum ada ulasan" instead of a made-up zero rating.
String ratingText(Guide g) =>
    g.ratingCount == 0 || g.rating == null ? 'Belum ada ulasan' : '★ ${g.rating} (${g.ratingCount} ulasan)';

String languageText(List<String> codes) => codes.map((c) => guideLanguages[c] ?? c).join(', ');

class GuideAvatar extends StatelessWidget {
  const GuideAvatar(this.url, {super.key, this.radius});

  final String? url;
  final double? radius;

  @override
  Widget build(BuildContext context) => CircleAvatar(
        radius: radius,
        foregroundImage: url == null ? null : NetworkImage(url!),
        onForegroundImageError: url == null ? null : (_, _) {},
        child: const Icon(Icons.person_rounded),
      );
}

class GuideCard extends StatelessWidget {
  const GuideCard(this.guide, {super.key});

  final Guide guide;

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: () => context.push('/t/guides/${guide.id}'),
          leading: GuideAvatar(guide.photoUrl),
          title: Text(guide.name),
          subtitle: Text([
            ratingText(guide),
            if (guide.languages.isNotEmpty) languageText(guide.languages),
            if (guide.minPrice != null && guide.minPriceCurrency != null)
              'Mulai ${formatMoney(guide.minPrice!, guide.minPriceCurrency!)}',
          ].join('\n')),
        ),
      );
}

/// Disabled while its action runs.
class BusyButton extends StatefulWidget {
  const BusyButton({super.key, required this.label, required this.onPressed});

  final String label;
  final Future<void> Function() onPressed;

  @override
  State<BusyButton> createState() => _BusyButtonState();
}

class _BusyButtonState extends State<BusyButton> {
  bool _busy = false;

  Future<void> _run() async {
    setState(() => _busy = true);
    try {
      await widget.onPressed();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => TextButton(onPressed: _busy ? null : _run, child: Text(widget.label));
}

class LinkButton extends ConsumerWidget {
  const LinkButton({super.key, required this.label, required this.url, this.icon = Icons.open_in_new_rounded});

  final String label;
  final String url;
  final IconData icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) => TextButton.icon(
        icon: Icon(icon),
        label: Text(label),
        onPressed: () async {
          // Server data: only web links are opened.
          final uri = Uri.tryParse(url);
          final opened = uri != null && uri.scheme.startsWith('http') && await ref.read(linkOpenerProvider)(uri);
          if (!opened && context.mounted) showMessage(context, 'Nggak bisa membuka tautan.');
        },
      );
}

/// "Buka rute" plus the travel time from where the user is.
class RouteActions extends ConsumerStatefulWidget {
  const RouteActions(this.place, {super.key});

  final Place place;

  @override
  ConsumerState<RouteActions> createState() => _RouteActionsState();
}

class _RouteActionsState extends ConsumerState<RouteActions> {
  String? _travel;

  Future<void> _estimate() async {
    final api = ref.read(apiClientProvider);
    try {
      final from = await ref.read(positionProvider)();
      final data = await api.get('/maps/route', query: {
        'from_lat': from.lat,
        'from_lng': from.lng,
        'to_lat': widget.place.lat,
        'to_lng': widget.place.lng,
      }) as Map<String, dynamic>;
      final route = data['route'] as Map<String, dynamic>;
      if (mounted) {
        setState(() => _travel = '${route['distance_km']} km, sekitar ${route['travel_time_minutes']} menit');
      }
    } on ApiException catch (e) {
      if (mounted) showError(context, mapsError(e));
    } catch (_) {
      if (mounted) showMessage(context, 'Lokasimu nggak bisa dibaca. Izinkan akses lokasi lalu coba lagi.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final place = widget.place;
    return Wrap(
      spacing: AppSpace.s,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (place.directionsUrl != null)
          LinkButton(label: 'Buka rute', url: place.directionsUrl!, icon: Icons.directions_rounded),
        if (place.lat != null && place.lng != null) BusyButton(label: 'Waktu tempuh', onPressed: _estimate),
        if (_travel != null) Text(_travel!),
      ],
    );
  }
}

class VisaCard extends StatelessWidget {
  const VisaCard(this.visa, {super.key, this.onTap});

  final Visa visa;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final title = switch (visa.status) {
      'visa_required' => 'Perlu visa',
      'visa_free' => 'Bebas visa',
      _ => 'Belum ada data visa',
    };
    final details = [
      ?visa.type,
      if (visa.maxStayDays != null) 'Maksimal tinggal ${visa.maxStayDays} hari',
    ];
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              for (final line in details) Text(line),
              if (visa.lastVerified != null) Text('Dicek ${formatDate(visa.lastVerified!)}'),
              if (visa.sourceUrl != null) LinkButton(label: 'Sumber resmi', url: visa.sourceUrl!),
              if (visa.disclaimer != null) Text(visa.disclaimer!, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

/// Scrolling list of a paginated endpoint with an optional [header] above it.
class PagedList extends ConsumerWidget {
  const PagedList({
    super.key,
    required this.url,
    required this.itemBuilder,
    required this.empty,
    this.header,
  });

  final String url;
  final Widget Function(Map<String, dynamic> item) itemBuilder;
  final EmptyState empty;
  final Widget? header;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListView(
        padding: const EdgeInsets.all(AppSpace.m),
        children: [
          ?header,
          const SizedBox(height: AppSpace.s),
          AsyncView(
            value: ref.watch(pagedProvider(url)),
            onRetry: () => ref.invalidate(pagedProvider(url)),
            builder: (page) => page.items.isEmpty
                ? empty
                : Column(
                    children: [
                      CardGrid(children: [for (final item in page.items) itemBuilder(item)]),
                      if (page.hasMore)
                        BusyButton(
                          key: ValueKey(page.page),
                          label: 'Muat lagi',
                          onPressed: () async {
                            try {
                              await ref.read(pagedProvider(url).notifier).loadMore();
                            } on ApiException catch (e) {
                              if (context.mounted) showError(context, e);
                            }
                          },
                        ),
                    ],
                  ),
          ),
        ],
      );
}

/// Search box that reports on submit.
class SearchField extends StatefulWidget {
  const SearchField({super.key, required this.hint, required this.onSubmitted, this.initial = ''});

  final String hint;
  final String initial;
  final ValueChanged<String> onSubmitted;

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => widget.onSubmitted(_controller.text.trim());

  @override
  Widget build(BuildContext context) => TextField(
        controller: _controller,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          hintText: widget.hint,
          suffixIcon: IconButton(tooltip: 'Cari', icon: const Icon(Icons.search_rounded), onPressed: _submit),
        ),
      );
}
