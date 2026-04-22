// Patient medical history — past prescriptions and dose logs.
//
// MedicalHistoryTab — full rich UI restored.
// Updated for new schema: dosage_times removed, total_doses calculated from
// duration_days × doseCount instead of a DB column.

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../main.dart';
import '../../../utils/app_helpers.dart';

const _kPrimary = Color(0xFF33B0F4);
const _kRadius  = 16.0;

int _doseCount(String freq) {
  final f = freq.toLowerCase().trim();
  if (f.contains('four') || f.contains('4')) return 4;
  if (f.contains('three') || f.contains('thrice') || f.contains('3')) return 3;
  if (f.contains('twice') || f.contains('2')) return 2;
  return 1;
}

// =============================================================================
// MEDICAL HISTORY TAB
// =============================================================================
class MedicalHistoryTab extends StatefulWidget {
  final ValueNotifier<int>? refreshTrigger;
  const MedicalHistoryTab({super.key, this.refreshTrigger});
  @override State<MedicalHistoryTab> createState() => _MedicalHistoryTabState();
}

class _MedicalHistoryTabState extends State<MedicalHistoryTab> {
  bool   _loading = true;
  List<_HistoryEntry> _entries = [];

  @override
  void initState() {
    super.initState();
    _load();
    widget.refreshTrigger?.addListener(_onTrigger);
  }

  @override
  void dispose() {
    widget.refreshTrigger?.removeListener(_onTrigger);
    super.dispose();
  }

  void _onTrigger() => _load();

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final uid = supabase.auth.currentUser?.id;
      if (uid == null) {
        if (mounted) setState(() => _loading = false);
        return;
      }
      final today = DateTime.now();

      // 1. All prescriptions for this patient — includes denormalized names.
      final rawRx = await supabase.from('prescriptions')
          .select('id, doctor_id, illness_name, medicine_name, dosage, frequency, '
                  'duration_days, total_doses, start_date, is_active, hospital_name, '
                  'patient_name, doctor_name, doctor_license_id')
          .eq('patient_id', uid)
          .order('start_date', ascending: false);
      final prescriptions = List<Map<String, dynamic>>.from(rawRx);

      if (prescriptions.isEmpty) {
        if (mounted) setState(() { _entries = []; _loading = false; });
        return;
      }

      // 2. Count taken/missed/pending per prescription from dosage_logs
      final rxIds  = prescriptions.map((p) => p['id'] as String).toList();
      final rawLogs = await supabase.from('dosage_logs')
          .select('prescription_id, is_taken, is_missed')
          .inFilter('prescription_id', rxIds);

      final logCounts = <String, Map<String, int>>{};
      for (final log in (rawLogs as List)) {
        final pid = log['prescription_id'] as String;
        logCounts.putIfAbsent(pid, () => {'total': 0, 'taken': 0, 'pending': 0});
        logCounts[pid]!['total'] = logCounts[pid]!['total']! + 1;
        if (log['is_taken'] == true) {
          logCounts[pid]!['taken'] = logCounts[pid]!['taken']! + 1;
        } else if (log['is_missed'] != true) {
          logCounts[pid]!['pending'] = logCounts[pid]!['pending']! + 1;
        }
      }

      // 3. Fallback: load doctor profiles only for rows without denormalized data
      final needsDocLookup = prescriptions
          .where((p) => p['doctor_name'] == null || (p['doctor_name'] as String).isEmpty)
          .toList();
      final doctorMap = <String, Map<String, dynamic>>{};
      if (needsDocLookup.isNotEmpty) {
        final docIds = needsDocLookup.map((p) => p['doctor_id'] as String).toSet().toList();
        final rawDoctors = await supabase.from('profiles')
            .select('id, name, license_id').inFilter('id', docIds);
        for (final d in (rawDoctors as List)) {
          doctorMap[d['id'] as String] = d;
        }
      }

      // 4. Build entries
      final allEntries = prescriptions.map((p) {
        final pid        = p['id'] as String;
        final counts     = logCounts[pid] ?? {'total': 0, 'taken': 0, 'pending': 0};
        final frequency  = p['frequency'] as String? ?? 'Once daily';
        final duration   = (p['duration_days'] as int?) ?? 0;
        final startDate  = DateTime.tryParse(p['start_date'] ?? '') ?? today;
        final endDate    = startDate.add(Duration(days: duration));
        final todayOnly  = DateTime(today.year, today.month, today.day);
        final pendingDoses = counts['pending']!;
        final hasLogs = counts['total']! > 0;
        final isActive = (p['is_active'] as bool?) ?? false;
        final expectedTotal = (p['total_doses'] as int?) ?? (duration * _doseCount(frequency));
        final resolvedDoses = counts['total']! - pendingDoses;
        final targetTotal =
            expectedTotal > counts['total']! ? expectedTotal : counts['total']!;

        final takenDoses = counts['taken']!;
        final missedDoses = counts['total']! - takenDoses - pendingDoses;

        final isCompleted = pendingDoses == 0 && (
            (hasLogs && resolvedDoses >= targetTotal) ||
            (hasLogs && !isActive) ||
            (!hasLogs && endDate.isBefore(todayOnly) && !isActive)
        );

        final totalDoses = targetTotal;

        // Use denormalized doctor name if available, fallback to lookup
        final dName = (p['doctor_name'] as String?)?.isNotEmpty == true
            ? p['doctor_name'] as String
            : (doctorMap[p['doctor_id']]?['name'] as String?) ?? 'Doctor';
        final dLicense = (p['doctor_license_id'] as String?)?.isNotEmpty == true
            ? p['doctor_license_id'] as String
            : (doctorMap[p['doctor_id']]?['license_id'] as String?) ?? '';

        return _HistoryEntry(
          id:              pid,
          illnessName:     p['illness_name']  ?? 'Illness',
          medicineName:    p['medicine_name'] ?? 'Medicine',
          dosage:          p['dosage']        ?? '',
          frequency:       frequency,
          durationDays:    duration,
          startDate:       startDate,
          endDate:         endDate,
          totalDoses:      totalDoses,
          takenDoses:      takenDoses,
          missedDoses:     missedDoses,
          isCompleted:     isCompleted,
          doctorName:      dName,
          doctorLicenseId: dLicense,
          hospitalName:    (p['hospital_name'] as String?) ?? '',
        );
      }).toList();

