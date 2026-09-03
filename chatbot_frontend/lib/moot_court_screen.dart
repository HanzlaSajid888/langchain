import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'providers/vault_provider.dart';
import 'widgets/app_layout.dart';
import 'theme/app_theme.dart';

// ---------------------------------------------------------------------------
// Moot Court Mode — Single Card UI
// ---------------------------------------------------------------------------

class MootCourtScreen extends StatefulWidget {
  final VaultRecord? initialRecord;
  const MootCourtScreen({super.key, this.initialRecord});

  @override
  State<MootCourtScreen> createState() => _MootCourtScreenState();
}

class _MootCourtScreenState extends State<MootCourtScreen> {
  static const String _baseUrl = 'http://127.0.0.1:8005';

  final TextEditingController _argumentController = TextEditingController();
  
  final List<String> _predefinedTopics = [
    'State Surveillance & Digital Privacy under Article 14 vs. National Security Exemption',
    'Freedom of Speech (Article 19) vs. Contempt of Court',
    'Right to Fair Trial (Article 10A) in Military Courts',
    'Bail in Non-Bailable Offences (CrPC 497)',
  ];
  
  String? _selectedTopic;
  String _studentRole = 'Petitioner';
  String? _sessionId;
  bool _isLoading = false;
  String? _errorText;
  
  int _currentRound = 1;
  String _currentQuestion = '';
  
  // Track argument history
  List<Map<String, String>> _history = [];

  @override
  void initState() {
    super.initState();
    if (widget.initialRecord != null) {
      _sessionId = widget.initialRecord!.id;
      try {
        final data = jsonDecode(widget.initialRecord!.content);
        _selectedTopic = data['topic'] ?? _predefinedTopics.first;
        _studentRole = data['role'] ?? 'Petitioner';
        _currentRound = data['round'] ?? 1;
        _currentQuestion = data['question'] ?? '';
        final List<dynamic> histList = data['history'] ?? [];
        _history = histList.map((e) => Map<String, String>.from(e)).toList();
      } catch (e) {
        debugPrint('Error parsing moot court record: $e');
        _selectedTopic = _predefinedTopics.first;
      }
    } else {
      _selectedTopic = _predefinedTopics.first;
    }
  }

  @override
  void dispose() {
    _argumentController.dispose();
    super.dispose();
  }

  Future<void> _startSession() async {
    if (_selectedTopic == null || _isLoading) return;

    setState(() {
      _isLoading = true;
      _errorText = null;
      _currentRound = 1;
      _currentQuestion = '';
      _sessionId = 'moot-${DateTime.now().millisecondsSinceEpoch}';
    });
    
    final vault = context.read<VaultProvider>();

    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/moot-court/start'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'topic': _selectedTopic, 
          'session_id': _sessionId,
          'student_role': _studentRole,
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        setState(() {
          _currentQuestion = data['question'] ?? 'No question returned.';
          _isLoading = false;
        });
        
        vault.saveRecord(VaultRecord(
          id: _sessionId!,
          type: 'Moot Court',
          date: DateTime.now(),
          title: 'Topic: $_selectedTopic',
          subtitle: 'Moot Court Session Started',
          snippet: _currentQuestion,
          tags: ['#Moot Court', '#Advocacy'],
          content: jsonEncode({'topic': _selectedTopic, 'role': _studentRole, 'round': _currentRound, 'question': _currentQuestion, 'history': _history}),
        ));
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

  Future<void> _submitArgument() async {
    final argument = _argumentController.text.trim();
    if (argument.isEmpty || _isLoading || _sessionId == null) return;

    _argumentController.clear();
    setState(() {
      _isLoading = true;
      _errorText = null;
    });
    
    final vault = context.read<VaultProvider>();

    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/moot-court/respond'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'session_id': _sessionId, 'argument': argument}),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        setState(() {
          _currentQuestion = data['question'] ?? 'No question returned.';
          _currentRound++;
          _isLoading = false;
        });
        
