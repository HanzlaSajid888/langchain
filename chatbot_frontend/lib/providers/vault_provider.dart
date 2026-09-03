import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class VaultRecord {
  final String id;
  final String type; // 'AI Study Chat', 'Case Briefs', 'Moot Court'
  final DateTime date;
  final String title;
  final String subtitle;
  final String snippet;
  final List<String> tags;
  final String content; // full parsed JSON or text content

  VaultRecord({
    required this.id,
    required this.type,
    required this.date,
    required this.title,
    required this.subtitle,
    required this.snippet,
    required this.tags,
    required this.content,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'date': date.toIso8601String(),
        'title': title,
        'subtitle': subtitle,
        'snippet': snippet,
        'tags': tags,
        'content': content,
      };

  factory VaultRecord.fromJson(Map<String, dynamic> json) {
    return VaultRecord(
      id: json['id'],
      type: json['type'],
      date: DateTime.parse(json['date']),
      title: json['title'],
      subtitle: json['subtitle'],
      snippet: json['snippet'],
      tags: List<String>.from(json['tags'] ?? []),
      content: json['content'],
    );
  }
}

class VaultProvider extends ChangeNotifier {
  List<VaultRecord> _records = [];
  bool _isLoaded = false;
  final String baseUrl = 'http://127.0.0.1:8005';

  List<VaultRecord> get records => _records;
  bool get isLoaded => _isLoaded;

  VaultProvider() {
    _loadFromBackend();
  }

  Future<void> _loadFromBackend() async {
    try {
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final response = await http.get(
        Uri.parse('$baseUrl/vault?t=$timestamp'),
        headers: {
          'Cache-Control': 'no-cache, no-store, must-revalidate',
          'Pragma': 'no-cache',
          'Expires': '0',
        },
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final List<dynamic> recordsData = data['records'];
        _records = recordsData.map((e) => VaultRecord.fromJson(e)).toList();
        // Backend already sorts them, but just in case
        _records.sort((a, b) => b.date.compareTo(a.date));
      }
    } catch (e) {
      debugPrint('Error loading vault from backend: $e');
    }
    _isLoaded = true;
    notifyListeners();
  }

  Future<void> saveRecord(VaultRecord record) async {
    // Optimistic UI update
    final index = _records.indexWhere((r) => r.id == record.id);
    if (index != -1) {
      _records[index] = record;
    } else {
      _records.insert(0, record);
    }
    notifyListeners();

    // Save to backend
    try {
      await http.post(
        Uri.parse('$baseUrl/vault'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(record.toJson()),
      );
    } catch (e) {
      debugPrint('Error saving record to backend: $e');
    }
  }

  Future<void> deleteRecord(String id) async {
    // Optimistic UI update
    _records.removeWhere((r) => r.id == id);
    notifyListeners();

    // Delete from backend
    try {
      await http.delete(Uri.parse('$baseUrl/vault/$id'));
    } catch (e) {
      debugPrint('Error deleting record from backend: $e');
    }
  }
}
