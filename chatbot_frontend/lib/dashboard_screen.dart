import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:google_fonts/google_fonts.dart';
import 'theme/app_theme.dart';
import 'chat_screen.dart';
import 'case_brief_screen.dart';
import 'moot_court_screen.dart';
import 'widgets/app_layout.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width > 800;

    return AppLayout(
      activeTab: 'Home',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Welcome Banner
          _buildWelcomeBanner(isWide),
          
          const SizedBox(height: 32),
          
          // Study Modules Header
          Text(
            'Study Modules',
            style: GoogleFonts.merriweather(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: AppTheme.navyDark,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Select a learning module to begin legal research, case briefs, moot court, or exam quizzes.',
            style: TextStyle(
              fontSize: 14,
              color: Colors.grey.shade700,
            ),
          ),
          const SizedBox(height: 16),
          const Divider(color: AppTheme.borderSubtle, thickness: 1),
          const SizedBox(height: 24),
          
          // Cards Grid
          _buildCardsGrid(context, isWide),
        ],
      ),
    );
  }

  Widget _buildWelcomeBanner(bool isWide) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
      decoration: BoxDecoration(
        color: AppTheme.navyDark,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.graduationCap, size: 14, color: AppTheme.goldAccent),
                      SizedBox(width: 8),
                      Text(
                        'LLB 5-Year • Punjab University Law College, Lahore',
                        style: TextStyle(color: AppTheme.goldAccent, fontSize: 11, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Welcome, Advocate Humza Khan',
                  style: GoogleFonts.merriweather(
                    fontSize: isWide ? 28 : 22,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Your comprehensive portal for the 1973 Constitution of Pakistan, Supreme Court landmark case briefs, AI moot court training, and Bar prep quizzes.',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 14, height: 1.5),
                ),
              ],
            ),
          ),
          if (isWide) ...[
            const SizedBox(width: 40),
            ElevatedButton.icon(
              onPressed: () {},
              icon: const Icon(LucideIcons.user, size: 16, color: Colors.white),
              label: const Text('Student Profile', style: TextStyle(color: Colors.white)),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.crimsonAccent,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
          ]
        ],
      ),
    );
  }

  Widget _buildCardsGrid(BuildContext context, bool isWide) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return GridView.count(
          crossAxisCount: isWide ? 2 : 1,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 24,
          crossAxisSpacing: 24,
          childAspectRatio: isWide ? 1.8 : 1.3,
          children: [
            _buildActionCard(
              context: context,
              icon: LucideIcons.messageSquare,
              iconColor: const Color(0xFFD97757),
              tag: 'FREE CHAT',
              tagColor: const Color(0xFFFDE8E8),
              tagTextColor: const Color(0xFFC81E1E),
              title: 'AI Legal Explainer',
              description: 'Ask questions regarding constitutional articles, judicial review principles, fundamental rights, and doctrines. Every answer comes with verified statutory citations and case laws.',
              actionText: 'Open Study Chat',
              targetScreen: const ChatScreen(),
            ),
            _buildActionCard(
              context: context,
              icon: LucideIcons.fileText,
              iconColor: const Color(0xFF4B7B9E),
              tag: 'PRECEDENTS',
              tagColor: const Color(0xFFE1EFFE),
              tagTextColor: const Color(0xFF1E429F),
              title: 'Case Brief Generator',
              description: 'Generate structured 7-part legal briefs for landmark Pakistani rulings: Facts, Legal Issues, Holding, Ratio Decidendi, Constitutional Articles, and Exam Key Takeaways.',
              actionText: 'Browse & Brief Cases',
              targetScreen: const CaseBriefScreen(),
            ),
            _buildActionCard(
              context: context,
              icon: LucideIcons.gavel,
              iconColor: const Color(0xFFD4AF37),
              tag: 'ADVOCACY',
              tagColor: const Color(0xFFFEF3C7),
              tagTextColor: const Color(0xFF92400E),
              title: 'Moot Court Simulator',
              description: 'Practice oral arguments against an adversarial AI Opposing Counsel. Test your constitutional defense round-by-round and receive real-time judicial bench critiques and scores.',
              actionText: 'Enter Courtroom Arena',
              targetScreen: const MootCourtScreen(),
            ),
          ],
        );
      }
    );
  }

  Widget _buildActionCard({
    required BuildContext context,
    required IconData icon,
    required Color iconColor,
    required String tag,
    required Color tagColor,
    required Color tagTextColor,
    required String title,
    required String description,
    required String actionText,
    required Widget targetScreen,
  }) {
    return Container(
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
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            Navigator.push(context, MaterialPageRoute(builder: (context) => targetScreen));
          },
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: iconColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(icon, color: iconColor, size: 24),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: tagColor,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        tag,
                        style: TextStyle(
                          color: tagTextColor,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Text(
                  title,
                  style: GoogleFonts.merriweather(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.navyDark,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.grey.shade600,
                    height: 1.5,
                  ),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                const Spacer(),
                const Divider(color: AppTheme.borderSubtle),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      actionText,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.crimsonAccent,
                      ),
                    ),
                    const Icon(Icons.arrow_forward, size: 16, color: AppTheme.crimsonAccent),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
