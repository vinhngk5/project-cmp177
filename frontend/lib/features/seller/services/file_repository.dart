import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';

/// Thông tin tệp ảnh sau khi tải lên máy chủ thành công.
class UploadedImage {
  const UploadedImage({
    required this.id,
    required this.fileName,
    required this.mimeType,
    required this.sizeBytes,
    required this.width,
    required this.height,
    this.status = 'TEMPORARY',
    this.createdAt,
  });

  final String id;
  final String fileName;
  final String mimeType;
  final int sizeBytes;
  final int width;
  final int height;
  final String status;
  final DateTime? createdAt;

  factory UploadedImage.fromJson(Map<String, dynamic> json) {
    final rawCreatedAt = json['created_at']?.toString().trim();
    return UploadedImage(
      id: (json['id'] ?? '').toString(),
      fileName: (json['file_name'] ?? '').toString(),
      mimeType: (json['mime_type'] ?? 'image/png').toString(),
      sizeBytes: _parseInt(json['size_bytes']),
      width: _parseInt(json['width']),
      height: _parseInt(json['height']),
      status: (json['status'] ?? 'TEMPORARY').toString(),
      createdAt: (rawCreatedAt != null && rawCreatedAt.isNotEmpty)
          ? DateTime.tryParse(rawCreatedAt)?.toUtc()
          : null,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'file_name': fileName,
    'mime_type': mimeType,
    'size_bytes': sizeBytes,
    'width': width,
    'height': height,
    'status': status,
    if (createdAt != null) 'created_at': createdAt!.toUtc().toIso8601String(),
  };
}

/// Lớp gọi API tải lên và xóa tệp ảnh tạm (hoạt động trên cả Web và di động).
class FileRepository {
  FileRepository({required this.apiClient});

  static const int maxProductImageBytes = 5 * 1024 * 1024;
  static const int maxAvatarImageBytes = 2 * 1024 * 1024;
  static const Set<String> allowedExtensions = <String>{
    'jpg',
    'jpeg',
    'png',
    'webp',
  };

  final ApiClient apiClient;

  /// Giới hạn dung lượng theo mục đích tải ảnh.
  static int maxBytesForPurpose(String purpose) {
    return purpose.trim().toLowerCase() == 'avatar'
        ? maxAvatarImageBytes
        : maxProductImageBytes;
  }

  /// Tải ảnh từ dữ liệu byte lên `POST /files/images`.
  Future<UploadedImage> uploadImageBytes({
    required Uint8List bytes,
    required String fileName,
    String purpose = 'product',
    String? mimeType,
    ProgressCallback? onSendProgress,
    CancelToken? cancelToken,
  }) async {
    final normalizedPurpose = purpose.trim().toLowerCase() == 'avatar'
        ? 'avatar'
        : 'product';
    final maxBytes = maxBytesForPurpose(normalizedPurpose);

    if (bytes.isEmpty) {
      throw const ApiException(
        statusCode: 422,
        code: 'FILE_INVALID',
        message: 'Tệp ảnh bị rỗng. Vui lòng chọn ảnh khác.',
      );
    }

    if (bytes.length > maxBytes) {
      final limitMb = maxBytes ~/ (1024 * 1024);
      final label = normalizedPurpose == 'avatar' ? 'Ảnh đại diện' : 'Ảnh tin đăng';
      throw ApiException(
        statusCode: 413,
        code: 'FILE_TOO_LARGE',
        message: '$label không được vượt quá $limitMb MB.',
      );
    }

    final resolvedMime = _resolveMimeType(fileName, mimeType);
    if (resolvedMime == null) {
      throw const ApiException(
        statusCode: 422,
        code: 'FILE_INVALID',
        message: 'Chỉ hỗ trợ ảnh định dạng JPG, PNG hoặc WebP.',
      );
    }

    final safeName = _sanitizeFileName(fileName, resolvedMime);
    final formData = FormData.fromMap(<String, dynamic>{
      'file': MultipartFile.fromBytes(
        bytes,
        filename: safeName,
        contentType: DioMediaType.parse(resolvedMime),
      ),
      'purpose': normalizedPurpose,
    });

    final response = await apiClient.uploadMultipart<UploadedImage>(
      '/files/images',
      formData: formData,
      onSendProgress: onSendProgress,
      cancelToken: cancelToken,
      fromJson: (json) {
        final map = json is Map
            ? Map<String, dynamic>.from(json)
            : <String, dynamic>{};
        return UploadedImage.fromJson(map);
      },
    );
    return response.data;
  }

