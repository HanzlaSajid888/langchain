import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:google_fonts/google_fonts.dart';

import 'providers/vault_provider.dart';
import 'widgets/app_layout.dart';
import 'theme/app_theme.dart';
import 'models/chat_models.dart';

class ChatScreen extends StatefulWidget {
  final VaultRecord? initialRecord;
  const ChatScreen({super.key, this.initialRecord});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  static const String _baseUrl = 'http://127.0.0.1:8005';

  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final List<ChatMessage> _messages = [];
  bool _isLoading = false;
  String _activeSessionId = '';
  String _activeTitle = 'New Study Session';

  @override
  void initState() {
    super.initState();
    if (widget.initialRecord != null) {
      _activeSessionId = widget.initialRecord!.id;
      _activeTitle = widget.initialRecord!.title;
      try {
        final List<dynamic> loadedMsgs = jsonDecode(widget.initialRecord!.content);
        _messages.addAll(loadedMsgs.map((m) => ChatMessage(
          text: m['text'],
          isUser: m['isUser'],
          isError: m['isError'] ?? false,
          timestamp: DateTime.parse(m['timestamp']),
        )));
      } catch (e) {
        debugPrint('Failed to parse previous chat content: $e');
      }
    } else {
      _activeSessionId = 'sess-${DateTime.now().millisecondsSinceEpoch}';
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _pickDocument() async {
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'doc', 'docx', 'txt'],
      );

      if (result != null) {
        PlatformFile file = result.files.first;
        final attachment = ChatAttachment(
          name: file.name,
          sizeInBytes: file.size,
          path: kIsWeb ? null : file.path,
          bytes: file.bytes,
        );

        setState(() {
          _messages.add(ChatMessage(
            text: 'I have attached a document for you to review.',
            isUser: true,
            attachment: attachment,
          ));
          _isLoading = true;
        });
        _scrollToBottom();

        var request = http.MultipartRequest('POST', Uri.parse('$_baseUrl/upload'));
        
        if (kIsWeb) {
          if (file.bytes != null) {
            request.files.add(http.MultipartFile.fromBytes('file', file.bytes!, filename: file.name));
          }
        } else {
          if (file.path != null) {
            request.files.add(await http.MultipartFile.fromPath('file', file.path!));
          }
        }

        final streamedResponse = await request.send();
        final response = await http.Response.fromStream(streamedResponse);

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          setState(() {
            _messages.add(ChatMessage(text: data['message'] ?? 'Document uploaded.', isUser: false));
            _isLoading = false;
          });
        } else {
          throw Exception('Upload failed');
        }
        _scrollToBottom();
      }
    } catch (e) {
      setState(() {
        _messages.add(ChatMessage(text: 'Error uploading document: $e', isUser: false, isError: true));
        _isLoading = false;
      });
      _scrollToBottom();
    }
  }

  Future<void> _sendMessage([String? customText]) async {
    final text = (customText ?? _textController.text).trim();
    if (text.isEmpty || _isLoading) return;

    _textController.clear();
    setState(() {
      if (_messages.isEmpty) {
        _activeTitle = text.substring(0, min(text.length, 30));
      }
      _messages.add(ChatMessage(text: text, isUser: true));
      _isLoading = true;
    });
    _scrollToBottom();

    final vault = context.read<VaultProvider>();
    final history = _messages.map((m) => {'role': m.isUser ? 'user' : 'bot', 'text': m.text}).toList();

    try {
      final response = await http
          .post(
            Uri.parse('$_baseUrl/chat'),
            headers: {'Content-Type': 'application/json; charset=UTF-8'},
            body: jsonEncode({
              'message': text, 
              'session_id': _activeSessionId,
              'history': history,
            }),
          )
          .timeout(const Duration(seconds: 120));

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        final botReply = data['reply'] ?? data['response'] ?? data['message'] ?? 'Response received';
        
        setState(() {
          _messages.add(ChatMessage(text: botReply.toString(), isUser: false));
          _isLoading = false;
        });

        vault.saveRecord(VaultRecord(
          id: _activeSessionId,
          type: 'AI Study Chat',
          date: DateTime.now(),
          title: _activeTitle,
          subtitle: 'AI Legal Analysis Conversation',
          snippet: text,
          tags: ['#AI Study Chat'],
          content: jsonEncode(_messages.map((m) => {
            'text': m.text,
            'isUser': m.isUser,
            'timestamp': m.timestamp.toIso8601String(),
            'isError': m.isError,
          }).toList()),
        ));

        _scrollToBottom();
      } else {
        throw Exception('Server returned status: ${response.statusCode}');
      }
    } catch (e) {
      setState(() {
        _messages.add(ChatMessage(
          text: 'Backend connection error ($e). Check FastAPI server is running.',
          isUser: false,
          isError: true,
        ));
        _isLoading = false;
      });
      _scrollToBottom();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppLayout(
      activeTab: 'AI Study Chat',
      scrollable: false,
      child: Column(
        children: [
          _buildChatHeader(),
          const SizedBox(height: 16),
          Expanded(
            child: _messages.isEmpty ? _buildEmptyState() : _buildMessageList(),
          ),
          _buildInputBar(),
        ],
      ),
    );
  }

  Widget _buildChatHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: AppTheme.crimsonAccent.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(LucideIcons.scale, size: 16, color: AppTheme.crimsonAccent),
              ),
              const SizedBox(width: 12),
              Text(
                _activeTitle,
                style: GoogleFonts.merriweather(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.navyDark,
                ),
              ),
            ],
          ),
          OutlinedButton.icon(
            onPressed: () {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Chat auto-saved to Vault!'), duration: Duration(seconds: 2)),
              );
            },
            icon: const Icon(LucideIcons.bookmark, size: 14),
            label: const Text('Save Chat to Vault'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.crimsonAccent,
              side: BorderSide(color: AppTheme.crimsonAccent.withValues(alpha: 0.3)),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: AppTheme.creamBg,
              shape: BoxShape.circle,
              border: Border.all(color: AppTheme.borderSubtle),
            ),
            child: const Icon(LucideIcons.sparkles, color: AppTheme.navyMedium, size: 32),
          ),
          const SizedBox(height: 20),
          Text(
            'Assalam-o-Alaikum! ðŸ‘‹',
            style: GoogleFonts.merriweather(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: AppTheme.navyDark,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageList() {
    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      itemCount: _messages.length + (_isLoading ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _messages.length) {
          return const Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Row(
                children: [
                  SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.navyMedium)),
                  SizedBox(width: 12),
                  Text('AI Legal Companion is typing...', style: TextStyle(color: Colors.grey, fontSize: 13, fontStyle: FontStyle.italic)),
                ],
              ),
            ),
          );
        }
        return _buildChatBubble(_messages[index]);
      },
    );
  }

  Widget _buildChatBubble(ChatMessage message) {
    final isUser = message.isUser;
    final isError = message.isError;
    final timeStr = DateFormat('hh:mm a').format(message.timestamp);

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 24),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
        child: Column(
          crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 6, left: 4, right: 4),
              child: Text(
                isUser ? 'You (Law Student) â€¢ $timeStr' : 'AI Legal Companion â€¢ $timeStr',
                style: TextStyle(
                  color: Colors.grey.shade500,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: isError 
                    ? const Color(0xFFFDE8E8) 
                    : isUser 
                        ? AppTheme.navyDark 
                        : Colors.white,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(16),
                  topRight: const Radius.circular(16),
                  bottomLeft: Radius.circular(isUser ? 16 : 4),
                  bottomRight: Radius.circular(isUser ? 4 : 16),
                ),
                border: isUser ? null : Border.all(color: AppTheme.borderSubtle),
                boxShadow: [
                  if (!isUser)
                    BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 10, offset: const Offset(0, 4)),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (message.attachment != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(LucideIcons.fileText, color: Colors.white70, size: 20),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(message.attachment!.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                              Text(message.attachment!.formattedSize, style: const TextStyle(color: Colors.white70, fontSize: 11)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (message.text.isNotEmpty)
                    isUser
                        ? Text(
                            message.text,
                            style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.5),
                          )
                        : MarkdownBody(
                            data: message.text,
                            styleSheet: MarkdownStyleSheet(
                              p: TextStyle(color: Colors.black87, fontSize: 14, height: 1.6),
                              h3: GoogleFonts.merriweather(color: AppTheme.navyDark, fontSize: 16, fontWeight: FontWeight.bold),
                              h4: GoogleFonts.merriweather(color: AppTheme.navyDark, fontSize: 14, fontWeight: FontWeight.bold),
                              listBullet: const TextStyle(color: AppTheme.crimsonAccent),
                            ),
                          ),
                  if (isUser) ...[
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.bottomRight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(LucideIcons.copy, size: 12, color: Colors.white.withValues(alpha: 0.5)),
                          const SizedBox(width: 4),
                          Text('Copy', style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 11)),
                        ],
                      ),
                    ),
                  ]
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInputBar() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.borderSubtle),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 10, offset: const Offset(0, -2)),
        ],
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: _pickDocument,
            icon: Icon(LucideIcons.paperclip, color: Colors.grey.shade500),
            tooltip: 'Attach Document',
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _textController,
              minLines: 1,
              maxLines: 4,
              decoration: InputDecoration(
                hintText: 'Ask about a Constitutional Article, legal doctrine, or case law...',
                hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 14),
                filled: true,
                fillColor: AppTheme.creamBg,
                contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(30),
                  borderSide: BorderSide.none,
                ),
              ),
              onSubmitted: (_) => _sendMessage(),
            ),
          ),
          const SizedBox(width: 12),
          ElevatedButton.icon(
            onPressed: _isLoading ? null : () => _sendMessage(),
            icon: const Icon(LucideIcons.send, size: 14),
            label: const Text('Ask AI'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.navyMedium,
              foregroundColor: Colors.white,
              disabledBackgroundColor: Colors.grey.shade200,
              disabledForegroundColor: Colors.grey.shade400,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
            ),
          ),
        ],
      ),
    );
  }
}
