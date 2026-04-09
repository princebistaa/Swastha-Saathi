// lib/screens/dashboards/doctor_dashboard.dart

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:swastha_saathi/screens/auth/login_screen.dart';
import '../../main.dart';
import '../../utils/app_helpers.dart';
import 'prescribe_medicine.dart'; // ← PrescribeTab now lives here

const _kPrimary = Color(0xFF33B0F4);
const _kRadius  = 16.0;

String _dateOnly(DateTime d) {
  final m   = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '${d.year}-$m-$day';
}

// =============================================================================
// DOCTOR DASHBOARD (shell)
// =============================================================================

class DoctorDashboard extends StatefulWidget {
  const DoctorDashboard({super.key});
  @override
  State<DoctorDashboard> createState() => _DoctorDashboardState();
}

class _DoctorDashboardState extends State<DoctorDashboard> {
  int    _currentIndex = 0;
  String _name         = '';
  String _displayId    = '';
  bool   _profileLoaded = false;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    try {
      final uid  = supabase.auth.currentUser!.id;
      final data = await supabase
          .from('profiles')
          .select('name, display_id')
          .eq('id', uid)
          .single();

      final dbName   = (data['name'] as String?)?.trim() ?? '';
      final metaName = (supabase.auth.currentUser!.userMetadata?['name']
              as String?)?.trim() ?? '';
      final resolved = dbName.isNotEmpty ? dbName : metaName;

      if (dbName.isEmpty && metaName.isNotEmpty) {
        supabase.from('profiles').update({'name': metaName}).eq('id', uid)
            .then((_) {}).catchError((_) {});
      }
      if (mounted) setState(() {
        _name          = resolved.isNotEmpty ? resolved : 'Doctor';
        _displayId     = (data['display_id'] as String?) ?? '';
        _profileLoaded = true;
      });
    } catch (_) {
      final meta = (supabase.auth.currentUser!.userMetadata?['name']
              as String?)?.trim() ?? '';
      if (mounted) setState(() {
        _name          = meta.isNotEmpty ? meta : 'Doctor';
        _profileLoaded = true;
      });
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
              activeColor: _kPrimary,
              onChanged: (val) => themeNotifier.value =
                  val ? ThemeMode.dark : ThemeMode.light,
            ),
          ),
          const Divider(height: 1),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.logout_rounded, color: Colors.red),
            title: const Text('Sign Out',
                style: TextStyle(
                    color: Colors.red, fontWeight: FontWeight.w600)),
            onTap: () async {
              Navigator.pop(context);
              try { await supabase.auth.signOut(); } catch (_) {}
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
        name: _name,
        displayId: _displayId,
        profileLoaded: _profileLoaded,
      ),
      const PrescribeTab(),       // ← from prescribe_medicine.dart
      const DoctorPatientsTab(),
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
        indicatorColor: _kPrimary.withOpacity(0.15),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded, color: _kPrimary),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.edit_note_outlined),
            selectedIcon: Icon(Icons.edit_note_rounded, color: _kPrimary),
            label: 'Prescribe',
          ),
          NavigationDestination(
            icon: Icon(Icons.people_outline_rounded),
            selectedIcon: Icon(Icons.people_rounded, color: _kPrimary),
            label: 'Patients',
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// TAB 1 — DOCTOR HOME
// =============================================================================

class DoctorHomeTab extends StatefulWidget {
  final String name;
  final String displayId;
  final bool   profileLoaded;

  const DoctorHomeTab({
    super.key,
    required this.name,
    required this.displayId,
    required this.profileLoaded,
  });

  @override
  State<DoctorHomeTab> createState() => _DoctorHomeTabState();
}

class _DoctorHomeTabState extends State<DoctorHomeTab> {
  bool _loading     = true;
  int  _totalPx     = 0;
  int  _atRiskCount = 0;
  List<Map<String, dynamic>> _atRisk = [];

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final doctorId = supabase.auth.currentUser!.id;
      final today    = _dateOnly(DateTime.now());

      final prescriptions = List<Map<String, dynamic>>.from(
        await supabase
            .from('prescriptions')
            .select('id, patient_id')
            .eq('doctor_id', doctorId)
            .eq('is_active', true),
      );

      final totalPx = prescriptions.length;

      if (prescriptions.isEmpty) {
        if (mounted) setState(() {
          _totalPx = 0; _atRisk = []; _loading = false;
        });
        return;
      }

      final prescriptionIds =
          prescriptions.map((p) => p['id'] as String).toList();

      final unticked = List<Map<String, dynamic>>.from(
        await supabase
            .from('dosage_logs')
            .select('patient_id')
            .inFilter('prescription_id', prescriptionIds)
            .eq('scheduled_date', today)
            .eq('is_taken', false),
      );

      final patientIds = unticked
          .map((l) => l['patient_id'] as String)
          .toSet()
          .take(5)
          .toList();

      if (patientIds.isEmpty) {
        if (mounted) setState(() {
          _totalPx = totalPx; _atRiskCount = 0; _atRisk = []; _loading = false;
        });
        return;
      }

      final patients = List<Map<String, dynamic>>.from(
        await supabase
            .from('profiles')
            .select('id, name, display_id')
            .inFilter('id', patientIds),
      );

      if (mounted) setState(() {
        _totalPx     = totalPx;
        _atRiskCount = patients.length;
        _atRisk      = patients;
        _loading     = false;
      });
    } on PostgrestException catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        AppSnackBar.showError(context, e.message);
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted  = Theme.of(context).textTheme.bodySmall?.color;

    return RefreshIndicator(
      color: _kPrimary,
      onRefresh: _load,
      child: ListView(
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          const SizedBox(height: 16),
          _DoctorHeaderCard(
            name: widget.name,
            displayId: widget.displayId,
            profileLoaded: widget.profileLoaded,
            totalPx: _totalPx,
            atRiskCount: _atRiskCount,
          ),
          const SizedBox(height: 22),

          const Text('Patients At Risk Today',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),

          if (_loading)
            ..._skeletonList(isDark)
          else if (_atRisk.isEmpty)
            _AllClearCard(isDark: isDark)
          else
            ..._atRisk.map(
                (p) => _AtRiskCard(patient: p, isDark: isDark, muted: muted)),
        ],
      ),
    );
  }

  List<Widget> _skeletonList(bool isDark) => List.generate(
        3,
        (_) => Container(
          margin: const EdgeInsets.only(bottom: 12),
          height: 72,
          decoration: BoxDecoration(
            color: isDark
                ? const Color(0xFF1F2937)
                : const Color(0xFFE5E7EB),
            borderRadius: BorderRadius.circular(_kRadius),
          ),
        ),
      );
}

