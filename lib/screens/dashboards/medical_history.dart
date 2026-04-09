// lib/screens/dashboards/medical_history.dart
//
// MedicalHistoryTab — full rich UI restored.
// Updated for new schema: dosage_times removed, total_doses calculated from
// duration_days × doseCount instead of a DB column.

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../main.dart';
import '../../utils/app_helpers.dart';

const _kPrimary = Color(0xFF33B0F4);
const _kRadius  = 16.0;

int _doseCount(String freq) {
  switch (freq) {
    case 'Twice daily':       return 2;
    case 'Three times daily': return 3;
    case 'Four times daily':  return 4;
    default:                  return 1;
  }
}

// =============================================================================
// MEDICAL HISTORY TAB
// =============================================================================
class MedicalHistoryTab extends StatefulWidget {
  const MedicalHistoryTab({super.key});
  @override State<MedicalHistoryTab> createState() => _MedicalHistoryTabState();
}

class _MedicalHistoryTabState extends State<MedicalHistoryTab> {
  bool   _loading = true;
  List<_HistoryEntry> _entries = [];

  @override void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final uid   = supabase.auth.currentUser!.id;
      final today = DateTime.now();

      // 1. All prescriptions for this patient (active + completed)
      final rawRx = await supabase.from('prescriptions')
          .select('id, doctor_id, illness_name, medicine_name, dosage, frequency, duration_days, start_date, is_active')
          .eq('patient_id', uid)
          .order('start_date', ascending: false);
      final prescriptions = List<Map<String, dynamic>>.from(rawRx);

      if (prescriptions.isEmpty) {
        if (mounted) setState(() { _entries = []; _loading = false; });
        return;
      }

      // 2. Count taken doses per prescription from dosage_logs
      final rxIds  = prescriptions.map((p) => p['id'] as String).toList();
      final rawLogs = await supabase.from('dosage_logs')
          .select('prescription_id, is_taken')
          .inFilter('prescription_id', rxIds);

      final logCounts = <String, Map<String, int>>{};
      for (final log in (rawLogs as List)) {
        final pid = log['prescription_id'] as String;
        logCounts.putIfAbsent(pid, () => {'total': 0, 'taken': 0});
        logCounts[pid]!['total'] = logCounts[pid]!['total']! + 1;
        if (log['is_taken'] == true) {
          logCounts[pid]!['taken'] = logCounts[pid]!['taken']! + 1;
        }
      }

      // 3. Load doctor names
      final doctorIds = prescriptions.map((p) => p['doctor_id'] as String).toSet().toList();
      final rawDoctors = await supabase.from('profiles')
          .select('id, name').inFilter('id', doctorIds);
      final doctorMap = <String, Map<String, dynamic>>{
        for (final d in (rawDoctors as List)) d['id']: d,
      };

      // 4. Build entries
      final entries = prescriptions.map((p) {
        final pid        = p['id'] as String;
        final counts     = logCounts[pid] ?? {'total': 0, 'taken': 0};
        final doctor     = doctorMap[p['doctor_id']] ?? {};
        final frequency  = p['frequency'] as String? ?? 'Once daily';
        final duration   = (p['duration_days'] as int?) ?? 0;
        final startDate  = DateTime.tryParse(p['start_date'] ?? '') ?? today;
        final endDate    = startDate.add(Duration(days: duration));
        final todayOnly  = DateTime(today.year, today.month, today.day);
        final isCompleted = endDate.isBefore(todayOnly) || !((p['is_active'] as bool?) ?? false);

        // Calculate expected total from duration × doseCount (no DB column needed)
        final expectedTotal = duration * _doseCount(frequency);
        final takenDoses    = counts['taken']!;
        // Use log count if we have logs, else use expected
        final totalDoses    = counts['total']! > 0 ? counts['total']! : expectedTotal;

        return _HistoryEntry(
          id:           pid,
          illnessName:  p['illness_name']  ?? 'Illness',
          medicineName: p['medicine_name'] ?? 'Medicine',
          dosage:       p['dosage']        ?? '',
          frequency:    frequency,
          durationDays: duration,
          startDate:    startDate,
          endDate:      endDate,
          totalDoses:   totalDoses,
          takenDoses:   takenDoses,
          isCompleted:  isCompleted,
          doctorName:   doctor['name'] ?? 'Doctor',
        );
      }).toList();

      if (mounted) setState(() { _entries = entries; _loading = false; });
    } on PostgrestException catch (e) {
      if (mounted) { setState(() => _loading = false); AppSnackBar.showError(context, e.message); }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator(color: _kPrimary));
    if (_entries.isEmpty) return const _EmptyState(
      icon: Icons.history_toggle_off_rounded,
      title: 'No Medical History Yet',
      subtitle: 'Your completed and past prescriptions will appear here.',
    );
    return RefreshIndicator(
      color: _kPrimary, onRefresh: _load,
      child: ListView.separated(
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: _entries.length,
        separatorBuilder: (_, __) => const SizedBox(height: 14),
        itemBuilder: (_, i) => _HistoryCard(entry: _entries[i]),
      ),
    );
  }
}

// =============================================================================
// HISTORY CARD — illness header + progress bar + dose chips + doctor info
// =============================================================================
class _HistoryCard extends StatelessWidget {
  final _HistoryEntry entry;
  const _HistoryCard({required this.entry});

