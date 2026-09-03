import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'providers/vault_provider.dart';
import 'widgets/app_layout.dart';
import 'theme/app_theme.dart';

// ---------------------------------------------------------------------------
// Case Brief Generator — Redesigned "Search Engine" style
// ---------------------------------------------------------------------------

class ParsedCaseBrief {
  final String facts;
  final String issue;
  final String holding;
  final String reasoning;
  ParsedCaseBrief({required this.facts, required this.issue, required this.holding, required this.reasoning});
}

class CaseBriefScreen extends StatefulWidget {
  final VaultRecord? initialRecord;
  const CaseBriefScreen({super.key, this.initialRecord});

  @override
  State<CaseBriefScreen> createState() => _CaseBriefScreenState();
}

class _CaseBriefScreenState extends State<CaseBriefScreen> {
  static const String _baseUrl = 'http://127.0.0.1:8005';

  final TextEditingController _caseNameController = TextEditingController();

  bool _isLoading = false;
  String? _errorText;
  String? _rawReply;
  ParsedCaseBrief? _brief;
  String _lastCaseName = '';


  @override
  void initState() {
    super.initState();
    if (widget.initialRecord != null) {
      _lastCaseName = widget.initialRecord!.title;
      _caseNameController.text = _lastCaseName;
      try {
        final contentData = jsonDecode(widget.initialRecord!.content);
        _rawReply = contentData['rawReply'];
        if (contentData['brief'] != null) {
          _brief = ParsedCaseBrief(
            facts: contentData['brief']['facts'],
            issue: contentData['brief']['issue'],
            holding: contentData['brief']['holding'],
            reasoning: contentData['brief']['reasoning'],
          );
        }
      } catch (e) {
        debugPrint('Failed to parse case brief: $e');
      }
    }
  }

  @override
  void dispose() {
    _caseNameController.dispose();
    super.dispose();
  }

  ParsedCaseBrief? _tryParseBrief(String text) {
    final pattern = RegExp(
      r'\*\*Facts:\*\*(.*?)\*\*Issue:\*\*(.*?)\*\*Holding:\*\*(.*?)\*\*Reasoning:\*\*(.*)',
      dotAll: true,
    );
    final match = pattern.firstMatch(text);
    if (match == null) return null;
    return ParsedCaseBrief(
      facts: match.group(1)!.trim(),
      issue: match.group(2)!.trim(),
      holding: match.group(3)!.trim(),
      reasoning: match.group(4)!.trim(),
    );
  }

