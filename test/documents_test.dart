import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trevora/core/upload.dart';
import 'package:trevora/features/account/shared.dart';
import 'package:trevora/features/documents/checklist_screen.dart';
import 'package:trevora/features/documents/detail_screen.dart';
import 'package:trevora/features/documents/documents_screen.dart';
import 'package:trevora/features/documents/passport_screen.dart';
import 'package:trevora/features/documents/visa_screen.dart';

import 'account_test.dart' show countries, me;
import 'support.dart';

Map<String, Object?> doc([Map<String, Object?> more = const {}]) => {
      'id': 'd1',
      'trip_id': null,
      'type': 'passport',
      'content_type': 'image/jpeg',
      'status': 'uploaded',
      'verified_by': null,
      'verified_at': null,
      'rejection_reason': null,
      'ocr_extracted_data': null,
      'ocr_confidence': null,
      'file_url': 'https://files.trevora.test/d1?sig=x',
      'created_at': '2026-12-01T10:00:00Z',
      ...more,
    };

void main() {
  late List<String> calls;
  late List<Object?> bodies;
  late List<Uri> opened;

  setUp(() {
    calls = [];
    bodies = [];
    opened = [];
  });

  Future<void> pump(
    WidgetTester tester,
    Widget screen,
    ResponseBody? Function(RequestOptions) handler, {
    Size size = const Size(400, 900),
    PickedFile? picked,
  }) {
    ResponseBody answer(RequestOptions o) {
      calls.add('${o.method} ${o.path}');
      bodies.add(o.data);
      final custom = handler(o);
      if (custom != null) return custom;
      if (o.path == '/countries') return ok(countries);
      if (o.path == '/me') return ok(me());
      return ok({});
    }

    return pumpScreen(tester, screen, handler: answer, size: size, overrides: [
      openUrlProvider.overrideWithValue((uri) async {
        opened.add(uri);
        return true;
      }),
      pickFileProvider.overrideWithValue((_) async => picked),
      uploaderProvider.overrideWithValue(Uploader(
          fakeApi((_) => ok({'upload_url': 'https://s3.trevora.test/put', 'file_key': 'private/documents/u/1.jpg'})),
          Dio()..httpClientAdapter = FakeAdapter((_) => ok(null)))),
    ]);
  }

  Future<void> press(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String fieldLabel, String option) async {
    await press(tester, find.text(fieldLabel));
    await press(tester, find.text(option).last);
  }

  final photo = PickedFile(name: 'p.jpg', contentType: 'image/jpeg', bytes: Uint8List.fromList([1, 2, 3]));

  testWidgets('list tells self confirmation apart from admin verification', (tester) async {
    await pump(tester, const DocumentsScreen(), (o) {
      if (o.path != '/documents') return null;
      return ok([
        doc({'status': 'verified', 'verified_by': 'traveller'}),
        doc({'id': 'd2', 'type': 'visa', 'status': 'verified', 'verified_by': 'admin'}),
        doc({'id': 'd3', 'type': 'something_new', 'status': 'rejected', 'rejection_reason': 'Foto buram sekali ' * 8}),
      ]);
    });
    expect(find.textContaining('Dikonfirmasi sendiri'), findsOneWidget);
    expect(find.textContaining('Diverifikasi admin'), findsOneWidget);
    expect(find.textContaining('Foto buram'), findsOneWidget);
  });

  testWidgets('empty list, then error with retry', (tester) async {
    await pump(tester, const DocumentsScreen(), (o) => o.path == '/documents' ? ok([]) : null);
    expect(find.text('Belum ada dokumen'), findsOneWidget);
  });

  testWidgets('list error shows retry', (tester) async {
    await pump(tester, const DocumentsScreen(), (o) => o.path == '/documents' ? apiFail('BAD_RESPONSE', 500) : null);
    expect(find.text('Coba lagi'), findsOneWidget);
  });

  testWidgets('upload sends the file key with the chosen type', (tester) async {
    await pump(tester, const DocumentsScreen(), (o) => o.path == '/documents' ? ok(o.method == 'GET' ? [] : doc()) : null,
        picked: photo);
    await press(tester, find.text('Unggah dokumen'));
    await press(tester, find.text('Paspor'));
    expect(bodies[calls.indexOf('POST /documents')], {'type': 'passport', 'file_key': 'private/documents/u/1.jpg'});
  });

  testWidgets('OCR results are masked and carry the disclaimer', (tester) async {
    await pump(tester, const DocumentDetailScreen(id: 'd1'), (o) {
      if (o.path == '/documents/d1/analyze') {
        return ok({
          'document': doc(),
          'ocr_extracted_data': {
            'full_name': 'SITI AMINAH',
            'document_number': 'A1234567',
            'passport_number': 'A1234567',
            'expiration_date': '2028-08-12',
            'notes': 'nomor A1234567',
          },
          'ocr_confidence': 0.94,
          'type_matches': false,
          'suggested_profile_update': {'passport_number': 'A1234567', 'expiration_date': '2028-08-12', 'nationality': 'IDN'},
          'disclaimer': 'Hanya bantuan administratif.',
        });
      }
      return o.path == '/documents/d1' ? ok(doc()) : null;
    });
    await press(tester, find.text('Baca otomatis (OCR)'));
    expect(find.textContaining('A1234567'), findsNothing);
    expect(find.textContaining('*****567'), findsWidgets);
    expect(find.text('Hanya bantuan administratif.'), findsOneWidget);
    expect(find.textContaining('tidak cocok'), findsOneWidget);

    await press(tester, find.text('Pakai untuk profil paspor'));
    await press(tester, find.text('Simpan ke profil'));
    expect(bodies[calls.indexOf('PATCH /me/traveller-profile')],
        {'passport_number': 'A1234567', 'passport_expiration_date': '2028-08-12', 'passport_country_id': 'c-id'});
  });

  testWidgets('stored OCR data is masked and a PDF has no OCR button', (tester) async {
    await pump(tester, const DocumentDetailScreen(id: 'd1'), (o) {
      if (o.path != '/documents/d1') return null;
      return ok(doc({
        'content_type': 'application/pdf',
        'ocr_extracted_data': {'document_number': 'B7654321'},
        'ocr_confidence': '0.5',
        'disclaimer': 'Hanya bantuan administratif.',
      }));
    });
    expect(find.text('Baca otomatis (OCR)'), findsNothing);
    expect(find.textContaining('B7654321'), findsNothing);
    expect(find.textContaining('*****321'), findsOneWidget);
    expect(find.text('Hanya bantuan administratif.'), findsOneWidget);
    await press(tester, find.text('Lihat file'));
    expect(opened, [Uri.parse('https://files.trevora.test/d1?sig=x')]);
  });

  testWidgets('a rejected document cannot be confirmed', (tester) async {
    await pump(tester, const DocumentDetailScreen(id: 'd1'),
        (o) => o.path == '/documents/d1' ? ok(doc({'status': 'rejected', 'rejection_reason': 'Buram'})) : null);
    expect(find.text('Konfirmasi data sudah benar'), findsNothing);
    expect(find.textContaining('Buram'), findsOneWidget);
  });

  testWidgets('confirm sends confirmed, delete asks first', (tester) async {
    await pump(tester, const DocumentDetailScreen(id: 'd1'), (o) => o.path == '/documents/d1' ? ok(doc()) : null);
    await press(tester, find.text('Konfirmasi data sudah benar'));
    await press(tester, find.text('Ya, sudah benar'));
    expect(bodies[calls.indexOf('PATCH /documents/d1')], {'confirmed': true});

    await press(tester, find.text('Hapus dokumen'));
    await press(tester, find.text('Batal'));
    expect(calls, isNot(contains('DELETE /documents/d1')));
    await press(tester, find.text('Hapus dokumen'));
    await press(tester, find.text('Hapus'));
    expect(calls, contains('DELETE /documents/d1'));
  });

  testWidgets('checklist counts and labels a self confirmed item', (tester) async {
    await pump(tester, const ChecklistScreen(tripId: 't1'), (o) {
      if (o.path == '/documents') return ok([doc({'status': 'verified', 'verified_by': 'traveller'})]);
      if (o.path != '/trips/t1/documents/checklist') return null;
      return ok({
        'items': [
          {'type': 'passport', 'complete': true, 'status': 'verified', 'document_id': 'd1'},
          {'type': 'travel_insurance', 'complete': false, 'status': 'missing', 'document_id': null},
        ],
        'completed_count': 1,
        'total_count': 2,
        'source': 'default_checklist',
        'visa_required': null,
      });
    }, picked: photo);
    expect(find.text('1/2 lengkap'), findsOneWidget);
    expect(find.textContaining('Dikonfirmasi sendiri'), findsOneWidget);
    expect(find.textContaining('Daftar umum'), findsOneWidget);
    await press(tester, find.text('Unggah'));
    expect(bodies[calls.indexOf('POST /documents')],
        {'type': 'travel_insurance', 'file_key': 'private/documents/u/1.jpg', 'trip_id': 't1'});
  });

  testWidgets('visa without data says so, without guessing', (tester) async {
    await pump(tester, const VisaScreen(), (o) {
      if (o.path == '/visa-requirements') return apiFail('VISA_INFO_NOT_AVAILABLE', 404);
      if (o.path == '/documents/check-requirements') {
        return ok({'required': ['passport'], 'source': 'default_checklist', 'visa_required': null});
      }
      return null;
    });
    await choose(tester, 'Negara tujuan', '🇯🇵 Jepang');
    await choose(tester, 'Kewarganegaraan', '🇮🇩 Indonesia');
    await press(tester, find.text('Cek persyaratan'));
    expect(find.textContaining('Belum ada data'), findsOneWidget);
    expect(find.textContaining('Daftar umum'), findsOneWidget);
  });

  testWidgets('visa data shows source, check date and disclaimer', (tester) async {
    await pump(tester, const VisaScreen(), (o) {
      if (o.path == '/me') return ok(me({'country_of_origin_id': 'c-id'}));
      if (o.path == '/visa-requirements') {
        return ok({
          'visa_required': true,
          'visa_type': 'Tourist Visa',
          'max_stay_days': null,
          'application_process': null,
          'fees': 'IDR 500,000',
          'min_passport_validity_months': 6,
          'official_source_url': 'https://www.mofa.go.jp/visa',
          'last_verified_at': '2026-09-01',
          'disclaimer': 'Dapat berubah sewaktu-waktu.',
        });
      }
      if (o.path == '/documents/check-requirements') {
        return ok({'required': ['passport', 'visa'], 'source': 'official_visa_data', 'visa_required': true});
      }
      return null;
    }, size: const Size(1200, 900));
    await choose(tester, 'Negara tujuan', '🇯🇵 Jepang');
    await press(tester, find.text('Cek persyaratan'));
    expect(find.text('Perlu visa'), findsOneWidget);
    expect(find.textContaining('1 Sep 2026'), findsOneWidget);
    expect(find.text('Dapat berubah sewaktu-waktu.'), findsOneWidget);
    await press(tester, find.text('Buka sumber resmi'));
    expect(opened, [Uri.parse('https://www.mofa.go.jp/visa')]);
    await choose(tester, '🇯🇵 Jepang', '🇮🇩 Indonesia');
    expect(find.text('Perlu visa'), findsNothing);
  });

  testWidgets('passport shows only the masked number and clears the input after saving', (tester) async {
    await pump(tester, const PassportScreen(), (o) {
      if (o.path != '/me/passport-status') return null;
      return ok({
        'has_passport': true,
        'status': 'expiring_soon',
        'passport_number_masked': '*****567',
        'expiration_date': '2027-02-01',
        'days_until_expiry': 53,
        'validity_check': null,
        'missing_fields': ['passport_country_id'],
        'disclaimer': 'Cek ke imigrasi.',
      });
    });
    expect(find.textContaining('*****567'), findsOneWidget);
    expect(find.text('Segera kedaluwarsa'), findsOneWidget);
    final number = find.widgetWithText(TextFormField, 'Nomor paspor baru');
    await tester.enterText(number, 'X!');
    await press(tester, find.text('Simpan paspor'));
    expect(calls, isNot(contains('PATCH /me/traveller-profile')));
    await tester.enterText(number, 'a1234567');
    await press(tester, find.text('Simpan paspor'));
    expect(bodies[calls.indexOf('PATCH /me/traveller-profile')], {'passport_number': 'A1234567'});
    expect(find.text('a1234567'), findsNothing);
    expect(find.text('A1234567'), findsNothing);
  });

  testWidgets('an expired passport counts days since, not negative days left', (tester) async {
    await pump(tester, const PassportScreen(), (o) {
      if (o.path != '/me/passport-status') return null;
      return ok({'has_passport': true, 'status': 'expired', 'expiration_date': '2026-11-01',
        'days_until_expiry': -39, 'missing_fields': <String>[]});
    });
    expect(find.textContaining('sudah lewat 39 hari'), findsOneWidget);
    expect(find.textContaining('-39'), findsNothing);
  });

  testWidgets('passport with nothing filled renders', (tester) async {
    await pump(tester, const PassportScreen(), (o) {
      if (o.path != '/me/passport-status') return null;
      return ok({'has_passport': false, 'status': 'missing', 'expiration_date': null, 'days_until_expiry': null,
        'validity_check': null, 'missing_fields': ['passport_number'], 'disclaimer': 'Cek ke imigrasi.'});
    });
    expect(find.text('Belum lengkap'), findsOneWidget);
  });
}
