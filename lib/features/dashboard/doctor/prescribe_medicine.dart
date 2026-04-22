import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../main.dart';
import '../../../utils/app_helpers.dart';

part 'prescribe/prescribe_medicine_card.dart';
part 'prescribe/prescribe_shared_widgets.dart';

const _kRadius = 15.0;
const _kPrimary = Color(0xFF33B0F4);

int _freqToDoseCount(String freq) {
  final f = freq.toLowerCase().trim();
  if (f.contains('four') || f.contains('4')) return 4;
  if (f.contains('three') || f.contains('thrice') || f.contains('3')) return 3;
  if (f.contains('twice') || f.contains('2')) return 2;
  return 1;
}

const _frequencyOptions = [
  'Once daily',
  'Twice daily',
  'Three times daily',
  'Four times daily',
];

// =============================================================================
// MEDICINE ROW DATA — only the essentials, no time fields
// =============================================================================
class _MedicineRowData {
  final nameController = TextEditingController();
  final dosageController = TextEditingController();
  final durationController = TextEditingController();
  String frequency = 'Once daily';

  void dispose() {
    nameController.dispose();
    dosageController.dispose();
    durationController.dispose();
  }
}

// =============================================================================
// PRESCRIBE TAB
// =============================================================================
class PrescribeTab extends StatefulWidget {
  final VoidCallback? onPrescriptionCreated;
  const PrescribeTab({super.key, this.onPrescriptionCreated});
  @override
  State<PrescribeTab> createState() => _PrescribeTabState();
}

class _PrescribeTabState extends State<PrescribeTab> {
  final _formKey = GlobalKey<FormState>();
  final _patientIdCtrl = TextEditingController();
  final _illnessCtrl = TextEditingController();
  final _hospitalCtrl = TextEditingController();

  DateTime _startDate = DateTime.now();
  bool _submitting = false;

  final List<_MedicineRowData> _rows = [_MedicineRowData()];

  @override
  void dispose() {
    _patientIdCtrl.dispose();
    _illnessCtrl.dispose();
    _hospitalCtrl.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  // ── Row management ──────────────────────────────────────────────────────────
  void _addRow() => setState(() => _rows.add(_MedicineRowData()));

  void _removeRow(int i) {
    if (_rows.length == 1) {
      AppSnackBar.showInfo(context, 'At least one medicine is required.');
      return;
    }
    setState(() {
      _rows[i].dispose();
      _rows.removeAt(i);
    });
  }

  void _resetForm() {
    _patientIdCtrl.clear();
    _illnessCtrl.clear();
    _hospitalCtrl.clear();
    setState(() {
      for (final r in _rows) {
        r.dispose();
      }
      _rows
        ..clear()
        ..add(_MedicineRowData());
      _startDate = DateTime.now();
    });
  }

  // ── Date picker ─────────────────────────────────────────────────────────────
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

  // ── Submit ──────────────────────────────────────────────────────────────────
  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _submitting = true);