// =============================================================================
// DOCTOR HEADER CARD
// =============================================================================

class _DoctorHeaderCard extends StatelessWidget {
  final String name;
  final String displayId;
  final bool   profileLoaded;
  final int    totalPx;
  final int    atRiskCount;

  const _DoctorHeaderCard({
    required this.name,
    required this.displayId,
    required this.profileLoaded,
    required this.totalPx,
    required this.atRiskCount,
  });

  @override
  Widget build(BuildContext context) {
    final hour     = DateTime.now().hour;
    final greeting = hour < 12
        ? '🌤 Good Morning'
        : hour < 17 ? '☀️ Good Afternoon' : '🌙 Good Evening';

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
            colors: [Color(0xFF1A9CD8), _kPrimary],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(_kRadius + 4),
        boxShadow: [
          BoxShadow(
              color: _kPrimary.withOpacity(0.40),
              blurRadius: 20,
              offset: const Offset(0, 8)),
        ],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(greeting,
            style: TextStyle(
                color: Colors.white.withOpacity(0.85),
                fontSize: 14,
                fontWeight: FontWeight.w500)),
        const SizedBox(height: 8),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 400),
          child: profileLoaded
              ? Text('Dr. $name',
                  key: const ValueKey('name_loaded'),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5))
              : Container(
                  key: const ValueKey('name_loading'),
                  height: 28, width: 200,
                  decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(6))),
        ),
        const SizedBox(height: 6),
        if (displayId.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.18),
                borderRadius: BorderRadius.circular(20)),
            child: Text(displayId,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.5)),
          ),
        const SizedBox(height: 20),
        Row(children: [
          _StatChip(
              icon: Icons.assignment_outlined,
              label: 'Active Patients',
              value: '$totalPx'),
          const SizedBox(width: 10),
          _StatChip(
              icon: Icons.warning_amber_rounded,
              label: 'At Risk',
              value: '$atRiskCount',
              isAlert: atRiskCount > 0),
        ]),
      ]),
    );
  }
}

class _StatChip extends StatelessWidget {
  final IconData icon;
  final String   label;
  final String   value;
  final bool     isAlert;

  const _StatChip({
    required this.icon,
    required this.label,
    required this.value,
    this.isAlert = false,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
            color: Colors.white.withOpacity(isAlert ? 0.22 : 0.15),
            borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Icon(icon, color: Colors.white, size: 18),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(value,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800)),
            Text(label,
                style: TextStyle(
                    color: Colors.white.withOpacity(0.8), fontSize: 11)),
          ]),
        ]),
      ),
    );
  }
}

// =============================================================================
// AT-RISK CARD
// =============================================================================

