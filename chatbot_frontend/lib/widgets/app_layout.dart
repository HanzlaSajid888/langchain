import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../theme/app_theme.dart';
import '../chat_screen.dart';
import '../case_brief_screen.dart';
import '../moot_court_screen.dart';
import '../saved_vault_screen.dart';

class AppLayout extends StatelessWidget {
  final Widget child;
  final String activeTab;
  final bool scrollable;

  const AppLayout({
    super.key,
    required this.child,
    this.activeTab = 'Home',
    this.scrollable = true,
  });

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width > 800;

    return Scaffold(
      backgroundColor: AppTheme.creamBg,
      body: Column(
        children: [
          // Custom Top Navigation Bar
          _buildTopNavigationBar(context, isWide),

          // Main Area
          Expanded(
            child: scrollable 
                ? SingleChildScrollView(
                    child: Center(
                      child: Container(
                        width: double.infinity,
                        constraints: const BoxConstraints(maxWidth: 1000),
                        padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 32.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            child,
                            const SizedBox(height: 64),
                            // Footer
                            _buildFooter(isWide),
                          ],
                        ),
                      ),
                    ),
                  )
                : Center(
                    child: Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(maxWidth: 1000),
                      padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 32.0),
                      child: child,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopNavigationBar(BuildContext context, bool isWide) {
    return Container(
      color: AppTheme.navyDark,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Logo Area
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(LucideIcons.scale, color: AppTheme.goldAccent, size: 20),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'LSC',
                    style: TextStyle(
                      color: AppTheme.goldAccent,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      letterSpacing: 1.2,
                    ),
                  ),
                  Text(
                    'Law Student Companion',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.7),
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ],
          ),

          // Nav Links
          if (isWide)
            Row(
              children: [
                _buildNavItem(context, LucideIcons.home, 'Home', isActive: activeTab == 'Home', onTap: () {
                  if (activeTab != 'Home') {
                    Navigator.popUntil(context, (route) => route.isFirst);
                  }
                }),
                _buildNavItem(context, LucideIcons.messageSquare, 'AI Study Chat', isActive: activeTab == 'AI Study Chat', onTap: () {
                  if (activeTab != 'AI Study Chat') {
                    Navigator.push(context, MaterialPageRoute(builder: (context) => const ChatScreen()));
                  }
                }),
                _buildNavItem(context, LucideIcons.fileText, 'Case Briefs', isActive: activeTab == 'Case Briefs', onTap: () {
                  if (activeTab != 'Case Briefs') {
                    Navigator.push(context, MaterialPageRoute(builder: (context) => const CaseBriefScreen()));
                  }
                }),
                _buildNavItem(context, LucideIcons.gavel, 'Moot Court', isActive: activeTab == 'Moot Court', onTap: () {
                  if (activeTab != 'Moot Court') {
                    Navigator.push(context, MaterialPageRoute(builder: (context) => const MootCourtScreen()));
                  }
                }),
                _buildNavItem(context, LucideIcons.bookmark, 'Saved Vault', isActive: activeTab == 'Saved Vault', onTap: () {
                  if (activeTab != 'Saved Vault') {
                    Navigator.push(context, MaterialPageRoute(builder: (context) => const SavedVaultScreen()));
                  }
                }),
              ],
            )
          else
            IconButton(
              icon: const Icon(Icons.menu, color: Colors.white),
              onPressed: () {},
            ),
        ],
      ),
    );
  }

  Widget _buildNavItem(BuildContext context, IconData icon, String title, {bool isActive = false, VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Icon(icon, size: 16, color: isActive ? AppTheme.goldAccent : Colors.white70),
            const SizedBox(width: 6),
            Text(
              title,
              style: TextStyle(
                color: isActive ? AppTheme.goldAccent : Colors.white70,
                fontSize: 14,
                fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFooter(bool isWide) {
    return Column(
      children: [
        const Divider(color: AppTheme.borderSubtle, thickness: 1),
        const SizedBox(height: 16),
        Flex(
          direction: isWide ? Axis.horizontal : Axis.vertical,
          mainAxisAlignment: isWide ? MainAxisAlignment.spaceBetween : MainAxisAlignment.center,
          crossAxisAlignment: isWide ? CrossAxisAlignment.center : CrossAxisAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(LucideIcons.scale, size: 14, color: AppTheme.goldAccent.withValues(alpha: 0.8)),
                const SizedBox(width: 8),
                const Text(
                  'Law Student Study Companion - Islamic Republic of Pakistan Constitutional AI',
                  style: TextStyle(color: AppTheme.navyDark, fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            if (!isWide) const SizedBox(height: 12),
            const Text(
              'PPC • CrPC • CPC',
              style: TextStyle(color: Colors.black38, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.5),
            ),
          ],
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}
