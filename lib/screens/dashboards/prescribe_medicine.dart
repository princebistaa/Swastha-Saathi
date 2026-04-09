// lib/screens/dashboards/prescribe_medicine.dart
//
// Doctor's Prescribe Tab — no time fields at all.
// Doctor fills: patient, illness, medicine, dosage, frequency, duration.
// On submit: creates prescription + ONE initial dosage_log (dose #1)
// which is visible to the patient as "Take when ready".

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../main.dart';
import '../../utils/app_helpers.dart';

const _kRadius  = 15.0;
const _kPrimary = Color(0xFF33B0F4);

const _frequencyOptions = [
  'Once daily',
  'Twice daily',
  'Three times daily',
  'Four times daily',
  'As needed',
];

// ─────────────────────────────────────────────────────────────────────────────
// MEDICINE ROW DATA — only the essentials, no time fields
// ─────────────────────────────────────────────────────────────────────────────

class _MedicineRowData {
  final nameController     = TextEditingController();
  final dosageController   = TextEditingController();
  final durationController = TextEditingController();
  String frequency = 'Once daily';

  void dispose() {
    nameController.dispose();
    dosageController.dispose();
    durationController.dispose();
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// PRESCRIBE TAB
// ─────────────────────────────────────────────────────────────────────────────

class PrescribeTab extends StatefulWidget {
  const PrescribeTab({super.key});
  @override
  State<PrescribeTab> createState() => _PrescribeTabState();
}

class _PrescribeTabState extends State<PrescribeTab> {
  final _formKey       = GlobalKey<FormState>();
  final _patientIdCtrl = TextEditingController();
  final _illnessCtrl   = TextEditingController();

  DateTime _startDate  = DateTime.now();
  bool     _submitting = false;

  final List<_MedicineRowData> _rows = [_MedicineRowData()];

  @override
  void dispose() {
    _patientIdCtrl.dispose();
    _illnessCtrl.dispose();
    for (final r in _rows) r.dispose();
    super.dispose();
  }

  // ── Row management ─────────────────────────────────────────────────────────
  void _addRow() => setState(() => _rows.add(_MedicineRowData()));

  void _removeRow(int i) {
    if (_rows.length == 1) {
      AppSnackBar.showInfo(context, 'At least one medicine is required.');
      return;
    }
    setState(() { _rows[i].dispose(); _rows.removeAt(i); });
  }

  void _resetForm() {
    _patientIdCtrl.clear();
    _illnessCtrl.clear();
    setState(() {
      for (final r in _rows) r.dispose();
      _rows..clear()..add(_MedicineRowData());
      _startDate = DateTime.now();
    });
  }

  // ── Date picker ────────────────────────────────────────────────────────────
  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
            colorScheme:
                Theme.of(ctx).colorScheme.copyWith(primary: _kPrimary)),
        child: child!,
      ),
    );
    if (picked != null) setState(() => _startDate = picked);
  }

  // ── Submit ─────────────────────────────────────────────────────────────────
  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _submitting = true);

    try {
      final doctorId  = supabase.auth.currentUser!.id;
      final rawId     = _patientIdCtrl.text.trim().toUpperCase();
      final displayId = rawId.startsWith('#') ? rawId : '#$rawId';

      // 1. Look up patient ───────────────────────────────────────────────────
      final patient = await supabase
          .from('profiles')
          .select('id, name, role')
          .eq('display_id', displayId)
          .eq('role', 'patient')
          .maybeSingle();

      if (patient == null) {
        if (!mounted) return;
        AppSnackBar.showError(context, 'Patient "$displayId" not found.');
        return;
      }
      final patientId = patient['id'] as String;

      // 2. Create each prescription + one initial dose log ───────────────────
      // The initial log (dose #1) is scheduled for start_date midnight.
      // Patient will tap "Take Now" whenever they're actually ready.
      for (final row in _rows) {
        final duration = int.tryParse(row.durationController.text.trim()) ?? 7;

        final result = await supabase
            .from('prescriptions')
            .insert({
              'patient_id':    patientId,
              'doctor_id':     doctorId,
              'illness_name':  _illnessCtrl.text.trim(),
              'medicine_name': row.nameController.text.trim(),
              'dosage':        row.dosageController.text.trim(),
              'frequency':     row.frequency,
              'duration_days': duration,
              'start_date':    _dateOnly(_startDate),
              'is_active':     true,
            })
            .select('id')
            .single();

        final prescriptionId = result['id'] as String;

        // Initial dose log — scheduled for start of start_date (midnight UTC).
        // The patient sees this as "ready to take" on start_date.
        final startMidnight = DateTime.utc(
            _startDate.year, _startDate.month, _startDate.day);

        await supabase.from('dosage_logs').insert({
          'prescription_id': prescriptionId,
          'patient_id':      patientId,
          'dose_number':     1,
          'scheduled_at':    startMidnight.toIso8601String(),
          'is_taken':        false,
          'is_missed':       false,
        });
      }

      if (!mounted) return;
      AppSnackBar.showSuccess(
          context, '✅ Prescription sent to ${patient['name']}!');
      _resetForm();
    } on PostgrestException catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      AppSnackBar.showError(context, 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String _dateOnly(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  // ── Build ──────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Patient & Illness ──────────────────────────────────────────
            _Card(isDark: isDark, child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sectionTitle('Patient & Illness'),
                const SizedBox(height: 16),

                _FieldLabel('Patient ID'),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _patientIdCtrl,
                  textCapitalization: TextCapitalization.characters,
                  decoration: _dec(
                      hint: 'e.g. P09451 or #P09451',
                      icon: Icons.badge_outlined),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty)
                          ? 'Patient ID is required'
                          : null,
                ),
                const SizedBox(height: 16),

                _FieldLabel('Illness / Diagnosis'),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _illnessCtrl,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: _dec(
                      hint: 'e.g. Type 2 Diabetes',
                      icon: Icons.sick_outlined),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty)
                          ? 'Illness name is required'
                          : null,
                ),
                const SizedBox(height: 16),

                _FieldLabel('Start Date'),
                const SizedBox(height: 8),
                InkWell(
                  onTap: _pickDate,
                  borderRadius: BorderRadius.circular(_kRadius),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 14),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF1F2937)
                          : Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(_kRadius),
                      border: Border.all(
                          color: isDark
                              ? const Color(0xFF374151)
                              : Colors.grey.shade300),
                    ),
                    child: Row(children: [
                      Icon(Icons.calendar_today_outlined,
                          size: 20, color: Colors.grey.shade500),
                      const SizedBox(width: 12),
                      Text(
                        '${_startDate.day}/${_startDate.month}/${_startDate.year}',
                        style: const TextStyle(fontSize: 15),
                      ),
                      const Spacer(),
                      Icon(Icons.edit_calendar_outlined,
                          size: 18, color: Colors.grey.shade500),
                    ]),
                  ),
                ),
              ],
            )),
            const SizedBox(height: 14),

            // ── Medicine Rows ──────────────────────────────────────────────
            ..._rows.asMap().entries.map((entry) {
              final i   = entry.key;
              final row = entry.value;
              return Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: _MedicineCard(
                  index: i,
                  row: row,
                  isDark: isDark,
                  canRemove: _rows.length > 1,
                  onRemove: () => _removeRow(i),
                  onFrequencyChanged: (f) =>
                      setState(() => row.frequency = f),
                ),
              );
            }),

            // ── Add Medicine ───────────────────────────────────────────────
            OutlinedButton.icon(
              onPressed: _addRow,
              icon: const Icon(Icons.add_rounded, color: _kPrimary),
              label: const Text('Add Another Medicine',
                  style: TextStyle(
                      color: _kPrimary, fontWeight: FontWeight.w600)),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                side: const BorderSide(color: _kPrimary, width: 1.5),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(_kRadius)),
              ),
            ),
            const SizedBox(height: 14),

            // ── Frequency → Interval info banner ──────────────────────────
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _kPrimary.withOpacity(0.07),
                borderRadius: BorderRadius.circular(_kRadius),
                border: Border.all(color: _kPrimary.withOpacity(0.2)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline_rounded,
                      color: _kPrimary, size: 18),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'The patient decides when to take the first dose. '
                      'Subsequent doses are auto-scheduled based on the interval.',
                      style: TextStyle(
                          fontSize: 12,
                          color: _kPrimary,
                          fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // ── Submit ─────────────────────────────────────────────────────
            ElevatedButton.icon(
              onPressed: _submitting ? null : _submit,
              icon: _submitting
                  ? const SizedBox(
                      width: 20, height: 20,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2.5))
                  : const Icon(Icons.send_rounded),
              label: Text(
                _submitting ? 'Creating...' : 'Create Prescription',
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w700),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: _kPrimary,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(54),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(_kRadius)),
                elevation: 0,
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  InputDecoration _dec({required String hint, required IconData icon}) =>
      InputDecoration(
        hintText: hint,
        prefixIcon: Icon(icon, size: 20),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(_kRadius)),
      );
}

