import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'dashboard_screen.dart';
import 'theme/app_theme.dart';
import 'providers/vault_provider.dart';

void main() {
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => VaultProvider()),
      ],
      child: const LscApp(),
    ),
  );
}

class LscApp extends StatelessWidget {
  const LscApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Law Student Companion',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: const DashboardScreen(),
    );
  }
}