import 'package:flutter/foundation.dart';

class ChatAttachment {
  final String name;
  final String? path;
  final Uint8List? bytes;
  final int? sizeInBytes;

  ChatAttachment({required this.name, this.path, this.bytes, this.sizeInBytes});

  String get formattedSize {
    if (sizeInBytes == null) return '';
    if (sizeInBytes! < 1024) return '$sizeInBytes B';
    if (sizeInBytes! < 1024 * 1024) return '${(sizeInBytes! / 1024).toStringAsFixed(1)} KB';
    return '${(sizeInBytes! / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

class ChatMessage {
  final String text;
  final bool isUser;
  final bool isError;
  final ChatAttachment? attachment;
  final DateTime timestamp;

  ChatMessage({
    required this.text,
    required this.isUser,
    this.isError = false,
    this.attachment,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
}

class ChatSessionSummary {
  final String sessionId;
  final String title;
  final String startedAt;

  ChatSessionSummary({required this.sessionId, required this.title, required this.startedAt});
}
