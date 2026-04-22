part of '../prescribe_medicine.dart';

// =============================================================================
// MEDICINE CARD — name, dosage, duration, frequency only
// =============================================================================
class _MedicineCard extends StatelessWidget {
  final int index;
  final _MedicineRowData row;
  final bool isDark;
  final bool canRemove;
  final VoidCallback onRemove;
  final ValueChanged<String> onFrequencyChanged;

  const _MedicineCard({
    required this.index,
    required this.row,
    required this.isDark,
    required this.canRemove,
    required this.onRemove,
    required this.onFrequencyChanged,
  });

  String _intervalLabel(String freq) {
    switch (freq) {
      case 'Twice daily':
        return 'every 12 hrs';
      case 'Three times daily':
        return 'every 8 hrs';
      case 'Four times daily':
        return 'every 6 hrs';
      case 'Once daily':
        return 'every 24 hrs';
      default:
        return 'when needed';
    }
  }

  @override
  Widget build(BuildContext context) {
    return _Card(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: _kPrimary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'Medicine ${index + 1}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: _kPrimary,
                  ),
                ),
              ),
              const Spacer(),
              if (canRemove)
                GestureDetector(
                  onTap: onRemove,
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Colors.red.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.remove_rounded,
                      color: Colors.red,
                      size: 18,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          const _FieldLabel('Medicine Name'),
          const SizedBox(height: 8),
          TextFormField(
            controller: row.nameController,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              hintText: 'e.g. Metformin',
              prefixIcon: const Icon(Icons.medication_outlined, size: 20),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(_kRadius),
              ),
            ),
            validator: (v) => (v == null || v.trim().isEmpty)
                ? 'Medicine name is required'
                : null,
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _FieldLabel('Dosage'),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: row.dosageController,
                      decoration: InputDecoration(
                        hintText: '500mg',
                        prefixIcon:
                            const Icon(Icons.science_outlined, size: 20),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(_kRadius),
                        ),
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _FieldLabel('Duration (days)'),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: row.durationController,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        hintText: '30',
                        prefixIcon: const Icon(
                          Icons.calendar_month_outlined,
                          size: 20,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(_kRadius),
                        ),
                      ),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return 'Required';
                        final n = int.tryParse(v.trim());
                        if (n == null) return 'Numbers only';
                        if (n <= 0) return 'Must be > 0';
                        return null;
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const _FieldLabel('Frequency'),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: row.frequency,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.repeat_rounded, size: 20),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(_kRadius),
              ),
            ),
            borderRadius: BorderRadius.circular(_kRadius),
            items: _frequencyOptions
                .map((o) => DropdownMenuItem(value: o, child: Text(o)))
                .toList(),
            onChanged: (v) {
              if (v != null) onFrequencyChanged(v);
            },
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(Icons.schedule_rounded, size: 14, color: _kPrimary),
              const SizedBox(width: 6),
              Text(
                'Patient-anchored · ${_intervalLabel(row.frequency)}',
                style: const TextStyle(
                  fontSize: 12,
                  color: _kPrimary,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