class _AtRiskCard extends StatelessWidget {
  final Map<String, dynamic> patient;
  final bool   isDark;
  final Color? muted;
  const _AtRiskCard(
      {required this.patient, required this.isDark, this.muted});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C1208) : const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(_kRadius),
        border: Border.all(
            color: isDark
                ? const Color(0xFF431407)
                : const Color(0xFFFED7AA)),
      ),
      child: Row(children: [
        Container(
          width: 42, height: 42,
          decoration: BoxDecoration(
              color: const Color(0xFFEA580C).withOpacity(0.12),
              borderRadius: BorderRadius.circular(12)),
          child: const Icon(Icons.person_rounded,
              color: Color(0xFFEA580C), size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(patient['name'] ?? 'Patient',
              style: const TextStyle(
                  fontWeight: FontWeight.w600, fontSize: 15)),
          Text(patient['display_id'] ?? '',
              style: TextStyle(fontSize: 12, color: muted)),
        ])),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
              color: const Color(0xFFEA580C).withOpacity(0.12),
              borderRadius: BorderRadius.circular(20)),
          child: const Text('Missed dose',
              style: TextStyle(
                  fontSize: 12,
                  color: Color(0xFFEA580C),
                  fontWeight: FontWeight.w600)),
        ),
      ]),
    );
  }
}

class _AllClearCard extends StatelessWidget {
  final bool isDark;
  const _AllClearCard({required this.isDark});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0D1B12) : const Color(0xFFF0FFF4),
        borderRadius: BorderRadius.circular(_kRadius),
        border:
            Border.all(color: const Color(0xFF16A34A).withOpacity(0.3)),
      ),
      child: Column(children: [
        Container(
          width: 72, height: 72,
          decoration: BoxDecoration(
              color: const Color(0xFF16A34A).withOpacity(0.12),
              shape: BoxShape.circle),
          child: const Icon(Icons.check_circle_rounded,
              color: Color(0xFF16A34A), size: 40),
        ),
        const SizedBox(height: 16),
        const Text('All Patients On Track!',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Text('No missed doses reported today.',
            style: TextStyle(color: Colors.grey.shade500, fontSize: 13),
            textAlign: TextAlign.center),
      ]),
    );
  }
}

// =============================================================================
// TAB 3 — PATIENTS
// =============================================================================

class DoctorPatientsTab extends StatefulWidget {
  const DoctorPatientsTab({super.key});
  @override
  State<DoctorPatientsTab> createState() => _DoctorPatientsTabState();
}

class _DoctorPatientsTabState extends State<DoctorPatientsTab> {
  bool _loading = true;
  List<Map<String, dynamic>> _all      = [];
  List<Map<String, dynamic>> _filtered = [];
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
    _searchCtrl.addListener(_filter);
  }

  @override
  void dispose() { _searchCtrl.dispose(); super.dispose(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final doctorId    = supabase.auth.currentUser!.id;
      final prescriptions = List<Map<String, dynamic>>.from(
        await supabase
            .from('prescriptions')
            .select('patient_id')
            .eq('doctor_id', doctorId),
      );

      final ids = prescriptions
          .map((p) => p['patient_id'] as String)
          .toSet()
          .toList();

      if (ids.isEmpty) {
        if (mounted) setState(() {
          _all = []; _filtered = []; _loading = false;
        });
        return;
      }

      final patients = List<Map<String, dynamic>>.from(
        await supabase
            .from('profiles')
            .select('id, name, display_id, email')
            .inFilter('id', ids)
            .order('name'),
      );

      if (mounted) setState(() {
        _all = patients; _filtered = patients; _loading = false;
      });
    } on PostgrestException catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        AppSnackBar.showError(context, e.message);
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _filter() {
    final q = _searchCtrl.text.toLowerCase();
    setState(() {
      _filtered = _all.where((p) {
        final n  = (p['name'] ?? '').toString().toLowerCase();
        final id = (p['display_id'] ?? '').toString().toLowerCase();
        return n.contains(q) || id.contains(q);
      }).toList();
    });
  }

  void _openHistory(Map<String, dynamic> patient) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
          borderRadius:
              BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _PatientHistorySheet(
        patientId: patient['id'] as String,
        name: patient['name'] as String? ?? 'Patient',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodySmall?.color;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: TextField(
          controller: _searchCtrl,
          decoration: InputDecoration(
            hintText: 'Search by name or patient ID…',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _searchCtrl.text.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.clear_rounded),
                    onPressed: () { _searchCtrl.clear(); _filter(); })
                : null,
          ),
        ),
      ),
      Expanded(
        child: _loading
            ? const Center(
                child: CircularProgressIndicator(color: _kPrimary))
            : _filtered.isEmpty
                ? Center(
                    child: Text(
                    _all.isEmpty
                        ? 'No patients yet.\nCreate a prescription first.'
                        : 'No results for "${_searchCtrl.text}".',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: muted),
                  ))
                : RefreshIndicator(
                    color: _kPrimary,
                    onRefresh: _load,
                    child: ListView.separated(
                      physics: const ClampingScrollPhysics(),
                      padding: const EdgeInsets.all(16),
                      itemCount: _filtered.length,
                      separatorBuilder: (_, __) =>
                          const SizedBox(height: 10),
                      itemBuilder: (_, i) {
                        final p = _filtered[i];
                        return ListTile(
                          onTap: () => _openHistory(p),
                          shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(14)),
                          tileColor: Theme.of(context).brightness ==
                                  Brightness.dark
                              ? const Color(0xFF111827)
                              : Colors.grey.shade50,
                          leading: CircleAvatar(
                            backgroundColor:
                                _kPrimary.withOpacity(0.15),
                            child: Text(
                              (p['name'] ?? 'P')
                                  .substring(0, 1)
                                  .toUpperCase(),
                              style: const TextStyle(
                                  color: _kPrimary,
                                  fontWeight: FontWeight.w700),
                            ),
                          ),
                          title: Text(p['name'] ?? 'Patient',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600)),
                          subtitle: Text(p['display_id'] ?? '',
                              style: TextStyle(
                                  fontSize: 12, color: muted)),
                          trailing: const Icon(
                              Icons.chevron_right_rounded,
                              color: _kPrimary),
                        );
                      },
                    ),
                  ),
      ),
    ]);
  }
}

