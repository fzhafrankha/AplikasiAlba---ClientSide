import 'package:go_router/go_router.dart';

import 'checklist_screen.dart';
import 'detail_screen.dart';
import 'documents_screen.dart';
import 'passport_screen.dart';
import 'visa_screen.dart';

final documentPages = <GoRoute>[
  GoRoute(path: '/t/documents', builder: (_, _) => const DocumentsScreen()),
  GoRoute(path: '/t/documents/:id', builder: (_, state) => DocumentDetailScreen(id: state.pathParameters['id']!)),
  GoRoute(path: '/t/visa', builder: (_, _) => const VisaScreen()),
  GoRoute(path: '/t/passport', builder: (_, _) => const PassportScreen()),
  GoRoute(path: '/t/checklist/:tripId', builder: (_, state) => ChecklistScreen(tripId: state.pathParameters['tripId']!)),
];
