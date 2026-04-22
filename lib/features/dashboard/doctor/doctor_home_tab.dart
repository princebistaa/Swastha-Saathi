part of 'doctor_dashboard.dart';

class DoctorHomeTab extends StatefulWidget {
  final String name;
  final String displayId;
  final bool profileLoaded;
  final void Function(int count) onAtRiskLoaded;

  const DoctorHomeTab({
    super.key,
    required this.name,
    required this.displayId,
    required this.profileLoaded,
    required this.onAtRiskLoaded,
  });

  @override
  State<DoctorHomeTab> createState() => _DoctorHomeTabState();
}

class _DoctorHomeTabState extends State<DoctorHomeTab> {
  bool _loading = true;
  int _totalPx = 0;
  int _atRiskCount = 0;
  List<Map<String, dynamic>> _atRisk = [];
  bool _alertShownThisSession = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final doctorId = supabase.auth.currentUser?.id;
      if (doctorId == null) {
        if (mounted) setState(() => _loading = false);
        return;
      }

      final prescriptions = List<Map<String, dynamic>>.from(
        await supabase
            .from('prescriptions')
            .select('id, patient_id')
            .eq('doctor_id', doctorId)
            .eq('is_active', true),
      );

      final distinctPatientIds =
          prescriptions.map((p) => p['patient_id'] as String).toSet();
      final totalPx = distinctPatientIds.length;

      if (prescriptions.isEmpty) {
        if (mounted) {
          widget.onAtRiskLoaded(0);
          setState(() {
            _totalPx = 0;
            _atRiskCount = 0;
            _atRisk = [];
            _loading = false;
          });
        }
        return;
      }

      final prescriptionIds =
          prescriptions.map((p) => p['id'] as String).toList();


      final allLogs = List<Map<String, dynamic>>.from(
        await supabase
            .from('dosage_logs')
            .select('prescription_id, patient_id, dose_number, is_taken, is_missed')
            .inFilter('prescription_id', prescriptionIds)
            .order('dose_number', ascending: false),
      );

      // Group logs by prescription
      final logsByRx = <String, List<Map<String, dynamic>>>{};
      for (final log in allLogs) {
        final rxId = log['prescription_id'] as String;
        logsByRx.putIfAbsent(rxId, () => []).add(log);
      }

      // Consecutive missed >= 2 means at-risk (resets on any taken dose)
      final atRiskPatientIds = <String>{};
      final patientMaxStreak = <String, int>{};

      for (final entry in logsByRx.entries) {
        final logs = entry.value;
        int streak = 0;
        for (final log in logs) {
          if (log['is_missed'] == true) {
            streak++;
          } else {
            break;
          }
        }
        if (streak >= 2) {
          final pid = logs.first['patient_id'] as String;
          atRiskPatientIds.add(pid);
          final prev = patientMaxStreak[pid] ?? 0;
          if (streak > prev) patientMaxStreak[pid] = streak;
        }
      }

      final fullAtRiskCount = atRiskPatientIds.length;

      if (atRiskPatientIds.isEmpty) {
        if (mounted) {
          setState(() {
            _totalPx = totalPx;
            _atRiskCount = 0;
            _atRisk = [];
            _loading = false;
          });
          widget.onAtRiskLoaded(0);
        }
        return;
      }

      final displayIds = atRiskPatientIds.take(10).toList();
      final patients = List<Map<String, dynamic>>.from(
        await supabase
            .from('profiles')
            .select('id, name, display_id')
            .inFilter('id', displayIds),
      );

      for (final p in patients) {
        p['consecutive_missed'] = patientMaxStreak[p['id']] ?? 0;
      }

      if (!_alertShownThisSession && fullAtRiskCount > 0) {
        _alertShownThisSession = true;
        NotificationService.instance
            .showDoctorAlert(missedCount: fullAtRiskCount)
            .catchError((_) {});
      }

      if (mounted) {
        widget.onAtRiskLoaded(fullAtRiskCount);
        setState(() {
          _totalPx = totalPx;
          _atRiskCount = fullAtRiskCount;
          _atRisk = patients;
          _loading = false;
        });
      }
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
    final muted = Theme.of(context).textTheme.bodySmall?.color;

    return RefreshIndicator(
      color: _kPrimary,
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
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
          const Text(
            'Patients At Risk Today',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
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

  List<Widget> _skeletonList(bool isDark) {
    return List.generate(
      3,
      (_) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        height: 72,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1F2937) : const Color(0xFFE5E7EB),
          borderRadius: BorderRadius.circular(_kRadius),
        ),
      ),
    );
  }
}

class _DoctorHeaderCard extends StatelessWidget {
  final String name;
  final String displayId;
  final bool profileLoaded;
  final int totalPx;
  final int atRiskCount;

  const _DoctorHeaderCard({
    required this.name,
    required this.displayId,
    required this.profileLoaded,
    required this.totalPx,
    required this.atRiskCount,
  });

  @override
  Widget build(BuildContext context) {
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good Morning'
        : hour < 17
            ? 'Good Afternoon'
            : 'Good Evening';

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1A9CD8), _kPrimary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(_kRadius + 4),
        boxShadow: [
          BoxShadow(
            color: _kPrimary.withValues(alpha: 0.40),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            greeting,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 400),
            child: profileLoaded
                ? Text(
                    'Dr. $name',
                    key: const ValueKey('name_loaded'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                    ),
                  )
                : Container(
                    key: const ValueKey('name_loading'),
                    height: 28,
                    width: 200,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
          ),
          const SizedBox(height: 6),
          if (displayId.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                displayId,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          const SizedBox(height: 20),
          Row(
            children: [
              _StatChip(
                icon: Icons.assignment_outlined,
                label: 'Active Patients',
                value: '$totalPx',
              ),
              const SizedBox(width: 10),
              _StatChip(
                icon: Icons.warning_amber_rounded,
                label: 'At Risk',
                value: '$atRiskCount',
                isAlert: atRiskCount > 0,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final bool isAlert;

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
          color: Colors.white.withValues(alpha: isAlert ? 0.22 : 0.15),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(icon, color: Colors.white, size: 18),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  label,
                  style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.8), fontSize: 11),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AtRiskCard extends StatelessWidget {
  final Map<String, dynamic> patient;
  final bool isDark;
  final Color? muted;
  const _AtRiskCard({required this.patient, required this.isDark, this.muted});

  @override
  Widget build(BuildContext context) {
    final name = (patient['name'] as String?)?.isNotEmpty == true
        ? patient['name'] as String
        : 'Patient';
    final streak = patient['consecutive_missed'] as int? ?? 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C1208) : const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(_kRadius),
        border: Border.all(
          color: isDark ? const Color(0xFF431407) : const Color(0xFFFED7AA),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0xFFEA580C).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.person_rounded,
                color: Color(0xFFEA580C), size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, fontSize: 15),
                ),
                Text(patient['display_id'] ?? '',
                    style: TextStyle(fontSize: 12, color: muted)),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFFEA580C).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              streak > 0 ? '$streak missed in a row' : 'At risk',
              style: const TextStyle(
                fontSize: 12,
                color: Color(0xFFEA580C),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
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
        border: Border.all(color: const Color(0xFF16A34A).withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: const Color(0xFF16A34A).withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.check_circle_rounded,
                color: Color(0xFF16A34A), size: 40),
          ),
          const SizedBox(height: 16),
          const Text(
            'All Patients On Track!',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            'No missed doses reported today.',
            style: TextStyle(color: Colors.grey.shade500, fontSize: 13),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