// =============================================================================
// PATIENT HISTORY SHEET
// =============================================================================

class _PatientHistorySheet extends StatefulWidget {
  final String patientId;
  final String name;
  const _PatientHistorySheet(
      {required this.patientId, required this.name});
  @override
  State<_PatientHistorySheet> createState() =>
      _PatientHistorySheetState();
}

class _PatientHistorySheetState extends State<_PatientHistorySheet> {
  bool _loading = true;
  List<Map<String, dynamic>> _prescriptions = [];

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    try {
      final doctorId = supabase.auth.currentUser!.id;
      final rows = List<Map<String, dynamic>>.from(
        await supabase
            .from('prescriptions')
            .select(
                'illness_name, medicine_name, dosage, frequency, '
                'duration_days, start_date, is_active')
            .eq('patient_id', widget.patientId)
            .eq('doctor_id', doctorId)
            .order('created_at', ascending: false),
      );
      if (mounted) setState(() {
        _prescriptions = rows; _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted  = Theme.of(context).textTheme.bodySmall?.color;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.92,
      builder: (_, scrollCtrl) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
          Text(widget.name,
              style: const TextStyle(
                  fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text('Prescriptions from you',
              style: TextStyle(fontSize: 13, color: muted)),
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const Center(
                    child:
                        CircularProgressIndicator(color: _kPrimary))
                : _prescriptions.isEmpty
                    ? Center(
                        child: Text('No prescriptions found.',
                            style: TextStyle(color: muted)))
                    : ListView.separated(
                      physics: const ClampingScrollPhysics(),
                        controller: scrollCtrl,
                        itemCount: _prescriptions.length,
                        separatorBuilder: (_, __) =>
                            const SizedBox(height: 12),
                        itemBuilder: (_, i) {
                          final p      = _prescriptions[i];
                          final active = p['is_active'] == true;
                          return Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF111827)
                                  : Colors.grey.shade50,
                              borderRadius:
                                  BorderRadius.circular(14),
                            ),
                            child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                children: [
                              Row(children: [
                                Expanded(
                                    child: Text(
                                        p['illness_name'] ?? 'Illness',
                                        style: const TextStyle(
                                            fontWeight:
                                                FontWeight.w700))),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: active
                                        ? const Color(0xFFDCFCE7)
                                        : isDark
                                            ? const Color(0xFF1F2937)
                                            : Colors.grey.shade200,
                                    borderRadius:
                                        BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                      active ? 'Active' : 'Completed',
                                      style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: active
                                              ? const Color(0xFF15803D)
                                              : Colors.grey.shade600)),
                                ),
                              ]),
                              const SizedBox(height: 8),
                              Text(
                                  '${p['medicine_name']} — ${p['dosage']}'),
                              Text(
                                  '${p['frequency']} × ${p['duration_days']} days'),
                              const SizedBox(height: 4),
                              Text(
                                  'Started: ${p['start_date'] ?? '-'}',
                                  style: TextStyle(
                                      fontSize: 12, color: muted)),
                            ]),
                          );
                        },
                      ),
          ),
        ]),
      ),
    );
  }
}