  Future<void> _generateBrief([String? customCaseName]) async {
    final caseName = customCaseName ?? _caseNameController.text.trim();
    if (caseName.isEmpty || _isLoading) return;

    if (customCaseName != null) {
      _caseNameController.text = customCaseName;
    }

    setState(() {
      _isLoading = true;
      _errorText = null;
      _brief = null;
      _rawReply = null;
      _lastCaseName = caseName;
    });

    try {
      final vault = context.read<VaultProvider>();
      
      final response = await http.post(
        Uri.parse('$_baseUrl/chat'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'message': 'Give me a case brief for $caseName',
          'session_id': 'case-brief-${DateTime.now().millisecondsSinceEpoch}',
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        final reply = (data['reply'] ?? '').toString();
        final parsed = _tryParseBrief(reply);
        
        setState(() {
          _isLoading = false;
          if (parsed != null) {
            _brief = parsed;
            vault.saveRecord(VaultRecord(
              id: 'brief-${DateTime.now().millisecondsSinceEpoch}',
              type: 'Case Briefs',
              date: DateTime.now(),
              title: _lastCaseName,
              subtitle: 'Generated 4-part legal brief',
              snippet: parsed.facts,
              tags: ['#Case Brief', '#Landmark'],
              content: jsonEncode({'rawReply': _rawReply, 'brief': _brief == null ? null : {'facts': _brief!.facts, 'issue': _brief!.issue, 'holding': _brief!.holding, 'reasoning': _brief!.reasoning}}), 
            ));
          } else {
            _rawReply = reply;
          }
        });
      } else {
        throw Exception('Server returned status: ${response.statusCode}');
      }
    } catch (e) {
      setState(() {
        _isLoading = false;
        _errorText = 'Backend error: $e';
      });
    }
  }

  void _resetScreen() {
    setState(() {
      _brief = null;
      _rawReply = null;
      _errorText = null;
      _caseNameController.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    // Determine which view to show based on state
    Widget bodyContent;
    
    if (_isLoading) {
      bodyContent = _buildLoadingState();
    } else if (_brief != null) {
      bodyContent = _buildBriefDocumentCard(_brief!);
    } else if (_rawReply != null) {
      bodyContent = _buildRawReplyCard(_rawReply!);
    } else {
      bodyContent = _buildEmptySearchState();
    }

    return AppLayout(
      activeTab: 'Case Briefs',
      scrollable: true,
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // If we have a document showing, show a subtle top search bar so user can still search
            if (_brief != null || _rawReply != null || _isLoading)
               _buildTopMinimalSearchBar(),
               
            if (_errorText != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 20),
                child: Text(_errorText!, style: const TextStyle(color: Colors.red, fontSize: 14)),
              ),
              
            // Main content
            bodyContent,
          ],
        ),
      ),
    );
  }

  Widget _buildTopMinimalSearchBar() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 32),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            onPressed: _resetScreen,
            icon: const Icon(LucideIcons.arrowLeft, color: AppTheme.navyDark),
            tooltip: 'Back to Search',
          ),
          Expanded(
            child: Container(
              height: 48,
              margin: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppTheme.borderSubtle),
                boxShadow: [
                  BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 8, offset: const Offset(0, 2)),
                ],
              ),
              child: TextField(
                controller: _caseNameController,
                decoration: InputDecoration(
                  hintText: 'Search another case...',
                  hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 14),
                  prefixIcon: Icon(LucideIcons.search, size: 18, color: Colors.grey.shade400),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                ),
                onSubmitted: (_) => _generateBrief(),
              ),
            ),
          ),
          const SizedBox(width: 48), // balance the back button
        ],
      ),
    );
  }

  Widget _buildEmptySearchState() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 140),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              color: AppTheme.creamBg,
              shape: BoxShape.circle,
              border: Border.all(color: AppTheme.borderSubtle),
            ),
            child: const Icon(LucideIcons.bookOpen, color: AppTheme.navyMedium, size: 36),
          ),
          const SizedBox(height: 24),
          Text(
            'Generate Any Case Brief',
            style: GoogleFonts.merriweather(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: AppTheme.navyDark,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Enter any Pakistani case name or citation to generate a structured 4-part legal brief.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, color: Colors.grey.shade600, height: 1.5),
          ),
          const SizedBox(height: 40),
          
          // Giant Search Bar
          Container(
            width: 600,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(32),
              border: Border.all(color: AppTheme.borderSubtle, width: 1.5),
              boxShadow: [
                BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 15, offset: const Offset(0, 5)),
              ],
            ),
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 24, right: 12),
                  child: Icon(LucideIcons.search, color: Colors.grey.shade400),
                ),
                Expanded(
                  child: TextField(
                    controller: _caseNameController,
                    style: const TextStyle(fontSize: 16),
                    decoration: InputDecoration(
                      hintText: 'e.g. Asma Jilani v. Government of Punjab',
                      hintStyle: TextStyle(color: Colors.grey.shade400),
                      border: InputBorder.none,
                    ),
                    onSubmitted: (_) => _generateBrief(),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: ElevatedButton(
                    onPressed: _generateBrief,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.navyDark,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                    ),
                    child: const Text('Generate', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
          
          const SizedBox(height: 48),
          
          Text(
            'AVAILABLE IN DATABASE',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.2,
              color: Colors.grey.shade500,
            ),
          ),
          const SizedBox(height: 16),
          
          // Shortcut Chips
          Wrap(
            spacing: 16,
            runSpacing: 16,
            alignment: WrapAlignment.center,
            children: [
              _buildShortcutChip('Asma Jilani v. Government of Punjab'),
              _buildShortcutChip('Liaqat Hussain v. Federation of Pakistan'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildShortcutChip(String caseName) {
    return InkWell(
      onTap: () => _generateBrief(caseName),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.borderSubtle),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 4, offset: const Offset(0, 2)),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(LucideIcons.fileText, size: 16, color: AppTheme.crimsonAccent),
            const SizedBox(width: 10),
            Text(
              caseName,
              style: const TextStyle(
                color: AppTheme.navyDark,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadingState() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 100),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const CircularProgressIndicator(color: AppTheme.crimsonAccent),
          const SizedBox(height: 24),
          Text(
            'Analyzing $_lastCaseName...',
            style: const TextStyle(color: AppTheme.navyMedium, fontSize: 16, fontStyle: FontStyle.italic),
          ),
        ],
      ),
    );
  }

  Widget _buildBriefDocumentCard(ParsedCaseBrief brief) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.borderSubtle),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 15, offset: const Offset(0, 5)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Document Header
          Padding(
            padding: const EdgeInsets.all(32.0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _lastCaseName,
                        style: GoogleFonts.merriweather(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.navyDark,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 24),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: () {},
                      icon: const Icon(LucideIcons.copy, size: 14),
                      label: const Text('Copy'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.navyMedium,
                        side: BorderSide(color: AppTheme.borderSubtle),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton.icon(
                      onPressed: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Brief is safely stored in your Vault!')),
                        );
                      },
                      icon: const Icon(LucideIcons.bookmark, size: 14),
                      label: const Text('Save Brief'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.crimsonAccent,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          
          const Divider(height: 1, color: AppTheme.borderSubtle),
          
          // Document Body
          Padding(
            padding: const EdgeInsets.all(40.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildSection('1', 'Material Facts', brief.facts, AppTheme.navyDark),
                const SizedBox(height: 32),
                
                _buildSection('2', 'Legal Issues & Constitutional Questions', brief.issue, AppTheme.navyDark),
                const SizedBox(height: 32),
                
                _buildHoldingSection(brief.holding),
                const SizedBox(height: 32),
                
                _buildSection('4', 'Court\'s Reasoning (Ratio Decidendi)', brief.reasoning, AppTheme.navyDark),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSection(String number, String title, String content, Color accentColor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(color: accentColor, shape: BoxShape.circle),
              child: Center(
                child: Text(number, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppTheme.navyDark),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.only(left: 36),
          child: Text(
            content,
            style: const TextStyle(fontSize: 14, height: 1.6, color: Colors.black87),
          ),
        ),
      ],
    );
  }

  Widget _buildHoldingSection(String holding) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: const BoxDecoration(color: AppTheme.crimsonAccent, shape: BoxShape.circle),
              child: const Center(
                child: Text('3', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
              ),
            ),
            const SizedBox(width: 12),
            const Text(
              'Holding / Final Decision',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppTheme.navyDark),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Container(
          margin: const EdgeInsets.only(left: 36),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppTheme.crimsonAccent.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.crimsonAccent.withValues(alpha: 0.2)),
          ),
          child: Text(
            holding,
            style: const TextStyle(
              fontSize: 14,
              height: 1.6,
              color: AppTheme.crimsonAccent,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRawReplyCard(String reply) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.borderSubtle),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          )
        ]
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.navyDark.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(LucideIcons.sparkles, color: AppTheme.navyDark, size: 20),
              ),
              const SizedBox(width: 16),
              Text(
                'AI General Case Overview',
                style: GoogleFonts.merriweather(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.navyDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          MarkdownBody(
            data: reply,
            styleSheet: MarkdownStyleSheet(
              p: const TextStyle(fontSize: 15, height: 1.6, color: Colors.black87),
              h1: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppTheme.navyDark),
              h2: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.navyDark),
              h3: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.navyDark),
              strong: const TextStyle(fontWeight: FontWeight.bold, color: Colors.black),
            ),
          ),
        ],
      ),
    );
  }
}