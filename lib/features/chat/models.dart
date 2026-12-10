import '../auth/auth.dart';

String _text(Object? value) => value is String ? value : '';
Map<String, dynamic> _map(Object? value) => value is Map<String, dynamic> ? value : const {};
DateTime? _timeOrNull(Object? value) => value is String ? DateTime.tryParse(value) : null;
DateTime _time(Object? value) => _timeOrNull(value) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

class ChatMessage {
  ChatMessage({
    required this.id,
    required this.roomId,
    required this.senderId,
    required this.type,
    required this.content,
    required this.fileUrl,
    required this.metadata,
    required this.readAt,
    required this.createdAt,
    DateTime? fetchedAt,
  }) : fetchedAt = fetchedAt ?? DateTime.now();

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        id: _text(j['id']),
        roomId: _text(j['chat_room_id']),
        senderId: _text(j['sender_id']),
        type: _text(j['type']),
        content: _text(j['content']),
        fileUrl: _text(j['file_url']),
        metadata: _map(j['metadata']),
        readAt: _timeOrNull(j['read_at']),
        createdAt: _time(j['created_at']),
      );

  final String id;
  final String roomId;
  final String senderId;
  final String type;
  final String content;
  final String fileUrl;
  final Map<String, dynamic> metadata;
  final DateTime? readAt;
  final DateTime createdAt;

  /// When [fileUrl] was received; the signed URL expires.
  final DateTime fetchedAt;

  ChatMessage read(DateTime at) => ChatMessage(
        id: id,
        roomId: roomId,
        senderId: senderId,
        type: type,
        content: content,
        fileUrl: fileUrl,
        metadata: metadata,
        readAt: at,
        createdAt: createdAt,
        fetchedAt: fetchedAt,
      );

  String get preview => switch (type) {
        'text' => content,
        'image' => 'Gambar',
        'document' => 'Dokumen',
        'location' => 'Lokasi',
        'booking_reference' => 'Detail booking',
        _ => 'Pesan',
      };

  /// Newest first, the order of the history endpoint.
  static int newestFirst(ChatMessage a, ChatMessage b) {
    final byTime = b.createdAt.compareTo(a.createdAt);
    return byTime != 0 ? byTime : b.id.compareTo(a.id);
  }
}

class ChatRoom {
  const ChatRoom({
    required this.id,
    required this.type,
    required this.bookingId,
    required this.counterpartName,
    required this.photoUrl,
    required this.lastMessage,
    required this.unreadCount,
  });

  factory ChatRoom.fromJson(Map<String, dynamic> j) {
    final counterpart = _map(j['counterpart']);
    final last = j['last_message'];
    return ChatRoom(
      id: _text(j['id']),
      type: _text(j['type']),
      bookingId: _text(j['booking_id']),
      counterpartName: _text(counterpart['name']),
      photoUrl: _text(counterpart['profile_photo_url']),
      lastMessage: last is Map<String, dynamic> ? ChatMessage.fromJson(last) : null,
      unreadCount: (j['unread_count'] as num?)?.toInt() ?? 0,
    );
  }

  final String id;
  final String type;

  /// Empty when the room has no booking.
  final String bookingId;
  final String counterpartName;
  final String photoUrl;
  final ChatMessage? lastMessage;
  final int unreadCount;

  bool get isSupport => type.endsWith('_admin');

  String get title => isSupport
      ? 'Trevora Support'
      : counterpartName.isEmpty
          ? 'Chat'
          : counterpartName;
}

class AppNotification {
  const AppNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    required this.data,
    required this.isRead,
    required this.createdAt,
  });

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
        id: _text(j['id']),
        type: _text(j['type']),
        title: _text(j['title']),
        body: _text(j['body']),
        data: {
          if (j['data'] case final Map<dynamic, dynamic> data)
            for (final entry in data.entries)
              if (entry.value case final String value) '${entry.key}': value,
        },
        isRead: j['read_at'] != null,
        createdAt: _time(j['created_at']),
      );

  final String id;
  final String type;
  final String title;
  final String body;
  final Map<String, String> data;
  final bool isRead;
  final DateTime createdAt;
}

/// The page a tapped notification opens, or null when there is none.
String? notificationTarget(UserRole role, AppNotification n) {
  final guide = role == UserRole.tourGuide;
  final base = guide ? '/g' : '/t';
  String? id(String key) => (n.data[key] ?? '').isEmpty ? null : Uri.encodeComponent(n.data[key]!);

  if (id('chat_room_id') case final room?) return '$base/chats/$room';
  if (!guide && n.type == 'refund_update') return '/t/refunds';
  if (id('booking_id') case final booking?) return '$base/bookings/$booking';
  if (!guide) {
    if (id('document_id') case final document?) return '/t/documents/$document';
    if (id('trip_id') case final trip?) {
      return switch (n.type) {
        'document_reminder' => '/t/checklist/$trip',
        'visa_reminder' => '/t/visa',
        _ => '/t/trips/$trip',
      };
    }
  }
  // Travellers have no schedule page; their bookings show the new time.
  if (id('tour_schedule_id') case final schedule?) return guide ? '/g/schedules/$schedule' : '/t/bookings';
  // Account notices carry no data, so the title is the only hint.
  if (guide && n.type == 'account') return n.title.contains('pendapatan') ? '/g/earnings' : '/g/guide-profile';
  return null;
}
