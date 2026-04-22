// Doctor dashboard — home, prescribe, and patients tabs.

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:swastha_saathi/screens/auth/login_screen.dart';
import '../../../main.dart';
import '../../../utils/app_helpers.dart';
import '../../../services/notification_service.dart';
import 'prescribe_medicine.dart';

part 'doctor_home_tab.dart';
part 'doctor_patients_tab.dart';

const _kPrimary = Color(0xFF33B0F4);
const _kRadius = 16.0;

// =============================================================================
// DOCTOR DASHBOARD (shell)
// =============================================================================

class DoctorDashboard extends StatefulWidget {
  const DoctorDashboard({super.key});
  @override
  State<DoctorDashboard> createState() => _DoctorDashboardState();
}

class _DoctorDashboardState extends State<DoctorDashboard> {
  int _currentIndex = 0;
  int _badgeCount = 0;
  String _name = '';
  String _displayId = '';
  bool _profileLoaded = false;

  final _homeKey = GlobalKey<_DoctorHomeTabState>();
  final _patientsKey = GlobalKey<_DoctorPatientsTabState>();

  void _refreshAll() {
    _homeKey.currentState?._load();
    _patientsKey.currentState?._load();
  }

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final user = supabase.auth.currentUser;
    if (user == null) return;
    try {
      final uid = user.id;
      final data = await supabase
          .from('profiles')
          .select('name, license_id')
          .eq('id', uid)
          .maybeSingle();
      if (data == null) return;

      final dbName = (data['name'] as String?)?.trim() ?? '';
      final metaName = (user.userMetadata?['name'] as String?)?.trim() ?? '';
      final resolved = dbName.isNotEmpty ? dbName : metaName;

      if (dbName.isEmpty && metaName.isNotEmpty) {
        supabase
            .from('profiles')
            .update({'name': metaName})
            .eq('id', uid)
            .then((_) {})
            .catchError((_) {});
      }
      if (mounted) {
        setState(() {
          _name = resolved.isNotEmpty ? resolved : 'Doctor';
          _displayId = (data['license_id'] as String?) ?? '';
          _profileLoaded = true;
        });
      }
    } catch (_) {
      final meta = (user.userMetadata?['name'] as String?)?.trim() ?? '';
      if (mounted) {
        setState(() {
          _name = meta.isNotEmpty ? meta : 'Doctor';
          _profileLoaded = true;
        });
      }
    }
  }

  void _openSettings() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ValueListenableBuilder<ThemeMode>(
            valueListenable: themeNotifier,
            builder: (context, mode, _) => SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Dark Mode',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('Switch between light and dark theme'),
              value: mode == ThemeMode.dark,
              activeThumbColor: _kPrimary,
              onChanged: (val) =>
                  themeNotifier.value = val ? ThemeMode.dark : ThemeMode.light,
            ),
          ),
          const Divider(height: 1),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.logout_rounded, color: Colors.red),
            title: const Text('Sign Out',
                style:
                    TextStyle(color: Colors.red, fontWeight: FontWeight.w600)),
            onTap: () async {
              Navigator.pop(context);
              try {
                await supabase.auth.signOut();
              } catch (_) {}
              if (mounted) {
                Navigator.of(context).pushAndRemoveUntil(
                  PageRouteBuilder(
                    pageBuilder: (_, __, ___) => const LoginScreen(),
                    transitionsBuilder: (_, anim, __, child) =>
                        FadeTransition(opacity: anim, child: child),
                    transitionDuration: const Duration(milliseconds: 350),
                  ),
                  (_) => false,
                );
              }
            },
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tabs = [
      DoctorHomeTab(
        key: _homeKey,
        name: _name,
        displayId: _displayId,
        profileLoaded: _profileLoaded,
        onAtRiskLoaded: (count) {
          if (mounted) setState(() => _badgeCount = count);
        },
      ),
      PrescribeTab(onPrescriptionCreated: _refreshAll),
      DoctorPatientsTab(key: _patientsKey),
    ];

    return Scaffold(
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF0B1120)
          : const Color(0xFFF0F6FB),
      appBar: AppBar(
        backgroundColor: _kPrimary,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          ['Home', 'Prescribe', 'Patients'][_currentIndex],
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: _openSettings,
          ),
        ],
      ),
      body: IndexedStack(index: _currentIndex, children: tabs),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (i) => setState(() => _currentIndex = i),
        indicatorColor: _kPrimary.withValues(alpha: 0.15),
        destinations: [
          NavigationDestination(
            icon: _badgeCount > 0
                ? Badge.count(
                    count: _badgeCount,
                    backgroundColor: Colors.red,
                    child: const Icon(Icons.home_outlined))
                : const Icon(Icons.home_outlined),
            selectedIcon: _badgeCount > 0
                ? Badge.count(
                    count: _badgeCount,
                    backgroundColor: Colors.red,
                    child: const Icon(Icons.home_rounded, color: _kPrimary))
                : const Icon(Icons.home_rounded, color: _kPrimary),
            label: 'Home',
          ),
          const NavigationDestination(
            icon: Icon(Icons.edit_note_outlined),
            selectedIcon: Icon(Icons.edit_note_rounded, color: _kPrimary),
            label: 'Prescribe',
          ),
          const NavigationDestination(
            icon: Icon(Icons.people_outline_rounded),
            selectedIcon: Icon(Icons.people_rounded, color: _kPrimary),
            label: 'Patients',
          ),
        ],
      ),
    );
  }
}
