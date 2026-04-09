// lib/screens/dashboards/patient_dashboard.dart
// FIXES:
//  1. Restored 3-tab structure: Home / My Medicines / History
//  2. Overdue bug: midnight-UTC doses (newly prescribed) treated as "Ready Now"
//  3. "All doses completed" false positive: orphaned prescriptions (no log) skipped

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:swastha_saathi/screens/auth/login_screen.dart';
import '../../main.dart';
import '../../utils/app_helpers.dart';
import 'medical_history.dart';

const _kPrimary = Color(0xFF33B0F4);
const _kRadius  = 16.0;

// ── Dose state ───────────────────────────────────────────────────────────────
enum _DoseState { readyNow, waiting, overdue }

_DoseState _getDoseState(String? scheduledAtRaw) {
  if (scheduledAtRaw == null) return _DoseState.readyNow;
  final due = DateTime.parse(scheduledAtRaw).toLocal();
  // Midnight UTC = newly prescribed first dose → treat as "Ready Now"
  if (due.toUtc().hour == 0 && due.toUtc().minute == 0) return _DoseState.readyNow;
  final diff = due.difference(DateTime.now());
  if (diff.inMinutes > 30)   return _DoseState.waiting;
  if (diff.inMinutes >= -30) return _DoseState.readyNow;
  return _DoseState.overdue;
}

int _intervalHours(String freq) {
  switch (freq) {
    case 'Twice daily':       return 12;
    case 'Three times daily': return 8;
    case 'Four times daily':  return 6;
    default:                  return 24;
  }
}
int _doseCount(String freq) {
  switch (freq) {
    case 'Twice daily':       return 2;
    case 'Three times daily': return 3;
    case 'Four times daily':  return 4;
    default:                  return 1;
  }
}
String _fmt12(DateTime dt) {
  final h = dt.hour == 0 ? 12 : (dt.hour > 12 ? dt.hour - 12 : dt.hour);
  final m = dt.minute.toString().padLeft(2, '0');
  return '$h:$m ${dt.hour >= 12 ? 'PM' : 'AM'}';
}
String _humanDiff(DateTime due) {
  final diff = due.difference(DateTime.now());
  if (diff.isNegative) {
    final a = diff.abs();
    return a.inMinutes < 60 ? 'overdue by ${a.inMinutes}m' : 'overdue by ${a.inHours}h ${a.inMinutes % 60}m';
  }
  return diff.inMinutes < 60 ? 'in ${diff.inMinutes}m' : 'in ${diff.inHours}h ${diff.inMinutes % 60}m';
}

// =============================================================================
// PATIENT DASHBOARD SHELL — 3 tabs: Home / My Medicines / History
// =============================================================================
class PatientDashboard extends StatefulWidget {
  const PatientDashboard({super.key});
  @override State<PatientDashboard> createState() => _PatientDashboardState();
}

class _PatientDashboardState extends State<PatientDashboard> {
  int    _idx           = 0;
  String _name          = '';
  String _displayId     = '';
  bool   _profileLoaded = false;

  @override void initState() { super.initState(); _loadProfile(); }

  Future<void> _loadProfile() async {
    try {
      final uid  = supabase.auth.currentUser!.id;
      final data = await supabase.from('profiles').select('name, display_id').eq('id', uid).single();
      final dbName   = (data['name'] as String?)?.trim() ?? '';
      final metaName = (supabase.auth.currentUser!.userMetadata?['name'] as String?)?.trim() ?? '';
      final resolved = dbName.isNotEmpty ? dbName : metaName;
      if (dbName.isEmpty && metaName.isNotEmpty) {
        supabase.from('profiles').update({'name': metaName}).eq('id', uid).then((_) {}).catchError((_) {});
      }
      if (mounted) setState(() {
        _name = resolved.isNotEmpty ? resolved : 'Patient';
        _displayId = (data['display_id'] as String?) ?? '';
        _profileLoaded = true;
      });
    } catch (_) {
      final meta = (supabase.auth.currentUser!.userMetadata?['name'] as String?)?.trim() ?? '';
      if (mounted) setState(() { _name = meta.isNotEmpty ? meta : 'Patient'; _profileLoaded = true; });
    }
  }

