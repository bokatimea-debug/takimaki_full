import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme.dart';
import '../widgets/branded_background.dart';

class RoleSelectScreen extends StatelessWidget {
  const RoleSelectScreen({super.key});

  Future<void> _selectRole(BuildContext context, String role) async {
    final prefs = await SharedPreferences.getInstance();
    // The role is a view of one account, not a new identity.
    for (final field in ['first_name', 'last_name']) {
      String? value;
      for (final prefix in ['registration', 'customer', 'provider']) {
        final candidate = prefs.getString('${prefix}_$field');
        if (candidate != null && candidate.trim().isNotEmpty) {
          value = candidate.trim();
          break;
        }
      }
      if (value != null) {
        for (final prefix in ['registration', 'customer', 'provider']) {
          await prefs.setString('${prefix}_$field', value);
        }
      }
    }
    await prefs.setString('active_role', role);
    await prefs.setBool('session_active', true);

    if (!context.mounted) return;
    Navigator.pushNamedAndRemoveUntil(
      context,
      role == 'provider' ? '/provider/profile' : '/customer/profile',
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: BrandedBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final largeText =
                    MediaQuery.textScalerOf(context).scale(12) > 13.2;
                final cardHeight = largeText
                    ? 190.0
                    : (constraints.maxHeight < 760 ? 162.0 : 172.0);
                return SingleChildScrollView(
                  child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionBadge(
                        icon: Icons.auto_awesome,
                        text: 'Válaszd ki a szereped',
                      ),
                      const SizedBox(height: 7),
                      Text(
                        'Miben segíthetünk?',
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'A két mód között később is bármikor válthatsz.',
                        style: TextStyle(
                          fontSize: 14,
                          color: Color(0xFF617577),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: cardHeight,
                        child: _RoleCard(
                          color: takiTeal,
                          icon: Icons.cleaning_services_rounded,
                          title: 'Munkát keresek',
                          subtitle:
                              'Fogadj megkereséseket, küldj ajánlatot és építsd a hírneved.',
                          action: 'Szolgáltatóként belépek',
                          onTap: () => _selectRole(context, 'provider'),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: cardHeight,
                        child: _RoleCard(
                          color: takiOrange,
                          icon: Icons.home_rounded,
                          title: 'Szakembert keresek',
                          subtitle:
                              'Találd meg a feladathoz illő, elérhető szolgáltatót.',
                          action: 'Megrendelőként belépek',
                          onTap: () => _selectRole(context, 'customer'),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: cardHeight,
                        child: _RoleCard(
                          color: takiTealDark,
                          icon: Icons.school_rounded,
                          title: 'Takarító Akadémia',
                          subtitle: 'Tanuld meg a professzionális apartmantakarítást – ingyenesen!',
                          action: 'Tanulás indítása',
                          onTap: () => Navigator.pushNamed(context, '/academy'),
                        ),
                      ),
                    ],
                  ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _RoleCard extends StatelessWidget {
  final Color color;
  final IconData icon;
  final String title;
  final String subtitle;
  final String action;
  final VoidCallback onTap;
  const _RoleCard({
    required this.color,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.action,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Material(
    color: color,
    elevation: 9,
    shadowColor: color.withOpacity(.3),
    borderRadius: BorderRadius.circular(28),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Stack(
        children: [
          Positioned(
            right: -22,
            top: -22,
            child: Icon(icon, size: 150, color: Colors.white.withOpacity(.12)),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(.22),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Icon(icon, color: Colors.white, size: 26),
                ),
                const Spacer(),
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, height: 1.2, fontSize: 13),
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Text(
                      action,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                    const Spacer(),
                    const Icon(
                      Icons.arrow_forward_rounded,
                      color: Colors.white,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
