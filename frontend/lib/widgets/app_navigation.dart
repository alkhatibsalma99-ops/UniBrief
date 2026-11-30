import 'package:flutter/material.dart';

class AppNavigation extends StatelessWidget {
  final String selectedLanguage;
  final ValueChanged<String> onLanguageChanged;

  final VoidCallback onProjects;
  final VoidCallback onRefresh;
  final VoidCallback onHelp;
  final VoidCallback onLogout;
  final VoidCallback onDeleteAccount;

  final bool isBusy;

  const AppNavigation({
    super.key,
    required this.selectedLanguage,
    required this.onLanguageChanged,
    required this.onProjects,
    required this.onRefresh,
    required this.onHelp,
    required this.onLogout,
    required this.onDeleteAccount,
    this.isBusy = false,
  });

  // ==========================================
  // TRANSLATION
  // ==========================================

  String t(String en, String de, String ar) {
    switch (selectedLanguage) {
      case 'de':
        return de;
      case 'ar':
        return ar;
      default:
        return en;
    }
  }

  // ==========================================
  // NAVIGATION ITEM
  // ==========================================

  Widget navigationItem({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
    bool selected = false,
    bool destructive = false,
  }) {
    return ListTile(
      enabled: !isBusy,
      selected: selected,
      leading: Icon(icon, color: destructive ? Colors.red : null),
      title: Text(
        title,
        style: TextStyle(
          color: destructive ? Colors.red : null,
          fontWeight: selected ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      onTap: isBusy ? null : onTap,
    );
  }

  // ==========================================
  // LANGUAGE SELECTOR
  // ==========================================

  Widget languageSelector() {
    return ExpansionTile(
      leading: const Icon(Icons.language),
      title: Text(t('Language', 'Sprache', 'اللغة')),
      children: [
        languageItem('en', 'English'),
        languageItem('de', 'Deutsch'),
        languageItem('ar', 'العربية'),
      ],
    );
  }

  Widget languageItem(String code, String label) {
    final selected = selectedLanguage == code;

    return ListTile(
      enabled: !isBusy,
      selected: selected,
      contentPadding: const EdgeInsetsDirectional.only(start: 32, end: 16),
      title: Text(label),
      trailing: selected ? const Icon(Icons.check_circle) : null,
      onTap: isBusy ? null : () => onLanguageChanged(code),
    );
  }

  // ==========================================
  // BUILD NAVIGATION
  // ==========================================

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Material(
      color: colors.surface,
      child: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(color: colors.primaryContainer),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.school_rounded,
                    size: 42,
                    color: colors.onPrimaryContainer,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'UniBrief',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    t(
                      'Your academic workspace',
                      'Dein akademischer Arbeitsbereich',
                      'مساحة عملك الجامعية',
                    ),
                    style: TextStyle(color: colors.onPrimaryContainer),
                  ),
                ],
              ),
            ),

            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      t('WORKSPACE', 'ARBEITSBEREICH', 'مساحة العمل'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: colors.outline,
                      ),
                    ),
                  ),

                  navigationItem(
                    icon: Icons.folder_outlined,
                    title: t('My Projects', 'Meine Projekte', 'مشاريعي'),
                    selected: true,
                    onTap: onProjects,
                  ),

                  navigationItem(
                    icon: Icons.refresh,
                    title: t(
                      'Refresh Projects',
                      'Projekte aktualisieren',
                      'تحديث المشاريع',
                    ),
                    onTap: onRefresh,
                  ),

                  const Divider(height: 32),

                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      t('SETTINGS', 'EINSTELLUNGEN', 'الإعدادات'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: colors.outline,
                      ),
                    ),
                  ),

                  languageSelector(),

                  navigationItem(
                    icon: Icons.help_outline,
                    title: t(
                      'Help & Guide',
                      'Hilfe & Anleitung',
                      'المساعدة ودليل الاستخدام',
                    ),
                    onTap: onHelp,
                  ),

                  const Divider(height: 32),

                  navigationItem(
                    icon: Icons.logout,
                    title: t('Logout', 'Abmelden', 'تسجيل الخروج'),
                    onTap: onLogout,
                  ),

                  navigationItem(
                    icon: Icons.delete_forever_outlined,
                    title: t('Delete Account', 'Konto löschen', 'حذف الحساب'),
                    destructive: true,
                    onTap: onDeleteAccount,
                  ),
                ],
              ),
            ),

            const Divider(height: 1),

            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'UniBrief',
                style: TextStyle(fontSize: 12, color: colors.outline),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