  void _openSettings() {
    showModalBottomSheet(
      context: context, showDragHandle: true,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ValueListenableBuilder<ThemeMode>(
            valueListenable: themeNotifier,
            builder: (_, mode, __) => SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Dark Mode', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('Switch between light and dark theme'),
              value: mode == ThemeMode.dark, activeColor: _kPrimary,
              onChanged: (v) => themeNotifier.value = v ? ThemeMode.dark : ThemeMode.light,
            ),
          ),
          const Divider(height: 1),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.logout_rounded, color: Colors.red),
            title: const Text('Sign Out', style: TextStyle(color: Colors.red, fontWeight: FontWeight.w600)),
            onTap: () async {
              Navigator.pop(context);
              try { await supabase.auth.signOut(); } catch (_) {}
              if (mounted) Navigator.of(context).pushAndRemoveUntil(
                PageRouteBuilder(
                  pageBuilder: (_, __, ___) => const LoginScreen(),
                  transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
                  transitionDuration: const Duration(milliseconds: 350),
                ), (_) => false);
            },
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0B1120) : const Color(0xFFF0F6FB),
      appBar: AppBar(
        backgroundColor: _kPrimary, foregroundColor: Colors.white, elevation: 0,
        title: Text(['Home', 'My Medicines', 'History'][_idx], style: const TextStyle(fontWeight: FontWeight.w700)),
        actions: [IconButton(icon: const Icon(Icons.settings_outlined), tooltip: 'Settings', onPressed: _openSettings)],
      ),
      body: IndexedStack(index: _idx, children: [
        PatientHomeTab(name: _name, displayId: _displayId, profileLoaded: _profileLoaded),
        const PatientMedicinesTab(),
        const MedicalHistoryTab(),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _idx,
        onDestinationSelected: (i) => setState(() => _idx = i),
        indicatorColor: _kPrimary.withOpacity(0.15),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded, color: _kPrimary), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.medication_outlined), selectedIcon: Icon(Icons.medication_rounded, color: _kPrimary), label: 'My Medicines'),
          NavigationDestination(icon: Icon(Icons.history_outlined), selectedIcon: Icon(Icons.history_rounded, color: _kPrimary), label: 'History'),
        ],
      ),
    );
  }
}

// =============================================================================
// TAB 0 — HOME
// =============================================================================
class PatientHomeTab extends StatefulWidget {
  final String name; final String displayId; final bool profileLoaded;
  const PatientHomeTab({super.key, required this.name, required this.displayId, required this.profileLoaded});
  @override State<PatientHomeTab> createState() => _PatientHomeTabState();
}

class _PatientHomeTabState extends State<PatientHomeTab> {
  bool   _loading     = true;
  int    _totalActive = 0;
  int    _takenToday  = 0;
  List<Map<String, dynamic>> _doses = [];
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) { if (mounted) setState(() {}); });
  }
  @override void dispose() { _timer?.cancel(); super.dispose(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final uid = supabase.auth.currentUser!.id;
      final rxRaw = await supabase.from('prescriptions')
          .select('id, medicine_name, dosage, illness_name, frequency, duration_days')
          .eq('patient_id', uid).eq('is_active', true);
      final rxList = List<Map<String, dynamic>>.from(rxRaw);

      final doses = <Map<String, dynamic>>[];
      for (final rx in rxList) {
        final log = await supabase.from('dosage_logs')
            .select('id, prescription_id, dose_number, scheduled_at')
            .eq('prescription_id', rx['id']).eq('is_taken', false)
            .order('dose_number', ascending: true).limit(1).maybeSingle();
        if (log != null) doses.add({...log, ...rx});
      }

      final todayStart = DateTime.now().toLocal().copyWith(hour: 0, minute: 0, second: 0, millisecond: 0);
      final todayEnd   = todayStart.add(const Duration(days: 1));
      final takenRaw   = await supabase.from('dosage_logs').select('id')
          .eq('patient_id', uid).eq('is_taken', true)
          .gte('taken_at', todayStart.toUtc().toIso8601String())
          .lt('taken_at',  todayEnd.toUtc().toIso8601String());

      if (mounted) setState(() {
        _totalActive = rxList.length;
        _takenToday  = (takenRaw as List).length;
        _doses       = doses;
        _loading     = false;
      });
    } catch (_) { if (mounted) setState(() => _loading = false); }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return RefreshIndicator(
      color: _kPrimary, onRefresh: _load,
      child: ListView(
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          _HeaderCard(name: widget.name, displayId: widget.displayId, profileLoaded: widget.profileLoaded,
              totalActive: _totalActive, takenToday: _takenToday, isDark: isDark),
          const SizedBox(height: 22),
          Row(children: [
            const Text("Today's Medicines", style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const Spacer(),
            if (!_loading && _doses.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(color: _kPrimary.withOpacity(0.12), borderRadius: BorderRadius.circular(20)),
                child: Text('${_doses.length} pending', style: const TextStyle(fontSize: 12, color: _kPrimary, fontWeight: FontWeight.w600)),
              ),
          ]),
          const SizedBox(height: 12),
          if (_loading)
            ...List.generate(3, (_) => Container(margin: const EdgeInsets.only(bottom: 12), height: 80,
                decoration: BoxDecoration(color: isDark ? const Color(0xFF1F2937) : const Color(0xFFE5E7EB), borderRadius: BorderRadius.circular(_kRadius))))
          else if (_doses.isEmpty)
            _AllDoneCard(allDone: _totalActive > 0, isDark: isDark)
          else
            ..._doses.map((d) => _DoseCard(item: d, isDark: isDark, onTaken: _load)),
        ],
      ),
    );
  }
}