        vault.saveRecord(VaultRecord(
          id: _sessionId!,
          type: 'Moot Court',
          date: DateTime.now(),
          title: 'Topic: $_selectedTopic',
          subtitle: 'Active Argument - Round $_currentRound',
          snippet: argument,
          tags: ['#Moot Court', '#Advocacy'],
          content: jsonEncode({'topic': _selectedTopic, 'role': _studentRole, 'round': _currentRound, 'question': _currentQuestion, 'history': _history}),
        ));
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

  void _resetSession() {
    setState(() {
      _sessionId = null;
      _currentQuestion = '';
      _currentRound = 1;
      _errorText = null;
      _argumentController.clear();
    });
  }

  Future<void> _getHint() async {
    if (_selectedTopic == null || _isLoading) return;
    
    setState(() {
      _isLoading = true;
    });

    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/moot-court/hint'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'topic': _selectedTopic}),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Hint: ${data['hint']}'),
              backgroundColor: AppTheme.navyMedium,
              duration: const Duration(seconds: 8),
              action: SnackBarAction(
                label: 'Dismiss',
                textColor: Colors.white,
                onPressed: () {},
              ),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load hint: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppLayout(
      activeTab: 'Moot Court',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(),
          const SizedBox(height: 24),
          if (_errorText != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(_errorText!, style: const TextStyle(color: Colors.red, fontSize: 14)),
            ),
          if (_sessionId == null)
            _buildStartScreen()
          else
            _buildCourtroomCard(),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Moot Court Practice',
                  style: GoogleFonts.merriweather(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.navyDark,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text('Case: ', style: TextStyle(color: Colors.grey.shade500, fontSize: 13)),
                    Expanded(
                      child: Text(
                        _selectedTopic ?? '',
                        style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 24),
          Row(
            children: [
              Container(
                width: 300,
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.borderSubtle),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _selectedTopic,
                    isExpanded: true,
                    icon: Icon(LucideIcons.chevronDown, size: 16, color: Colors.grey.shade600),
                    style: TextStyle(color: Colors.grey.shade800, fontSize: 13),
                    onChanged: _sessionId != null ? null : (String? newValue) {
                      setState(() {
                        _selectedTopic = newValue;
                      });
                    },
                    items: _predefinedTopics.map<DropdownMenuItem<String>>((String value) {
                      return DropdownMenuItem<String>(
                        value: value,
                        child: Text(
                          value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: _resetSession,
                icon: const Icon(LucideIcons.rotateCcw, size: 14),
                label: const Text('Reset'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.grey.shade700,
                  side: BorderSide(color: AppTheme.borderSubtle),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStartScreen() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(48.0),
        child: Column(
          children: [
            Icon(LucideIcons.gavel, size: 64, color: AppTheme.navyMedium.withValues(alpha: 0.2)),
            const SizedBox(height: 24),
            Text(
              'Select a case and your role to begin.',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 16),
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _buildRoleOption('Petitioner'),
                const SizedBox(width: 16),
                _buildRoleOption('Respondent'),
              ],
            ),
            const SizedBox(height: 32),
            ElevatedButton.icon(
              onPressed: _isLoading ? null : _startSession,
              icon: _isLoading 
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(LucideIcons.play, size: 18),
              label: Text(_isLoading ? 'Starting Court...' : 'Start Practice Session'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.crimsonAccent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRoleOption(String role) {
    final isSelected = _studentRole == role;
    return InkWell(
      onTap: () {
        setState(() {
          _studentRole = role;
        });
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.navyMedium : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? AppTheme.navyMedium : AppTheme.borderSubtle,
          ),
        ),
        child: Text(
          role,
          style: TextStyle(
            color: isSelected ? Colors.white : Colors.grey.shade700,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  Widget _buildCourtroomCard() {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.borderSubtle),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          // Top Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: const BoxDecoration(
                        color: AppTheme.crimsonAccent,
                        shape: BoxShape.circle,
                      ),
                      child: const Center(
                        child: Icon(LucideIcons.scale, size: 16, color: Colors.white),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'Opposing Counsel',
                      style: GoogleFonts.merriweather(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.navyDark,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppTheme.goldAccent.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: AppTheme.goldAccent.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        children: [
                          Icon(LucideIcons.bookmark, size: 14, color: Colors.orange.shade700),
                          const SizedBox(width: 6),
                          Text(
                            'Saved to Vault',
                            style: TextStyle(
                              color: Colors.orange.shade800,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 24),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          'COURTROOM ROUND',
                          style: TextStyle(color: Colors.grey.shade500, fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 0.5),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Text(
                              'Round $_currentRound',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                            const SizedBox(width: 8),
                            // Unlimited dots visual
                            Row(
                              children: List.generate(3, (index) {
                                return Container(
                                  margin: const EdgeInsets.only(left: 4),
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: index == 0 ? AppTheme.crimsonAccent : Colors.grey.shade300,
                                    shape: BoxShape.circle,
                                  ),
                                );
                              }),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
          
          const Divider(height: 1, color: AppTheme.borderSubtle),
          
          // Question Area
          Padding(
            padding: const EdgeInsets.all(32.0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: const BoxDecoration(
                    color: AppTheme.crimsonAccent,
                    shape: BoxShape.circle,
                  ),
                  child: const Center(
                    child: Text('OC', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Opposing Counsel — Round $_currentRound Challenge',
                        style: const TextStyle(
                          color: AppTheme.crimsonAccent,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_isLoading && _currentQuestion.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Row(
                            children: [
                              SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.crimsonAccent)),
                              SizedBox(width: 12),
                              Text('Opposing Counsel is formulating an argument...', style: TextStyle(color: Colors.grey, fontStyle: FontStyle.italic)),
                            ],
                          ),
                        )
                      else
                        Text(
                          '"$_currentQuestion"',
                          style: GoogleFonts.merriweather(
                            fontSize: 16,
                            height: 1.6,
                            fontStyle: FontStyle.italic,
                            color: Colors.black87,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          
          // Input Area
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: AppTheme.creamBg,
              borderRadius: const BorderRadius.only(
                bottomLeft: Radius.circular(16),
                bottomRight: Radius.circular(16),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    InkWell(
                      onTap: _getHint,
                      child: Row(
                        children: [
                          Icon(LucideIcons.lightbulb, size: 14, color: AppTheme.crimsonAccent),
                          const SizedBox(width: 6),
                          const Text(
                            'Need a Case Law Hint?',
                            style: TextStyle(
                              color: AppTheme.crimsonAccent,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      'Be clear, concise & cite relevant Constitutional Articles',
                      style: TextStyle(color: Colors.grey.shade500, fontSize: 11),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _argumentController,
                  minLines: 3,
                  maxLines: 6,
                  decoration: InputDecoration(
                    hintText: 'State your oral rebuttal, citing constitutional provisions and relevant landmark rulings...',
                    hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 14),
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.all(16),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: AppTheme.borderSubtle),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: AppTheme.borderSubtle),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: AppTheme.navyDark, width: 1.5),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(LucideIcons.user, size: 16, color: AppTheme.navyMedium),
                        const SizedBox(width: 8),
                        Text(
                          'Argue as Counsel for $_studentRole',
                          style: TextStyle(color: AppTheme.navyMedium, fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    ElevatedButton.icon(
                      onPressed: _isLoading ? null : _submitArgument,
                      icon: _isLoading
                          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(LucideIcons.send, size: 14),
                      label: const Text('Submit Oral Argument'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.navyDark,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: Colors.grey.shade300,
                        disabledForegroundColor: Colors.grey.shade500,
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}