  /// Đọc byte từ `XFile` rồi tải lên máy chủ (không phụ thuộc `dart:io`).
  Future<UploadedImage> uploadXFile(
    XFile file, {
    String purpose = 'product',
    ProgressCallback? onSendProgress,
    CancelToken? cancelToken,
  }) async {
    final bytes = await file.readAsBytes();
    final name = file.name.trim().isNotEmpty ? file.name.trim() : 'image.jpg';
    return uploadImageBytes(
      bytes: bytes,
      fileName: name,
      purpose: purpose,
      mimeType: file.mimeType,
      onSendProgress: onSendProgress,
      cancelToken: cancelToken,
    );
  }

  /// Xóa tệp ảnh tạm chưa gắn vào tin đăng hoặc hồ sơ.
  Future<bool> deleteTemporaryFile(String fileId) async {
    final response = await apiClient.delete<bool>(
      '/files/$fileId',
      fromJson: (json) {
        if (json is Map) {
          return json['deleted'] == true;
        }
        return true;
      },
    );
    return response.data;
  }

  static String? _resolveMimeType(String fileName, String? providedMime) {
    final normalizedMime = providedMime?.trim().toLowerCase();
    if (normalizedMime != null && normalizedMime.isNotEmpty) {
      if (normalizedMime == 'image/jpeg' ||
          normalizedMime == 'image/jpg' ||
          normalizedMime == 'image/pjpeg') {
        return 'image/jpeg';
      }
      if (normalizedMime == 'image/png') return 'image/png';
      if (normalizedMime == 'image/webp') return 'image/webp';
    }

    final dotIndex = fileName.lastIndexOf('.');
    if (dotIndex != -1 && dotIndex < fileName.length - 1) {
      final ext = fileName.substring(dotIndex + 1).toLowerCase();
      switch (ext) {
        case 'jpg':
        case 'jpeg':
          return 'image/jpeg';
        case 'png':
          return 'image/png';
        case 'webp':
          return 'image/webp';
      }
    }
    return null;
  }

  static String _sanitizeFileName(String rawName, String mimeType) {
    final trimmed = rawName.trim();
    final slashIndex = trimmed.lastIndexOf(RegExp(r'[\\/]'));
    final base = slashIndex >= 0 ? trimmed.substring(slashIndex + 1) : trimmed;
    final ext = switch (mimeType) {
      'image/png' => 'png',
      'image/webp' => 'webp',
      _ => 'jpg',
    };
    if (base.isEmpty) {
      return 'image.$ext';
    }
    if (!base.contains('.')) {
      return '$base.$ext';
    }
    return base;
  }
}

/// Tạo ảnh PNG hợp lệ kích thước nhỏ hoàn toàn trong bộ nhớ phục vụ chế độ trình diễn.
Uint8List generateDemoSamplePngBytes({
  int variantIndex = 0,
  int width = 96,
  int height = 72,
}) {
  const palettes = <List<List<int>>>[
    <List<int>>[
      <int>[8, 121, 107],
      <int>[227, 244, 241],
    ],
    <List<int>>[
      <int>[255, 176, 32],
      <int>[255, 244, 229],
    ],
    <List<int>>[
      <int>[23, 92, 211],
      <int>[239, 248, 255],
    ],
    <List<int>>[
      <int>[6, 118, 71],
      <int>[231, 246, 236],
    ],
    <List<int>>[
      <int>[194, 65, 12],
      <int>[255, 237, 213],
    ],
  ];

  final palette = palettes[variantIndex.abs() % palettes.length];
  final primary = palette[0];
  final light = palette[1];

  // Dữ liệu ảnh RGB thô kèm byte filter = 0 đầu mỗi dòng.
  final rowLength = 1 + width * 3;
  final raw = Uint8List(rowLength * height);
  final cx = width / 2;
  final cy = height / 2;
  final badgeRadius = (height < width ? height : width) * 0.24;

  for (var y = 0; y < height; y++) {
    final rowOffset = y * rowLength;
    raw[rowOffset] = 0;
    final tY = height > 1 ? y / (height - 1) : 0.0;
    for (var x = 0; x < width; x++) {
      final tX = width > 1 ? x / (width - 1) : 0.0;
      final t = (tX * 0.55 + tY * 0.45).clamp(0.0, 1.0);
      final dx = x - cx;
      final dy = y - cy;
      final insideBadge = (dx * dx + dy * dy) <= (badgeRadius * badgeRadius);

      int r;
      int g;
      int b;
      if (insideBadge) {
        r = 255;
        g = 255;
        b = 255;
      } else {
        r = (primary[0] * (1 - t * 0.55) + light[0] * (t * 0.55)).round();
        g = (primary[1] * (1 - t * 0.55) + light[1] * (t * 0.55)).round();
        b = (primary[2] * (1 - t * 0.55) + light[2] * (t * 0.55)).round();
      }

      final px = rowOffset + 1 + x * 3;
      raw[px] = r.clamp(0, 255);
      raw[px + 1] = g.clamp(0, 255);
      raw[px + 2] = b.clamp(0, 255);
    }
  }

  final ihdr = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8) // bit depth
    ..setUint8(9, 2) // color type RGB
    ..setUint8(10, 0) // compression
    ..setUint8(11, 0) // filter
    ..setUint8(12, 0); // interlace

