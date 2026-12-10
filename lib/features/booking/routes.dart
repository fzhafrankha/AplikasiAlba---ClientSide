import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'book_screen.dart';
import 'cancel_screen.dart';
import 'detail_screen.dart';
import 'list_screens.dart';
import 'pay_screen.dart';
import 'refunds_screen.dart';

final guideBookingsRoute = GoRoute(path: '/g/bookings', builder: (_, _) => const GuideBookingsScreen());

GoRoute _page(String path, String param, Widget Function(String value) screen) =>
    GoRoute(path: path, builder: (_, state) => screen(state.pathParameters[param]!));

final bookingPages = <GoRoute>[
  _page('/t/book/:scheduleId', 'scheduleId', (id) => BookScreen(scheduleId: id)),
  GoRoute(path: '/t/bookings', builder: (_, _) => const TravellerBookingsScreen()),
  _page('/t/bookings/:id', 'id', (id) => TravellerBookingScreen(id: id)),
  _page('/t/bookings/:id/pay', 'id', (id) => PayScreen(bookingId: id)),
  _page('/t/bookings/:id/cancel', 'id', (id) => CancelScreen(bookingId: id)),
  _page('/t/bookings/:id/refund-account', 'id', (id) => RefundAccountScreen(bookingId: id)),
  GoRoute(path: '/t/refunds', builder: (_, _) => const RefundsScreen()),
  _page('/g/bookings/:id', 'id', (id) => GuideBookingScreen(id: id)),
];
