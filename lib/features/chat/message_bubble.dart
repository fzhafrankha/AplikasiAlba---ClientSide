import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'config.dart';
import 'conversation.dart';
import 'data.dart';
import 'models.dart';

class _Bubble extends StatelessWidget {
  const _Bubble({required this.mine, required this.child});

  final bool mine;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: ChatConfig.bubbleMaxWidth),
        child: Padding(
          // The wider margin on one side shows who sent it, besides the colour.
          padding: EdgeInsets.fromLTRB(mine ? AppSpace.xl : 0, 0, mine ? 0 : AppSpace.xl, AppSpace.s),
          child: Material(
            color: mine ? scheme.primaryContainer : scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(AppRadius.field),
            child: Padding(padding: const EdgeInsets.all(AppSpace.m), child: child),
          ),
        ),
      ),
    );
  }
}

class MessageBubble extends ConsumerWidget {
  const MessageBubble({super.key, required this.message, required this.mine, required this.sender, required this.base});

  final ChatMessage message;
  final bool mine;

  /// Shown above the message; empty in one-to-one rooms.
  final String sender;

  /// `/t` or `/g`.
  final String base;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final time = formatDateTime(message.createdAt.toLocal());
    return _Bubble(
      mine: mine,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (sender.isNotEmpty) Text(sender, style: theme.textTheme.labelLarge),
          _content(context, ref),
          Text(
            mine && message.readAt != null ? '$time · Dibaca' : time,
            style: theme.textTheme.labelSmall,
          ),
        ],
      ),
    );
  }

  Widget _content(BuildContext context, WidgetRef ref) => switch (message.type) {
        'text' => Text(message.content),
        'image' => _image(context, ref),
        'document' => TextButton.icon(
            onPressed: () => _openFile(context, ref),
            icon: const Icon(Icons.description_rounded),
            label: const Text('Dokumen'),
          ),
        'location' => _location(context),
        'booking_reference' => _BookingCard(id: '${message.metadata['booking_id'] ?? ''}', base: base),
        _ => const Text('Pesan ini belum bisa ditampilkan.'),
      };

  Widget _image(BuildContext context, WidgetRef ref) => Semantics(
        label: 'Gambar, ketuk untuk membuka',
        button: true,
        child: InkWell(
          onTap: () => _openFile(context, ref),
          child: Image.network(
            message.fileUrl,
            height: ChatConfig.imageHeight,
            width: ChatConfig.bubbleMaxWidth,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
            errorBuilder: (_, _, _) => TextButton.icon(
              onPressed: () => _run(
                context,
                () => ref.read(conversationProvider(message.roomId).notifier).freshFileUrl(message, force: true),
              ),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Muat ulang gambar'),
            ),
          ),
        ),
      );

  Widget _location(BuildContext context) {
    final lat = message.metadata['lat'];
    final lng = message.metadata['lng'];
    final label = '${message.metadata['label'] ?? ''}';
    final known = lat is num && lng is num;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label.isNotEmpty ? label : 'Lokasi'),
        if (known)
          TextButton.icon(
            onPressed: () => _run(context, () => _launch('${ChatConfig.mapsSearchUrl}$lat,$lng')),
            icon: const Icon(Icons.map_rounded),
            label: const Text('Buka peta'),
          ),
      ],
    );
  }

  Future<void> _openFile(BuildContext context, WidgetRef ref) => _run(context, () async {
        final controller = ref.read(conversationProvider(message.roomId).notifier);
        return _launch(await controller.freshFileUrl(message));
      });

  Future<bool> _launch(String url) async {
    final uri = Uri.tryParse(url);
    // Only web links: the URL comes from the network.
    return uri != null && (uri.isScheme('https') || uri.isScheme('http')) && await launchUrl(uri);
  }

  Future<void> _run(BuildContext context, Future<Object?> Function() action) async {
    try {
      await action();
    } on Exception catch (e) {
      if (context.mounted) showError(context, e);
    }
  }
}

class _BookingCard extends ConsumerWidget {
  const _BookingCard({required this.id, required this.base});

  final String id;
  final String base;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final booking = id.isEmpty ? null : ref.watch(bookingBriefProvider(id)).value;
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: const Icon(Icons.confirmation_number_rounded),
        title: Text(booking?.title ?? 'Detail booking'),
        subtitle: booking == null
            ? null
            : Text([if (booking.date case final date?) formatDate(date), booking.statusLabel].join(' · ')),
        onTap: id.isEmpty ? null : () => context.push('$base/bookings/${Uri.encodeComponent(id)}'),
      ),
    );
  }
}

class PendingBubble extends StatelessWidget {
  const PendingBubble({super.key, required this.message, required this.onRetry});

  final OutgoingMessage message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = switch (message.type) {
      'text' => message.content,
      'image' => 'Gambar',
      'document' => 'Dokumen',
      'location' => 'Lokasi',
      _ => 'Detail booking',
    };
    return _Bubble(
      mine: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label),
          Text(message.failed ? 'Gagal terkirim' : 'Mengirim…', style: theme.textTheme.labelSmall),
          if (message.error case final error?) ...[
            Text(error, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
            TextButton(onPressed: onRetry, child: const Text('Kirim ulang')),
          ],
        ],
      ),
    );
  }
}