  final zlibData = _wrapZlibStored(raw);

  final out = BytesBuilder(copy: false)
    // PNG signature
    ..add(const <int>[137, 80, 78, 71, 13, 10, 26, 10])
    ..add(_buildPngChunk('IHDR', ihdr.buffer.asUint8List()))
    ..add(_buildPngChunk('IDAT', zlibData))
    ..add(_buildPngChunk('IEND', Uint8List(0)));

  return out.toBytes();
}

Uint8List _wrapZlibStored(Uint8List data) {
  final out = BytesBuilder(copy: false)
    // Zlib header (CM=8, CINFO=7, FCHECK hợp lệ, no dict)
    ..add(const <int>[0x78, 0x01]);

  var offset = 0;
  const maxBlock = 65535;
  while (true) {
    final remaining = data.length - offset;
    final len = remaining > maxBlock ? maxBlock : remaining;
    final isFinal = offset + len >= data.length;
    final nlen = (~len) & 0xFFFF;

    out
      ..addByte(isFinal ? 0x01 : 0x00)
      ..addByte(len & 0xFF)
      ..addByte((len >> 8) & 0xFF)
      ..addByte(nlen & 0xFF)
      ..addByte((nlen >> 8) & 0xFF);
    if (len > 0) {
      out.add(Uint8List.sublistView(data, offset, offset + len));
    }
    offset += len;
    if (isFinal) break;
  }

  final adler = _adler32(data);
  out
    ..addByte((adler >> 24) & 0xFF)
    ..addByte((adler >> 16) & 0xFF)
    ..addByte((adler >> 8) & 0xFF)
    ..addByte(adler & 0xFF);

  return out.toBytes();
}

Uint8List _buildPngChunk(String type, Uint8List data) {
  final typeBytes = Uint8List.fromList(type.codeUnits);
  final lenData = ByteData(4)..setUint32(0, data.length);
  final crcInput = Uint8List(typeBytes.length + data.length)
    ..setRange(0, typeBytes.length, typeBytes)
    ..setRange(typeBytes.length, typeBytes.length + data.length, data);
  final crc = ByteData(4)..setUint32(0, _crc32(crcInput));

  return (BytesBuilder(copy: false)
        ..add(lenData.buffer.asUint8List())
        ..add(typeBytes)
        ..add(data)
        ..add(crc.buffer.asUint8List()))
      .toBytes();
}

int _adler32(Uint8List data) {
  const mod = 65521;
  var a = 1;
  var b = 0;
  for (final byte in data) {
    a = (a + byte) % mod;
    b = (b + a) % mod;
  }
  return (b << 16) | a;
}

final List<int> _crc32Table = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
  }
  return c;
});

int _crc32(Uint8List data) {
  var c = 0xFFFFFFFF;
  for (final byte in data) {
    c = _crc32Table[(c ^ byte) & 0xFF] ^ (c >>> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

int _parseInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.round();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}