// =============================================================================
// TAB 1 — MY MEDICINES
// =============================================================================
class PatientMedicinesTab extends StatefulWidget {
  const PatientMedicinesTab({super.key});
  @override State<PatientMedicinesTab> createState() => _PatientMedicinesTabState();
}

class _PatientMedicinesTabState extends State<PatientMedicinesTab> {
  bool   _loading = true;
  List<Map<String, dynamic>> _items = [];
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) { if (mounted) setState(() {}); });
  }
  @override void dispose() { _timer?.cancel(); super.dispose(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final uid = supabase.auth.currentUser!.id;
      final rxRaw = await supabase.from('prescriptions')
          .select('id, illness_name, medicine_name, dosage, frequency, duration_days, start_date')
          .eq('patient_id', uid).eq('is_active', true).order('illness_name');
      final rxList = List<Map<String, dynamic>>.from(rxRaw);

      final items = <Map<String, dynamic>>[];
      for (final rx in rxList) {
        final log = await supabase.from('dosage_logs')
            .select('id, dose_number, scheduled_at')
            .eq('prescription_id', rx['id']).eq('is_taken', false)
            .order('dose_number', ascending: true).limit(1).maybeSingle();
        // FIX: only show prescriptions that have a pending log
        if (log != null) {
          items.add({
            'id':              log['id'],
            'prescription_id': rx['id'],
            'dose_number':     log['dose_number'],
            'scheduled_at':    log['scheduled_at'],
            'medicine_name':   rx['medicine_name'],
            'dosage':          rx['dosage'],
            'illness_name':    rx['illness_name'],
            'frequency':       rx['frequency'],
            'duration_days':   rx['duration_days'],
          });
        }
      }
      if (mounted) setState(() { _items = items; _loading = false; });
    } catch (_) { if (mounted) setState(() => _loading = false); }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return RefreshIndicator(
      color: _kPrimary, onRefresh: _load,
      child: _loading
          ? const Center(child: CircularProgressIndicator(color: _kPrimary))
          : _items.isEmpty
              ? const _EmptyState(icon: Icons.medication_outlined, title: 'No Active Medicines',
                  subtitle: 'Your current prescriptions will appear here.')
              : ListView.builder(
                physics: const ClampingScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  itemCount: _items.length,
                  itemBuilder: (_, i) => _DoseCard(item: _items[i], isDark: isDark, onTaken: _load),
                ),
    );
  }
}

// =============================================================================
// SHARED DOSE CARD (used by both Home and My Medicines tabs)
// =============================================================================
class _DoseCard extends StatelessWidget {
  final Map<String, dynamic> item;
  final bool         isDark;
  final VoidCallback onTaken;
  const _DoseCard({required this.item, required this.isDark, required this.onTaken});

