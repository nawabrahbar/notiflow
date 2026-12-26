import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Portable encoding, not encryption: anyone with the file can decode it.
class BackupCodec {
  const BackupCodec._();

  static const marker = 'NOTIFLOW2:';
  static const maxFileBytes = 5 * 1024 * 1024;
  static const maxDecodedBytes = 20 * 1024 * 1024;

  static String encode(Map<String, dynamic> payload) {
    final json = utf8.encode(jsonEncode(payload));
    if (json.length > maxDecodedBytes) {
      throw const FormatException('Backup data is too large.');
    }
    final result = '$marker${base64Encode(gzip.encode(json))}';
    if (utf8.encode(result).length > maxFileBytes) {
      throw const FormatException('Backup file is too large.');
    }
    return result;
  }

  static Future<Map<String, dynamic>> decode(String content) async {
    if (utf8.encode(content).length > maxFileBytes) {
      throw const FormatException('Backup file is too large.');
    }
    final text = content.trim().replaceFirst(RegExp(r'^\uFEFF'), '');
    String json;
    if (text.startsWith(marker)) {
      final compressed = base64Decode(text.substring(marker.length));
      final bytes = BytesBuilder(copy: false);
      var length = 0;
      final chunks = <List<int>>[
        for (var offset = 0; offset < compressed.length; offset += 1024)
          compressed.sublist(
            offset,
            offset + 1024 < compressed.length
                ? offset + 1024
                : compressed.length,
          ),
      ];
      await for (final chunk in Stream<List<int>>.fromIterable(
        chunks,
      ).transform(gzip.decoder)) {
        length += chunk.length;
        if (length > maxDecodedBytes) {
          throw const FormatException('Backup data is too large.');
        }
        bytes.add(chunk);
      }
      json = utf8.decode(bytes.takeBytes());
    } else {
      throw const FormatException(
        'Unsupported backup format. Import an encoded .notiflow backup. '
        'Plain JSON backups are no longer supported.',
      );
    }
    final decoded = jsonDecode(json);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Backup must contain an object.');
    }
    return decoded;
  }
}
