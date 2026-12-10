/// Tunables of chat and notifications.
abstract final class ChatConfig {
  static const roomPageSize = 20;
  static const historyPageSize = 30;
  static const notificationPageSize = 20;
  static const bookingPickerSize = 20;
  static const maxTextLength = 4000;
  static const ackTimeout = Duration(seconds: 10);

  /// Refetch this often while there is no live socket.
  static const offlinePoll = Duration(seconds: 15);
  static const typingThrottle = Duration(seconds: 3);
  static const typingTimeout = Duration(seconds: 5);

  /// The server signs attachment URLs for 10 minutes.
  static const fileUrlLifetime = Duration(minutes: 8);
  static const locationTimeout = Duration(seconds: 15);
  static const mapsSearchUrl = 'https://www.google.com/maps/search/?api=1&query=';
  static const bubbleMaxWidth = 420.0;
  static const imageHeight = 200.0;
}
