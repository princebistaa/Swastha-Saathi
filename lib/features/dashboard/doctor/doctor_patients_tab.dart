part of 'doctor_dashboard.dart';

class DoctorPatientsTab extends StatefulWidget {
  const DoctorPatientsTab({super.key});
  @override
  State<DoctorPatientsTab> createState() => _DoctorPatientsTabState();
}

class _DoctorPatientsTabState extends State<DoctorPatientsTab> {
  bool _loading = true;
  List<Map<String, dynamic>> _all = [];
  List<Map<String, dynamic>> _filtered = [];
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
    _searchCtrl.addListener(_filter);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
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
        await supabase.from('prescriptions').select('patient_id').eq('doctor_id', doctorId),
      );

      final ids = prescriptions.map((p) => p['patient_id'] as String).toSet().toList();
      if (ids.isEmpty) {
        if (mounted) {
          setState(() {
            _all = [];
            _filtered = [];
            _loading = false;
          });
        }
        return;
      }

      final patients = List<Map<String, dynamic>>.from(
        await supabase
            .from('profiles')
            .select('id, name, display_id, email')
            .inFilter('id', ids)
            .order('name'),
      );

      if (mounted) {
        setState(() {
          _all = patients;
          _filtered = patients;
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

  void _filter() {
    final q = _searchCtrl.text.toLowerCase();
    setState(() {
      _filtered = _all.where((p) {
        final n = (p['name'] ?? '').toString().toLowerCase();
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
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _PatientHistorySheet(
        patientId: patient['id'] as String,
        name: patient['name'] as String? ?? 'Patient',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodySmall?.color;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: TextField(
            controller: _searchCtrl,
            decoration: InputDecoration(
              hintText: 'Search by name or patient ID...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _searchCtrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded),
                      onPressed: () {
                        _searchCtrl.clear();
                        _filter();
                      },
                    )
                  : null,
            ),
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: _kPrimary))
              : RefreshIndicator(
                  color: _kPrimary,
                  onRefresh: _load,
                  child: _filtered.isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 80),
                              child: Center(
                                child: Text(
                                  _all.isEmpty
                                      ? 'No patients yet.\nCreate a prescription first.'
                                      : 'No results for "${_searchCtrl.text}".',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: muted),
                                ),
                              ),
                            ),
                          ],
                        )
                      : ListView.separated(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(16),
                          itemCount: _filtered.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (_, i) {
                          final p = _filtered[i];
                          return ListTile(
                            onTap: () => _openHistory(p),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            tileColor: Theme.of(context).brightness == Brightness.dark
                                ? const Color(0xFF111827)
                                : Colors.grey.shade50,
                            leading: CircleAvatar(
                              backgroundColor: _kPrimary.withValues(alpha: 0.15),
                              child: Text(
                                ((p['name'] as String?)?.isNotEmpty == true
                                    ? (p['name'] as String)[0]
                                    : 'P').toUpperCase(),
                                style: const TextStyle(color: _kPrimary, fontWeight: FontWeight.w700),
                              ),
                            ),
                            title: Text(
                              p['name'] ?? 'Patient',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text(
                              p['display_id'] ?? '',
                              style: TextStyle(fontSize: 12, color: muted),
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded, color: _kPrimary),
                          );
                        },
                      ),
                ),
        ),
      ],
    );
  }
}

class _PatientHistorySheet extends StatefulWidget {
  final String patientId;
  final String name;
  const _PatientHistorySheet({required this.patientId, required this.name});
  @override
  State<_PatientHistorySheet> createState() => _PatientHistorySheetState();
}

class _PatientHistorySheetState extends State<_PatientHistorySheet> {
  bool _loading = true;
  List<Map<String, dynamic>> _prescriptions = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final doctorId = supabase.auth.currentUser?.id;
      if (doctorId == null) return;
      final rows = List<Map<String, dynamic>>.from(
        await supabase
            .from('prescriptions')
            .select(
                'illness_name, medicine_name, dosage, frequency, duration_days, start_date, is_active')
            .eq('patient_id', widget.patientId)
            .eq('doctor_id', doctorId)
            .order('created_at', ascending: false),
      );
      if (mounted) {
        setState(() {
          _prescriptions = rows;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodySmall?.color;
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
            Row(children: [
              Expanded(
                child: Text(widget.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              ),
              IconButton(
                icon: const Icon(Icons.refresh_rounded, color: _kPrimary, size: 22),
                tooltip: 'Refresh',
                onPressed: () {
                  if (mounted) setState(() => _loading = true);
                  _load();
                },
              ),
            ]),
            const SizedBox(height: 4),
            Text('Prescriptions from you', style: TextStyle(fontSize: 13, color: muted)),
            const SizedBox(height: 16),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator(color: _kPrimary))
                  : _prescriptions.isEmpty
                      ? Center(child: Text('No prescriptions found.', style: TextStyle(color: muted)))
                      : ListView.separated(
                          physics: const ClampingScrollPhysics(),
                          controller: scrollCtrl,
                          itemCount: _prescriptions.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 12),
                          itemBuilder: (_, i) {
                            final p = _prescriptions[i];
                            final active = p['is_active'] == true;
                            return Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: isDark ? const Color(0xFF111827) : Colors.grey.shade50,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          p['illness_name'] ?? 'Illness',
                                          style: const TextStyle(fontWeight: FontWeight.w700),
                                        ),
                                      ),
                                      Container(
                                        padding:
                                            const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: active
                                              ? const Color(0xFFDCFCE7)
                                              : isDark
                                                  ? const Color(0xFF1F2937)
                                                  : Colors.grey.shade200,
                                          borderRadius: BorderRadius.circular(20),
                                        ),
                                        child: Text(
                                          active ? 'Active' : 'Completed',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: active
                                                ? const Color(0xFF15803D)
                                                : Colors.grey.shade600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text('${p['medicine_name']} - ${p['dosage']}'),
                                  Text('${p['frequency']} x ${p['duration_days']} days'),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Started: ${p['start_date'] ?? '-'}',
                                    style: TextStyle(fontSize: 12, color: muted),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