      // History should only show completed medication cycles.
      final entries = allEntries.where((e) => e.isCompleted).toList()
        ..sort((a, b) => b.endDate.compareTo(a.endDate));

      if (mounted) setState(() { _entries = entries; _loading = false; });
    } on PostgrestException catch (e) {
      debugPrint('MedicalHistory._load Postgrest error: $e');
      if (mounted) { setState(() => _loading = false); AppSnackBar.showError(context, e.message); }
    } catch (e) {
      debugPrint('MedicalHistory._load error: $e');
      if (mounted) {
        setState(() => _loading = false);
        AppSnackBar.showError(context, 'Could not load history. Pull to retry.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator(color: _kPrimary));
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return RefreshIndicator(
      color: _kPrimary,
      onRefresh: _load,
      child: _entries.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                _EmptyState(
                  icon: Icons.history_toggle_off_rounded,
                  title: 'No Completed History Yet',
                  subtitle: 'Completed prescription cycles will appear here.',
                ),
              ],
            )
          : _buildGroupedHistory(isDark),
    );
  }

  Widget _buildGroupedHistory(bool isDark) {
    final grouped = <String, List<_HistoryEntry>>{};
    for (final e in _entries) {
      grouped.putIfAbsent(e.illnessName, () => []).add(e);
    }
    final groups = grouped.entries.toList();

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
      padding: const EdgeInsets.all(16),
      itemCount: groups.fold<int>(0, (s, g) => s + 1 + g.value.length),
      itemBuilder: (_, rawIndex) {
        int cursor = 0;
        for (final group in groups) {
          if (rawIndex == cursor) {
            return Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 10),
              child: Row(children: [
                Container(
                  width: 4, height: 20,
                  decoration: BoxDecoration(
                    color: _kPrimary,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 10),
                Text(group.key,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              ]),
            );
          }
          cursor++;
          final itemIdx = rawIndex - cursor;
          if (itemIdx < group.value.length) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _HistoryCard(entry: group.value[itemIdx]),
            );
          }
          cursor += group.value.length;
        }
        return const SizedBox.shrink();
      },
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
    final adherence = entry.totalDoses == 0
        ? 0.0 : (entry.takenDoses / entry.totalDoses).clamp(0.0, 1.0);
    final progress = entry.totalDoses == 0
        ? 0.0 : ((entry.takenDoses + entry.missedDoses) / entry.totalDoses).clamp(0.0, 1.0);
    final pct      = (adherence * 100).round();

    // Status colour coding
    final Color    statusColor;
    final String   statusLabel;
    final IconData statusIcon;

    if (entry.isCompleted && pct >= 80) {
      statusColor = const Color(0xFF16A34A); statusLabel = 'Completed';      statusIcon = Icons.check_circle_rounded;
    } else {
      statusColor = const Color(0xFFEA580C); statusLabel = 'Low Adherence';  statusIcon = Icons.warning_amber_rounded;
    }

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF111827) : Colors.white,
        borderRadius: BorderRadius.circular(_kRadius),
        boxShadow: isDark ? [] : [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 16, offset: const Offset(0, 4))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

        // ── Card Header: illness name + status badge ──────────────────────
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: statusColor.withValues(alpha: 0.07),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(_kRadius)),
          ),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(entry.illnessName, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 3),
              Text(
                'Dr. ${entry.doctorName}'
                '${entry.doctorLicenseId.isNotEmpty ? '  ·  ${entry.doctorLicenseId}' : ''}'
                '${entry.hospitalName.isNotEmpty ? '  ·  ${entry.hospitalName}' : ''}',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
              ),
            ])),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(color: statusColor.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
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
                decoration: BoxDecoration(color: _kPrimary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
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
              _DoseChip(count: entry.takenDoses,  label: 'Taken',  color: const Color(0xFF16A34A)),
              const SizedBox(width: 8),
              _DoseChip(count: entry.missedDoses, label: 'Missed', color: const Color(0xFFEA580C)),
              const Spacer(),
              _DoseChip(count: entry.totalDoses,  label: 'Total',  color: Colors.grey),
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
  final int      missedDoses;
  final bool     isCompleted;
  final String   doctorName;
  final String   doctorLicenseId;
  final String   hospitalName;

  const _HistoryEntry({
    required this.id,              required this.illnessName,
    required this.medicineName,    required this.dosage,
    required this.frequency,       required this.durationDays,
    required this.startDate,       required this.endDate,
    required this.totalDoses,      required this.takenDoses,
    required this.missedDoses,     required this.isCompleted,
    required this.doctorName,      required this.doctorLicenseId,
    required this.hospitalName,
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
