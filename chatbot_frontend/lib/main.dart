import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:file_picker/file_picker.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FastAPI Chat App',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        scaffoldBackgroundColor: const Color(0xFFF7F5F2),
        primaryColor: const Color(0xFF1F4B4C),
        useMaterial3: true,
      ),
      home: const ChatScreen(),
    );
  }
}

class ChatAttachment {
  final String name;
  final String? path;
  final Uint8List? bytes;
  final int? sizeInBytes;

  ChatAttachment({
    required this.name,
    this.path,
    this.bytes,
    this.sizeInBytes,
  });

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

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final List<ChatMessage> _messages = [];
  bool _isLoading = false;
  ChatAttachment? _pendingAttachment;

  final String _baseUrl = 'http://127.0.0.1:8005';

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutQuad,
        );
      }
    });
  }

  Future<void> _pickDocument() async {
    try {
      final FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'doc', 'docx', 'txt', 'csv'],
        withData: true,
      );

      if (result != null && result.files.isNotEmpty) {
        final platformFile = result.files.first;
        setState(() {
          _pendingAttachment = ChatAttachment(
            name: platformFile.name,
            path: kIsWeb ? null : platformFile.path,
            bytes: platformFile.bytes,
            sizeInBytes: platformFile.size,
          );
        });
      }
    } catch (e) {
      _showSnackBar('Document select karne mein masla hua: $e');
    }
  }

  void _showSnackBar(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: const Color(0xFF1F4B4C),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _uploadPendingDocument() async {
    final att = _pendingAttachment;
    if (att == null) return;

    setState(() {
      _messages.add(ChatMessage(
        text: 'Uploading: ${att.name}',
        isUser: true,
        attachment: att,
      ));
      _pendingAttachment = null;
      _isLoading = true;
    });
    _scrollToBottom();

    try {
      final request = http.MultipartRequest('POST', Uri.parse('$_baseUrl/upload'));

      if (att.bytes != null) {
        request.files.add(
          http.MultipartFile.fromBytes('file', att.bytes!, filename: att.name),
        );
      } else if (att.path != null && !kIsWeb) {
        request.files.add(
          await http.MultipartFile.fromPath('file', att.path!, filename: att.name),
        );
      }

      final streamedResponse = await request.send().timeout(const Duration(seconds: 40));
      final response = await http.Response.fromStream(streamedResponse);

      String botReply;
      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        botReply = data['message'] ?? 'File uploaded and added to knowledge base.';
      } else {
        throw Exception('Server returned status: ${response.statusCode}');
      }

      if (mounted) {
        setState(() {
          _messages.add(ChatMessage(text: botReply, isUser: false));
          _isLoading = false;
        });
        _scrollToBottom();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _messages.add(ChatMessage(
            text: 'Upload error ($e). Check backend is running on port 8005.',
            isUser: false,
            isError: true,
          ));
          _isLoading = false;
        });
        _scrollToBottom();
      }
    }
  }

  Future<void> _sendMessage(String text) async {
    final trimmedText = text.trim();
    if (trimmedText.isEmpty) return;

    _textController.clear();
    setState(() {
      _messages.add(ChatMessage(text: trimmedText, isUser: true));
      _isLoading = true;
    });
    _scrollToBottom();

    try {
      final response = await http
          .post(
            Uri.parse('$_baseUrl/chat'),
            headers: {'Content-Type': 'application/json; charset=UTF-8'},
            body: jsonEncode({'message': trimmedText}),
          )
          .timeout(const Duration(seconds: 40));

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        final botReply = data['reply'] ?? data['response'] ?? data['message'] ?? 'Response received';

        if (mounted) {
          setState(() {
            _messages.add(ChatMessage(text: botReply.toString(), isUser: false));
            _isLoading = false;
          });
          _scrollToBottom();
        }
      } else {
        throw Exception('Server returned status: ${response.statusCode}');
      }
    } catch (e) {
      if (mounted) {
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
  }

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const Color darkTeal = Color(0xFF1F4B4C);
    const Color coralAccent = Color(0xFFE4572E);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: darkTeal,
        elevation: 1,
        titleSpacing: 0,
        title: Row(
          children: [
            const SizedBox(width: 16),
            Stack(
              children: [
                const CircleAvatar(
                  radius: 20,
                  backgroundColor: Color(0xFF2C6B6C),
                  child: Icon(Icons.smart_toy_rounded, color: Colors.white, size: 22),
                ),
                Positioned(
                  bottom: 0,
                  right: 0,
                  child: Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      color: const Color(0xFF4CAF50),
                      shape: BoxShape.circle,
                      border: Border.all(color: darkTeal, width: 2),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'FastAPI Assistant',
                  style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
                ),
                Text(
                  _isLoading ? 'Typing...' : 'Online',
                  style: TextStyle(
                    color: _isLoading ? const Color(0xFFFFD166) : const Color(0xFFB0D5D5),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white70),
            tooltip: 'Clear Chat',
            onPressed: () {
              setState(() {
                _messages.clear();
                _pendingAttachment = null;
              });
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: _messages.isEmpty ? _buildEmptyState() : _buildMessagesList(),
            ),
            if (_isLoading) _buildTypingIndicator(),
            if (_pendingAttachment != null) _buildPendingAttachmentStrip(),
            _buildInputBar(darkTeal, coralAccent),
          ],
        ),
      ),
    );
  }

  Widget _buildPendingAttachmentStrip() {
    final att = _pendingAttachment!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFE8ECEB),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFD0DBD8)),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: const Color(0xFF3B82F6).withOpacity(0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.description_rounded, color: Color(0xFF2563EB)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(att.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                Text(att.formattedSize, style: const TextStyle(fontSize: 11, color: Color(0xFF6B7280))),
              ],
            ),
          ),
          TextButton(
            onPressed: _uploadPendingDocument,
            child: const Text('Upload', style: TextStyle(color: Color(0xFF1F4B4C), fontWeight: FontWeight.bold)),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded, size: 20, color: Color(0xFF9CA3AF)),
            onPressed: () => setState(() => _pendingAttachment = null),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: const BoxDecoration(color: Color(0xFFE5ECEB), shape: BoxShape.circle),
              child: const Icon(Icons.mark_chat_read_rounded, size: 44, color: Color(0xFF1F4B4C)),
            ),
            const SizedBox(height: 16),
            const Text('Assalam-o-Alaikum! 👋',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: Color(0xFF1F4B4C))),
            const SizedBox(height: 8),
            const Text(
              'Kuch bhi poocho, weather bhi poochh sakte ho, ya ek document attach kar ke uske baare mein sawal karo.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: Color(0xFF6B7280), height: 1.4),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                _buildQuickPrompt('weather in Lahore'),
                _buildQuickPrompt('what happens in the story?'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickPrompt(String prompt) {
    return ActionChip(
      backgroundColor: Colors.white,
      elevation: 0.5,
      side: const BorderSide(color: Color(0xFFDFE4E2)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      label: Text(prompt, style: const TextStyle(color: Color(0xFF1F4B4C), fontSize: 13, fontWeight: FontWeight.w500)),
      onPressed: () => _sendMessage(prompt),
    );
  }

  Widget _buildMessagesList() {
    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      itemCount: _messages.length,
      itemBuilder: (context, index) => _buildChatBubble(_messages[index]),
    );
  }

  Widget _buildChatBubble(ChatMessage msg) {
    final isUser = msg.isUser;
    final isError = msg.isError;
    final att = msg.attachment;

    final bubbleRadius = isUser
        ? const BorderRadius.only(
            topLeft: Radius.circular(16), topRight: Radius.circular(16),
            bottomLeft: Radius.circular(16), bottomRight: Radius.circular(4))
        : const BorderRadius.only(
            topLeft: Radius.circular(4), topRight: Radius.circular(16),
            bottomLeft: Radius.circular(16), bottomRight: Radius.circular(16));

    final bubbleColor = isError
        ? const Color(0xFFFDE8E8)
        : isUser
            ? const Color(0xFFFFE8E0)
            : const Color(0xFF1F4B4C);

    final textColor = isError
        ? const Color(0xFF9B1C1C)
        : isUser
            ? const Color(0xFF2C3E50)
            : Colors.white;

    final timeStr = '${msg.timestamp.hour.toString().padLeft(2, '0')}:${msg.timestamp.minute.toString().padLeft(2, '0')}';

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 5),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.80),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: bubbleColor,
          borderRadius: bubbleRadius,
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 4, offset: const Offset(0, 2))],
        ),
        child: Column(
          crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            if (isError) ...[
              Row(mainAxisSize: MainAxisSize.min, children: const [
                Icon(Icons.error_outline_rounded, size: 15, color: Color(0xFF9B1C1C)),
                SizedBox(width: 4),
                Text('Error', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF9B1C1C))),
              ]),
              const SizedBox(height: 4),
            ],
            if (att != null) ...[
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: isUser ? Colors.white.withOpacity(0.7) : Colors.black.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: isUser ? const Color(0xFFE5D5CE) : const Color(0xFF2C6B6C)),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: const Color(0xFF3B82F6).withOpacity(0.2), shape: BoxShape.circle),
                    child: const Icon(Icons.picture_as_pdf_rounded, color: Color(0xFF2563EB), size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(att.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: textColor)),
                      Text(att.formattedSize,
                          style: TextStyle(fontSize: 10, color: isUser ? const Color(0xFF7A6B65) : const Color(0xFFB0D5D5))),
                    ]),
                  ),
                ]),
              ),
              const SizedBox(height: 6),
            ],
            if (msg.text.isNotEmpty) ...[
              Text(msg.text, style: TextStyle(color: textColor, fontSize: 14, height: 1.35)),
              const SizedBox(height: 4),
            ],
            Row(mainAxisSize: MainAxisSize.min, children: [
              Text(timeStr, style: TextStyle(fontSize: 10, color: isUser ? const Color(0xFF8A9A9A) : const Color(0xFF9BB7B7))),
              if (isUser) ...[
                const SizedBox(width: 4),
                const Icon(Icons.done_all_rounded, size: 13, color: Color(0xFFE4572E)),
              ],
            ]),
          ],
        ),
      ),
    );
  }

  Widget _buildTypingIndicator() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(left: 16, bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: const BoxDecoration(
          color: Color(0xFF1F4B4C),
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(4), topRight: Radius.circular(16),
            bottomLeft: Radius.circular(16), bottomRight: Radius.circular(16)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: const [
          Text('typing', style: TextStyle(color: Colors.white70, fontSize: 12, fontStyle: FontStyle.italic)),
          SizedBox(width: 8),
          SizedBox(
            width: 12, height: 12,
            child: CircularProgressIndicator(strokeWidth: 2, valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFFFD166))),
          ),
        ]),
      ),
    );
  }

  Widget _buildInputBar(Color darkTeal, Color coralAccent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 8, offset: const Offset(0, -2))],
      ),
      child: Row(
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: _pickDocument,
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: const BoxDecoration(color: Color(0xFFE8ECEB), shape: BoxShape.circle),
                child: const Icon(Icons.attach_file_rounded, color: Color(0xFF1F4B4C), size: 22),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFFF3F4F6),
                borderRadius: BorderRadius.circular(25),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: TextField(
                controller: _textController,
                textCapitalization: TextCapitalization.sentences,
                maxLines: 4,
                minLines: 1,
                onSubmitted: (val) => _sendMessage(val),
                decoration: const InputDecoration(
                  hintText: 'Message likhein ya document attach karein...',
                  hintStyle: TextStyle(color: Color(0xFF9CA3AF), fontSize: 14),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Material(
            color: coralAccent,
            shape: const CircleBorder(),
            elevation: 2,
            shadowColor: coralAccent.withOpacity(0.4),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => _sendMessage(_textController.text),
              child: const Padding(
                padding: EdgeInsets.all(11.0),
                child: Icon(Icons.send_rounded, color: Colors.white, size: 20),
              ),
            ),
          ),
        ],
      ),
    );
  }
}