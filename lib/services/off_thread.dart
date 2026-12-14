import 'dart:convert';

import 'package:flutter/foundation.dart';

/// Runs heavy, self-contained work (reading a big response) on another isolate
/// so the screen keeps drawing frames while it happens.
abstract final class OffThread {
  /// Anything smaller than this is cheaper to read where it is than to hand to
  /// another isolate.
  static const int minBytes = 32 * 1024;

  /// Switched off in widget tests, whose fake clock cannot wait for an isolate.
  @visibleForTesting
  static bool enabled = true;

  /// Reads JSON [bytes] (UTF-8) into a value, on another isolate when large.
  static Future<Object?> decodeJson(Uint8List bytes) {
    if (!enabled || bytes.length < minBytes) return Future.value(_decode(bytes));
    return compute(_decode, bytes);
  }

  /// Reads JSON [text] into a value, on another isolate when large.
  static Future<Object?> decodeJsonString(String text) {
    if (!enabled || text.length < minBytes) return Future.value(jsonDecode(text));
    return compute(_decodeString, text);
  }

  static Object? _decode(Uint8List bytes) => jsonDecode(utf8.decode(bytes));

  static Object? _decodeString(String text) => jsonDecode(text);
}