  @override
  Widget build(BuildContext context) {
    final scheduledAt  = item['scheduled_at'] as String?;
    final state        = _getDoseState(scheduledAt);
    final frequency    = item['frequency']    as String? ?? 'Once daily';
    final durationDays = item['duration_days'] as int?   ?? 1;
    final totalDoses   = durationDays * _doseCount(frequency);
    final currentDose  = item['dose_number']  as int?   ?? 1;
    final intervalHrs  = _intervalHours(frequency);
    final due          = scheduledAt != null ? DateTime.parse(scheduledAt).toLocal() : null;

    Color    stateColor;
    IconData stateIcon;
    String   stateText;
    switch (state) {
      case _DoseState.overdue:
        stateColor = Colors.orange; stateIcon = Icons.warning_amber_rounded;
        stateText  = due != null ? 'Overdue! Was due at ${_fmt12(due)}' : 'Overdue!';
        break;
      case _DoseState.waiting:
        stateColor = Colors.grey;   stateIcon = Icons.schedule_rounded;
        stateText  = due != null ? 'Next dose ${_humanDiff(due)} · ${_fmt12(due)}' : 'Scheduled';
        break;
      default:
        stateColor = _kPrimary;     stateIcon = Icons.medication_rounded;
        stateText  = 'Ready to take now';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF111827) : Colors.white,
        borderRadius: BorderRadius.circular(_kRadius),
        boxShadow: isDark ? [] : [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 14, offset: const Offset(0, 3))],
      ),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
          child: Row(children: [
            Container(width: 44, height: 44,
              decoration: BoxDecoration(color: _kPrimary.withOpacity(0.1), borderRadius: BorderRadius.circular(12)),
              child: const Icon(Icons.medication_rounded, color: _kPrimary, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item['medicine_name'] ?? 'Medicine', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              Text('${item['dosage'] ?? ''} · ${item['illness_name'] ?? ''}', style: TextStyle(fontSize: 13, color: Colors.grey.shade500)),
            ])),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: _kPrimary.withOpacity(0.1), borderRadius: BorderRadius.circular(20)),
              child: Text('Dose $currentDose/$totalDoses', style: const TextStyle(fontSize: 11, color: _kPrimary, fontWeight: FontWeight.w700)),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 2),
          child: Row(children: [
            Icon(stateIcon, size: 15, color: stateColor), const SizedBox(width: 6),
            Expanded(child: Text(stateText, style: TextStyle(fontSize: 13, color: stateColor, fontWeight: FontWeight.w600))),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: Align(alignment: Alignment.centerLeft,
              child: Text('$frequency · $durationDays days · every ${intervalHrs}h interval',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade400))),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          child: SizedBox(
            width: double.infinity,
            child: state == _DoseState.waiting
                ? OutlinedButton.icon(
                    onPressed: () => _take(context),
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.grey, side: const BorderSide(color: Colors.grey),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)), padding: const EdgeInsets.symmetric(vertical: 12)),
                    icon: const Icon(Icons.schedule_rounded, size: 20),
                    label: const Text('Take Early', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  )
                : ElevatedButton.icon(
                    onPressed: () => _take(context),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: state == _DoseState.overdue ? Colors.orange : _kPrimary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(vertical: 12)),
                    icon: const Icon(Icons.check_circle_outline, size: 20),
                    label: const Text('Take Now', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  ),
          ),
        ),
      ]),
    );
  }

  Future<void> _take(BuildContext context) async {
    final logId          = item['id']              as String;
    final prescriptionId = item['prescription_id'] as String;
    final frequency      = item['frequency']       as String? ?? 'Once daily';
    final durationDays   = item['duration_days']   as int?    ?? 1;
    final currentDose    = item['dose_number']     as int?    ?? 1;
    final totalDoses     = durationDays * _doseCount(frequency);
    final intervalHrs    = _intervalHours(frequency);
    final now            = DateTime.now().toUtc();

    try {
      await supabase.from('dosage_logs').update({'is_taken': true, 'taken_at': now.toIso8601String()}).eq('id', logId);

      if (currentDose < totalDoses) {
        await supabase.from('dosage_logs').insert({
          'prescription_id': prescriptionId,
          'patient_id':      supabase.auth.currentUser!.id,
          'dose_number':     currentDose + 1,
          'scheduled_at':    now.add(Duration(hours: intervalHrs)).toIso8601String(),
          'is_taken':        false,
          'is_missed':       false,
        });
      } else {
        await supabase.from('prescriptions').update({'is_active': false}).eq('id', prescriptionId);
      }

      if (context.mounted) {
        AppSnackBar.showSuccess(context,
            currentDose < totalDoses ? '✅ Dose $currentDose/$totalDoses taken!' : '🎉 All doses completed!');
        onTaken();
      }
    } on PostgrestException catch (e) {
      if (context.mounted) AppSnackBar.showError(context, e.message);
    }
  }
}

