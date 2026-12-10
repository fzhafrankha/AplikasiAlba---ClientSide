import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/auth.dart';
import 'api.dart';
import 'config.dart';

/// Purposes accepted by `POST /uploads/presign`, with the limits the backend applies.
enum UploadPurpose {
  profilePhoto('profile_photo', AppConfig.maxPhotoBytes, imagesOnly: true),
  document('document', AppConfig.maxFileBytes),
  guideKyc('guide_kyc', AppConfig.maxFileBytes),
  chatAttachment('chat_attachment', AppConfig.maxFileBytes),
  paymentProof('payment_proof', AppConfig.maxFileBytes);

  const UploadPurpose(this.wire, this.maxBytes, {this.imagesOnly = false});

  final String wire;
  final int maxBytes;
  final bool imagesOnly;
}

const _imageTypes = {'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'webp': 'image/webp'};
const _fileTypes = {..._imageTypes, 'pdf': 'application/pdf'};

class PickedFile {
  const PickedFile({required this.name, required this.contentType, required this.bytes});
  final String name;
  final String contentType;
  final Uint8List bytes;
  bool get isImage => contentType.startsWith('image/');
}

/// Opens the system file dialog. Null when the user cancels.
Future<PickedFile?> pickFile(UploadPurpose purpose) async {
  final types = purpose.imagesOnly ? _imageTypes : _fileTypes;
  final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: types.keys.toList());
  if (file == null) return null;
  return PickedFile(
    name: file.name,
    contentType: types[file.extension?.toLowerCase().replaceFirst('.', '')] ?? 'application/octet-stream',
    bytes: await file.xFile.readAsBytes(),
  );
}

/// Presigns, then puts the bytes straight to storage. The returned key is what
/// the API endpoints take (`file_key` and friends).
class Uploader {
  Uploader(this._api, this._storage);
  final ApiClient _api;

  /// Must not carry the auth interceptor: the presigned URL is the credential.
  final Dio _storage;

  Future<String> upload(UploadPurpose purpose, PickedFile file) async {
    final types = purpose.imagesOnly ? _imageTypes : _fileTypes;
    if (!types.containsValue(file.contentType)) throw const ApiException('UNSUPPORTED_FILE_TYPE');
    if (file.bytes.length > purpose.maxBytes) throw const ApiException('FILE_TOO_LARGE');

    final data = await _api.post('/uploads/presign', body: {
      'purpose': purpose.wire,
      'content_type': file.contentType,
      'size_bytes': file.bytes.length,
    }) as Map<String, dynamic>;

    try {
      await _storage.put<void>(
        data['upload_url'] as String,
        data: file.bytes,
        options: Options(
          contentType: file.contentType,
          // Browsers set Content-Length themselves and refuse a manual one.
          headers: {if (!kIsWeb) Headers.contentLengthHeader: file.bytes.length},
        ),
      );
    } on DioException {
      throw const ApiException('UPLOAD_FAILED');
    }
    return data['file_key'] as String;
  }
}

final uploaderProvider = Provider<Uploader>(
  (ref) => Uploader(ref.watch(apiClientProvider), Dio(BaseOptions(sendTimeout: AppConfig.uploadTimeout))),
);