// ─────────────────────────────────────────────────────────────────────────────
// MEDICINE CARD — name, dosage, duration, frequency only
// ─────────────────────────────────────────────────────────────────────────────

class _MedicineCard extends StatelessWidget {
  final int                  index;
  final _MedicineRowData     row;
  final bool                 isDark;
  final bool                 canRemove;
  final VoidCallback         onRemove;
  final ValueChanged<String> onFrequencyChanged;

  const _MedicineCard({
    required this.index,
    required this.row,
    required this.isDark,
    required this.canRemove,
    required this.onRemove,
    required this.onFrequencyChanged,
  });

  // Interval label shown next to frequency
  String _intervalLabel(String freq) {
    switch (freq) {
      case 'Twice daily':       return 'every 12 hrs';
      case 'Three times daily': return 'every 8 hrs';
      case 'Four times daily':  return 'every 6 hrs';
      case 'Once daily':        return 'every 24 hrs';
      default:                  return 'when needed';
    }
  }

  @override
  Widget build(BuildContext context) {
    return _Card(isDark: isDark, child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Header ──────────────────────────────────────────────────────
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: _kPrimary.withOpacity(0.12),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text('Medicine ${index + 1}',
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: _kPrimary)),
          ),
          const Spacer(),
          if (canRemove)
            GestureDetector(
              onTap: onRemove,
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                    color: Colors.red.withOpacity(0.1),
                    shape: BoxShape.circle),
                child: const Icon(Icons.remove_rounded,
                    color: Colors.red, size: 18),
              ),
            ),
        ]),
        const SizedBox(height: 16),

        // ── Name ──────────────────────────────────────────────────────
        _FieldLabel('Medicine Name'),
        const SizedBox(height: 8),
        TextFormField(
          controller: row.nameController,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            hintText: 'e.g. Metformin',
            prefixIcon: const Icon(Icons.medication_outlined, size: 20),
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(_kRadius)),
          ),
          validator: (v) =>
              (v == null || v.trim().isEmpty) ? 'Medicine name is required' : null,
        ),
        const SizedBox(height: 14),

        // ── Dosage + Duration ──────────────────────────────────────────
        Row(children: [
          Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _FieldLabel('Dosage'),
                const SizedBox(height: 8),
                TextFormField(
                  controller: row.dosageController,
                  decoration: InputDecoration(
                    hintText: '500mg',
                    prefixIcon: const Icon(Icons.science_outlined, size: 20),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(_kRadius)),
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
              ])),
          const SizedBox(width: 12),
          Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _FieldLabel('Duration (days)'),
                const SizedBox(height: 8),
                TextFormField(
                  controller: row.durationController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    hintText: '30',
                    prefixIcon: const Icon(Icons.calendar_month_outlined, size: 20),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(_kRadius)),
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return 'Required';
                    if (int.tryParse(v.trim()) == null) return 'Numbers only';
                    return null;
                  },
                ),
              ])),
        ]),
        const SizedBox(height: 14),

        // ── Frequency ─────────────────────────────────────────────────
        _FieldLabel('Frequency'),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: row.frequency,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.repeat_rounded, size: 20),
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(_kRadius)),
          ),
          borderRadius: BorderRadius.circular(_kRadius),
          items: _frequencyOptions
              .map((o) => DropdownMenuItem(value: o, child: Text(o)))
              .toList(),
          onChanged: (v) { if (v != null) onFrequencyChanged(v); },
        ),
        const SizedBox(height: 10),

        // ── Interval hint ──────────────────────────────────────────────
        Row(children: [
          const Icon(Icons.schedule_rounded, size: 14, color: _kPrimary),
          const SizedBox(width: 6),
          Text(
            'Patient-anchored · ${_intervalLabel(row.frequency)}',
            style: const TextStyle(
                fontSize: 12,
                color: _kPrimary,
                fontStyle: FontStyle.italic),
          ),
        ]),
      ],
    ));
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// SHARED WIDGETS
// ─────────────────────────────────────────────────────────────────────────────

class _Card extends StatelessWidget {
  final Widget child;
  final bool   isDark;
  const _Card({required this.child, required this.isDark});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF111827) : Colors.white,
        borderRadius: BorderRadius.circular(_kRadius + 3),
        border: Border.all(
            color: isDark
                ? const Color(0xFF1F2937)
                : const Color(0xFFE5E7EB)),
        boxShadow: isDark ? [] : [
          BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 12,
              offset: const Offset(0, 2))
        ],
      ),
      child: child,
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final String text;
  const _FieldLabel(this.text);
  @override
  Widget build(BuildContext context) {
    return Text(text,
        style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Theme.of(context).brightness == Brightness.dark
                ? Colors.white70
                : const Color(0xFF374151)));
  }
}

Widget _sectionTitle(String text) =>
    Text(text,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700));