// =============================================================================
// HEADER CARD
// =============================================================================
class _HeaderCard extends StatelessWidget {
  final String name; final String displayId; final bool profileLoaded;
  final int totalActive; final int takenToday; final bool isDark;
  const _HeaderCard({required this.name, required this.displayId, required this.profileLoaded,
      required this.totalActive, required this.takenToday, required this.isDark});

  @override
  Widget build(BuildContext context) {
    final hour     = DateTime.now().hour;
    final greeting = hour < 12 ? '🌤 Good Morning' : hour < 17 ? '☀️ Good Afternoon' : '🌙 Good Evening';
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFF1A9CD8), _kPrimary], begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(_kRadius + 4),
        boxShadow: [BoxShadow(color: _kPrimary.withOpacity(0.40), blurRadius: 20, offset: const Offset(0, 8))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(greeting, style: TextStyle(color: Colors.white.withOpacity(0.85), fontSize: 14, fontWeight: FontWeight.w500)),
        const SizedBox(height: 8),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 400),
          child: profileLoaded
              ? Text(name, key: const ValueKey('n'), style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.5))
              : Container(key: const ValueKey('l'), height: 28, width: 180, decoration: BoxDecoration(color: Colors.white.withOpacity(0.2), borderRadius: BorderRadius.circular(6))),
        ),
        const SizedBox(height: 6),
        if (displayId.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: Colors.white.withOpacity(0.18), borderRadius: BorderRadius.circular(20)),
            child: Text(displayId, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600, letterSpacing: 0.5)),
          ),
        const SizedBox(height: 16),
        Row(children: [
          const Icon(Icons.medication_rounded, color: Colors.white, size: 18), const SizedBox(width: 8),
          Text(
            totalActive == 0 ? 'No active medicines' : '$totalActive active medicine${totalActive == 1 ? '' : 's'}',
            style: TextStyle(color: Colors.white.withOpacity(0.9), fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ]),
      ]),
    );
  }
}

// =============================================================================
// ALL DONE CARD
// =============================================================================
class _AllDoneCard extends StatelessWidget {
  final bool allDone; final bool isDark;
  const _AllDoneCard({required this.allDone, required this.isDark});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
    decoration: BoxDecoration(
      color: isDark ? const Color(0xFF0D1B12) : const Color(0xFFF0FFF4),
      borderRadius: BorderRadius.circular(_kRadius),
      border: Border.all(color: const Color(0xFF16A34A).withOpacity(0.3)),
    ),
    child: Column(children: [
      Container(width: 72, height: 72,
        decoration: BoxDecoration(color: const Color(0xFF16A34A).withOpacity(0.12), shape: BoxShape.circle),
        child: const Icon(Icons.check_circle_rounded, color: Color(0xFF16A34A), size: 40),
      ),
      const SizedBox(height: 16),
      Text(allDone ? '🎉 All Caught Up!' : 'No Medicines Yet',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800), textAlign: TextAlign.center),
      const SizedBox(height: 8),
      Text(allDone ? 'All pending doses are taken. Stay healthy!' : "Your doctor hasn't prescribed any medicines yet.",
          style: TextStyle(color: Colors.grey.shade500, fontSize: 13, height: 1.5), textAlign: TextAlign.center),
    ]),
  );
}

// =============================================================================
// EMPTY STATE
// =============================================================================
class _EmptyState extends StatelessWidget {
  final IconData icon; final String title; final String subtitle;
  const _EmptyState({required this.icon, required this.title, required this.subtitle});
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 60),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 60, color: Colors.grey.shade300), const SizedBox(height: 18),
        Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700), textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Text(subtitle, style: TextStyle(color: Colors.grey.shade500, height: 1.5), textAlign: TextAlign.center),
      ]),
    ),
  );
}
