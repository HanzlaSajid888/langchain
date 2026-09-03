import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'theme/app_theme.dart';
import 'widgets/app_layout.dart';
import 'providers/vault_provider.dart';
import 'chat_screen.dart';
import 'moot_court_screen.dart';
import 'case_brief_screen.dart';

class SavedVaultScreen extends StatefulWidget {
  const SavedVaultScreen({super.key});

  @override
  State<SavedVaultScreen> createState() => _SavedVaultScreenState();
}

class _SavedVaultScreenState extends State<SavedVaultScreen> {
  String _activeFilter = 'AI Study Chat';
  String _searchQuery = '';

  @override
  Widget build(BuildContext context) {
    return AppLayout(
      activeTab: 'Saved Vault',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildVaultBanner(),
          const SizedBox(height: 24),
          _buildFiltersAndSearch(),
          const SizedBox(height: 24),
          _buildVaultContent(),
        ],
      ),
    );
  }

  Widget _buildVaultBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Row(
              children: [
                const Icon(LucideIcons.bookmark, color: AppTheme.crimsonAccent, size: 28),
                const SizedBox(width: 16),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Saved Vault & Study Repository',
                      style: GoogleFonts.merriweather(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.navyDark,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Your structured legal repository categorized by AI Study Chats, Case Briefs, and Moot Court.',
                      style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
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

  Widget _buildFiltersAndSearch() {
    return Consumer<VaultProvider>(
      builder: (context, vault, child) {
        final aiCount = vault.records.where((r) => r.type == 'AI Study Chat').length;
        final briefCount = vault.records.where((r) => r.type == 'Case Briefs').length;
        final mootCount = vault.records.where((r) => r.type == 'Moot Court').length;

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                _buildFilterTab('AI Study Chat', aiCount),
                const SizedBox(width: 12),
                _buildFilterTab('Case Briefs', briefCount),
                const SizedBox(width: 12),
                _buildFilterTab('Moot Court', mootCount),
              ],
            ),
            SizedBox(
              width: 300,
              child: TextField(
                onChanged: (val) => setState(() => _searchQuery = val),
                decoration: InputDecoration(
                  hintText: 'Search saved vault items...',
                  hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 14),
                  prefixIcon: Icon(LucideIcons.search, size: 18, color: Colors.grey.shade400),
                  contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 16),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: AppTheme.borderSubtle),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: AppTheme.borderSubtle),
                  ),
                  filled: true,
                  fillColor: Colors.white,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildFilterTab(String title, int count) {
    bool isActive = _activeFilter == title;
    return InkWell(
      onTap: () {
        setState(() {
          _activeFilter = title;
        });
      },
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: isActive ? AppTheme.navyDark : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: isActive ? AppTheme.navyDark : AppTheme.borderSubtle),
        ),
        child: Row(
          children: [
            Text(
              title,
              style: TextStyle(
                color: isActive ? Colors.white : Colors.grey.shade700,
                fontSize: 13,
                fontWeight: isActive ? FontWeight.bold : FontWeight.w500,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: isActive ? Colors.white.withValues(alpha: 0.2) : Colors.grey.shade100,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                count.toString(),
                style: TextStyle(
                  color: isActive ? AppTheme.goldAccent : Colors.grey.shade600,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVaultContent() {
    return Consumer<VaultProvider>(
      builder: (context, vault, child) {
        if (!vault.isLoaded) {
          return const Center(child: CircularProgressIndicator(color: AppTheme.navyDark));
        }

        var filtered = vault.records.where((r) => r.type == _activeFilter).toList();
        if (_searchQuery.isNotEmpty) {
          filtered = filtered.where((r) => 
            r.title.toLowerCase().contains(_searchQuery.toLowerCase()) || 
            r.snippet.toLowerCase().contains(_searchQuery.toLowerCase())
          ).toList();
        }

        if (filtered.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(48.0),
              child: Column(
                children: [
                  Icon(LucideIcons.inbox, size: 48, color: Colors.grey.shade300),
                  const SizedBox(height: 16),
                  Text(
                    'No items saved in $_activeFilter.',
                    style: TextStyle(color: Colors.grey.shade500, fontSize: 16),
                  ),
                ],
              ),
            ),
          );
        }

        return Wrap(
          spacing: 24,
          runSpacing: 24,
          children: filtered.map((record) => _buildSavedRecordCard(record)).toList(),
        );
      },
    );
  }

  Widget _buildSavedRecordCard(VaultRecord record) {
    Color tagBgColor;
    Color tagTextColor;
    IconData tagIcon;

    if (record.type == 'Case Briefs') {
      tagBgColor = const Color(0xFFE1EFFE);
      tagTextColor = const Color(0xFF1E429F);
      tagIcon = LucideIcons.fileText;
    } else if (record.type == 'Moot Court') {
      tagBgColor = const Color(0xFFFEF3C7);
      tagTextColor = const Color(0xFF92400E);
      tagIcon = LucideIcons.gavel;
    } else {
      tagBgColor = const Color(0xFFFDE8E8);
      tagTextColor = const Color(0xFFC81E1E);
      tagIcon = LucideIcons.messageSquare;
    }

    return Container(
      width: 400,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.borderSubtle),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: tagBgColor,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Row(
                    children: [
                      Icon(tagIcon, size: 12, color: tagTextColor),
                      const SizedBox(width: 6),
                      Text(
                        record.type.toUpperCase(),
                        style: TextStyle(
                          color: tagTextColor,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                ),
                Row(
                  children: [
                    Icon(LucideIcons.calendar, size: 12, color: Colors.grey.shade400),
                    const SizedBox(width: 6),
                    Text(
                      DateFormat('yyyy-MM-dd').format(record.date),
                      style: TextStyle(color: Colors.grey.shade500, fontSize: 12),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            
            Text(
              record.title,
              style: GoogleFonts.merriweather(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppTheme.navyDark,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (record.subtitle.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                record.subtitle,
                style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: 16),
            
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.creamBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    record.snippet,
                    style: TextStyle(color: Colors.grey.shade700, fontSize: 13, height: 1.5),
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '${record.type.toUpperCase()} CONTENT...',
                    style: const TextStyle(color: Colors.black38, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1.0),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            
            if (record.tags.isNotEmpty) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: record.tags.map((t) => _buildHashTag(t)).toList(),
              ),
              const SizedBox(height: 20),
            ],
            
            const Divider(color: AppTheme.borderSubtle),
            const SizedBox(height: 12),
            
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton.icon(

                  onPressed: () {
                    if (record.type == 'AI Study Chat') {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (context) => ChatScreen(initialRecord: record)),
                      );
                    } else if (record.type == 'Moot Court') {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (context) => MootCourtScreen(initialRecord: record)),
                      );
                    
                    } else if (record.type == 'Case Briefs') {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (context) => CaseBriefScreen(initialRecord: record)),
                      );
                    } else {

                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cannot open this type of record yet')));
                    }
                  },

                  icon: const Icon(LucideIcons.eye, size: 16, color: AppTheme.navyDark),
                  label: const Text('View Full Record', style: TextStyle(color: AppTheme.navyDark, fontWeight: FontWeight.bold)),
                ),
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(LucideIcons.copy, size: 16, color: Colors.black54),
                      onPressed: () {},
                      tooltip: 'Copy Markdown',
                    ),
                    IconButton(
                      icon: const Icon(LucideIcons.trash2, size: 16, color: Colors.black54),
                      onPressed: () {
                        context.read<VaultProvider>().deleteRecord(record.id);
                      },
                      tooltip: 'Delete Record',
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHashTag(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(color: Colors.grey.shade600, fontSize: 11),
      ),
    );
  }
}