  @override
  Widget build(BuildContext context) {
    final isDark   = Theme.of(context).brightness == Brightness.dark;
    final progress = entry.totalDoses == 0
        ? 0.0 : (entry.takenDoses / entry.totalDoses).clamp(0.0, 1.0);
    final pct      = (progress * 100).round();

    // Status colour coding
    final Color    statusColor;
    final String   statusLabel;
    final IconData statusIcon;

    if (entry.isCompleted && pct >= 80) {
      statusColor = const Color(0xFF16A34A); statusLabel = 'Completed';   statusIcon = Icons.check_circle_rounded;
    } else if (entry.isCompleted && pct < 80) {
      statusColor = const Color(0xFFEA580C); statusLabel = 'Incomplete';  statusIcon = Icons.warning_amber_rounded;
    } else {
      statusColor = _kPrimary;               statusLabel = 'In Progress'; statusIcon = Icons.pending_rounded;
    }

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF111827) : Colors.white,
        borderRadius: BorderRadius.circular(_kRadius),
        boxShadow: isDark ? [] : [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 16, offset: const Offset(0, 4))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

        // ── Card Header: illness name + status badge ──────────────────────
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: statusColor.withOpacity(0.07),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(_kRadius)),
          ),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(entry.illnessName, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 3),
              Text('Dr. ${entry.doctorName}', style: TextStyle(fontSize: 12, color: Colors.grey.shade500)),
            ])),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(color: statusColor.withOpacity(0.12), borderRadius: BorderRadius.circular(20)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(statusIcon, size: 13, color: statusColor), const SizedBox(width: 4),
                Text(statusLabel, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: statusColor)),
              ]),
            ),
          ]),
        ),

        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

            // ── Medicine details ────────────────────────────────────────
            Row(children: [
              Container(width: 40, height: 40,
                decoration: BoxDecoration(color: _kPrimary.withOpacity(0.1), borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.medication_rounded, color: _kPrimary, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(entry.medicineName, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                Text('${entry.dosage} · ${entry.frequency}', style: TextStyle(fontSize: 13, color: Colors.grey.shade500)),
              ])),
            ]),
            const SizedBox(height: 14),

            // ── Date chips: start → end ──────────────────────────────────
            Row(children: [
              _InfoChip(icon: Icons.calendar_today_outlined, label: _fmt(entry.startDate)),
              const SizedBox(width: 8),
              const Icon(Icons.arrow_forward_rounded, size: 14, color: Colors.grey),
              const SizedBox(width: 8),
              _InfoChip(icon: Icons.event_rounded, label: _fmt(entry.endDate)),
              const Spacer(),
              _InfoChip(icon: Icons.timer_outlined, label: '${entry.durationDays}d'),
            ]),

            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 14),

            // ── Progress bar ─────────────────────────────────────────────
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              const Text('Dose Progress', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
              Text('${entry.takenDoses}/${entry.totalDoses} taken',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: statusColor)),
            ]),
            const SizedBox(height: 8),

            Stack(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: progress, minHeight: 12,
                  backgroundColor: isDark ? const Color(0xFF1F2937) : const Color(0xFFE5E7EB),
                  valueColor: AlwaysStoppedAnimation<Color>(statusColor),
                ),
              ),
              if (pct > 10)
                Positioned.fill(child: Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(padding: const EdgeInsets.only(left: 8),
                    child: Text('$pct%', style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: Colors.white)),
                  ),
                )),
            ]),
            const SizedBox(height: 10),

            // ── Dose breakdown chips ─────────────────────────────────────
            Row(children: [
              _DoseChip(count: entry.takenDoses,                        label: 'Taken',  color: const Color(0xFF16A34A)),
              const SizedBox(width: 8),
              _DoseChip(count: entry.totalDoses - entry.takenDoses,     label: 'Missed', color: const Color(0xFFEA580C)),
              const Spacer(),
              _DoseChip(count: entry.totalDoses,                        label: 'Total',  color: Colors.grey),
            ]),
          ]),
        ),
      ]),
    );
  }

  String _fmt(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

// =============================================================================
// DATA CLASS
// =============================================================================
class _HistoryEntry {
  final String   id;
  final String   illnessName;
  final String   medicineName;
  final String   dosage;
  final String   frequency;
  final int      durationDays;
  final DateTime startDate;
  final DateTime endDate;
  final int      totalDoses;
  final int      takenDoses;
  final bool     isCompleted;
  final String   doctorName;

  const _HistoryEntry({
    required this.id,          required this.illnessName,  required this.medicineName,
    required this.dosage,      required this.frequency,    required this.durationDays,
    required this.startDate,   required this.endDate,      required this.totalDoses,
    required this.takenDoses,  required this.isCompleted,  required this.doctorName,
  });
}

// =============================================================================
// MICRO-WIDGETS
// =============================================================================
class _InfoChip extends StatelessWidget {
  final IconData icon; final String label;
  const _InfoChip({required this.icon, required this.label});
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1F2937) : const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 12, color: Colors.grey), const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}

class _DoseChip extends StatelessWidget {
  final int count; final String label; final Color color;
  const _DoseChip({required this.count, required this.label, required this.color});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
    Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
    const SizedBox(width: 4),
    Text('$count $label', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color)),
  ]);
}

class _EmptyState extends StatelessWidget {
  final IconData icon; final String title; final String subtitle;
  const _EmptyState({required this.icon, required this.title, required this.subtitle});
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 60),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 64, color: Colors.grey.shade300), const SizedBox(height: 18),
        Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700), textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Text(subtitle, style: TextStyle(color: Colors.grey.shade500, height: 1.5), textAlign: TextAlign.center),
      ]),
    ),
  );
}