    try {
      final doctorId = supabase.auth.currentUser?.id;
      if (doctorId == null) {
        if (mounted) AppSnackBar.showError(context, 'Not signed in.');
        return;
      }
      final rawId = _patientIdCtrl.text.trim().toUpperCase();
      final displayId = rawId.startsWith('#') ? rawId : '#$rawId';

      // 1. Look up patient ──────────────────────────────────────────────────
      final patient = await supabase
          .from('profiles')
          .select('id, name, display_id, role')
          .eq('display_id', displayId)
          .eq('role', 'patient')
          .maybeSingle();

      if (patient == null) {
        if (!mounted) return;
        AppSnackBar.showError(context, 'Patient "$displayId" not found.');
        return;
      }

      final patientId   = patient['id'] as String;
      final patientName = (patient['name'] as String?) ?? '';
      final patientDid  = (patient['display_id'] as String?) ?? '';

      // Look up doctor profile for denormalized fields
      final doctor = await supabase
          .from('profiles')
          .select('name, license_id, hospital_name')
          .eq('id', doctorId)
          .maybeSingle();
      if (doctor == null) {
        if (!mounted) return;
        AppSnackBar.showError(context, 'Doctor profile not found.');
        return;
      }
      final doctorName      = (doctor['name'] as String?) ?? '';
      final doctorLicenseId = (doctor['license_id'] as String?) ?? '';
      final doctorHospital  = (doctor['hospital_name'] as String?) ?? '';

      // 2. Create each prescription + one initial dose log ──────────────────
      for (final row in _rows) {
        final duration = int.tryParse(row.durationController.text.trim()) ?? 7;
        final medName = row.nameController.text.trim();
        final medDosage = row.dosageController.text.trim();
        final illness = _illnessCtrl.text.trim();
        final freq = row.frequency;
        final totalDoses = duration * _freqToDoseCount(freq);
        final hospitalName = _hospitalCtrl.text.trim().isNotEmpty
            ? _hospitalCtrl.text.trim()
            : doctorHospital;

        final insertedRows = List<Map<String, dynamic>>.from(
          await supabase
              .from('prescriptions')
              .insert({
                'patient_id': patientId,
                'doctor_id': doctorId,
                'patient_name': patientName,
                'patient_display_id': patientDid,
                'doctor_name': doctorName,
                'doctor_license_id': doctorLicenseId,
                'illness_name': illness,
                'medicine_name': medName,
                'dosage': medDosage,
                'frequency': freq,
                'duration_days': duration,
                'total_doses': totalDoses,
                'start_date': _dateOnly(_startDate),
                'is_active': true,
                if (hospitalName.isNotEmpty) 'hospital_name': hospitalName,
              })
              .select('id'),
        );
        if (insertedRows.isEmpty) {
          if (!mounted) return;
          AppSnackBar.showError(context, 'Could not create prescription.');
          return;
        }

        final prescriptionId = insertedRows.first['id'] as String;

        final startLocal = DateTime(
            _startDate.year, _startDate.month, _startDate.day);
        final now = DateTime.now();
        final firstDoseAt = startLocal.isBefore(now)
            ? now.toUtc()
            : startLocal.toUtc();

        await supabase.from('dosage_logs').insert({
          'prescription_id': prescriptionId,
          'patient_id': patientId,
          'doctor_id': doctorId,
          'dose_number': 1,
          'scheduled_at': firstDoseAt.toIso8601String(),
          'is_taken': false,
          'is_missed': false,
          'patient_name': patientName,
          'doctor_name': doctorName,
          'medicine_name': medName,
          'dosage_amount': medDosage,
          'illness_name': illness,
          'frequency': freq,
          'duration_days': duration,
          'total_doses': totalDoses,
          if (hospitalName.isNotEmpty) 'hospital_name': hospitalName,
        });
      }

      if (!mounted) return;
      AppSnackBar.showSuccess(
          context, '✅ Prescription sent to ${patient['name']}!');
      _resetForm();
      widget.onPrescriptionCreated?.call();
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

  // ── Build ───────────────────────────────────────────────────────────────────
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
            _Card(
                isDark: isDark,
                child: Column(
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
                      validator: (v) => (v == null || v.trim().isEmpty)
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
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Illness name is required'
                          : null,
                    ),
                    const SizedBox(height: 16),
                    _FieldLabel('Hospital / Clinic Name'),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _hospitalCtrl,
                      textCapitalization: TextCapitalization.words,
                      decoration: _dec(
                          hint: 'e.g. City Hospital',
                          icon: Icons.local_hospital_outlined),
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
              final i = entry.key;
              final row = entry.value;
              return Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: _MedicineCard(
                  index: i,
                  row: row,
                  isDark: isDark,
                  canRemove: _rows.length > 1,
                  onRemove: () => _removeRow(i),
                  onFrequencyChanged: (f) => setState(() => row.frequency = f),
                ),
              );
            }),

            // ── Add Medicine ───────────────────────────────────────────────
            OutlinedButton.icon(
              onPressed: _addRow,
              icon: const Icon(Icons.add_rounded, color: _kPrimary),
              label: const Text('Add Another Medicine',
                  style:
                      TextStyle(color: _kPrimary, fontWeight: FontWeight.w600)),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                side: const BorderSide(color: _kPrimary, width: 1.5),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(_kRadius)),
              ),
            ),
            const SizedBox(height: 14),

            // ── Info banner ────────────────────────────────────────────────
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _kPrimary.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(_kRadius),
                border: Border.all(color: _kPrimary.withValues(alpha: 0.2)),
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
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2.5))
                  : const Icon(Icons.send_rounded),
              label: Text(
                _submitting ? 'Creating...' : 'Create Prescription',
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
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
        border:
            OutlineInputBorder(borderRadius: BorderRadius.circular(_kRadius)),
      );
}
