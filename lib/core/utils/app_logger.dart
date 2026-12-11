import 'package:flutter/foundation.dart';

/// Logs diagnostic messages only in debug mode.
/// Stripped in release builds to prevent leaking sensitive metadata to system logs.
void appLog(Object? message) {
  if (kDebugMode) {
    debugPrint(message?.toString());
  }
}

