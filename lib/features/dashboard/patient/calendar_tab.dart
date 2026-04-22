// Dose calendar — monthly grid colour-coded by adherence.
// Green = all taken, Red = all missed, Orange = mixed, Grey = future/pending.

import 'package:flutter/material.dart';
import '../../../main.dart';
import '../../../utils/app_helpers.dart';

const _kPrimary = Color(0xFF33B0F4);
const _kRadius = 14.0;

// ─────────────────────────────────────────────────────────────────────────────
// Data model
// ─────────────────────────────────────────────────────────────────────────────
class _DayStatus {
  int taken = 0;
  int missed = 0;
  int pending = 0;

  bool get isEmpty => taken == 0 && missed == 0 && pending == 0;
  bool get allFuture => taken == 0 && missed == 0 && pending > 0;
  bool get allTaken => taken > 0 && missed == 0 && pending == 0;
  bool get hasMissed => missed > 0;

  Color dotColor(bool isDark) {
    if (isEmpty) return Colors.transparent;
    if (allFuture) return isDark ? Colors.grey.shade600 : Colors.grey.shade400;
    if (allTaken) return const Color(0xFF16A34A);
    if (hasMissed && taken == 0 && pending == 0) return const Color(0xFFDC2626);
    if (hasMissed) return Colors.orange;
    if (taken > 0 && pending > 0) return _kPrimary;
    return isDark ? Colors.grey.shade600 : Colors.grey.shade400;
  }
}

String _dayKey(DateTime dt) =>
    '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

String _fmt12(DateTime dt) {
  final h = dt.hour == 0 ? 12 : (dt.hour > 12 ? dt.hour - 12 : dt.hour);
  final m = dt.minute.toString().padLeft(2, '0');
  final suf = dt.hour < 12 ? 'AM' : 'PM';
  return '$h:$m $suf';
}

// ─────────────────────────────────────────────────────────────────────────────
// CalendarTab widget
// ─────────────────────────────────────────────────────────────────────────────
class CalendarTab extends StatefulWidget {
  final ValueNotifier<int>? refreshTrigger;
  const CalendarTab({super.key, this.refreshTrigger});
  @override
  State<CalendarTab> createState() => _CalendarTabState();
}

class _CalendarTabState extends State<CalendarTab> {
  DateTime _focusedMonth = DateTime(DateTime.now().year, DateTime.now().month);
  bool _loading = true;
  Map<String, _DayStatus> _dayMap = {};
  DateTime? _selectedDay;
  List<Map<String, dynamic>> _dayLogs = [];
  bool _loadingDay = false;

  @override
  void initState() {
    super.initState();
    _loadMonth();
    widget.refreshTrigger?.addListener(_onTrigger);
  }

  @override
  void dispose() {
    widget.refreshTrigger?.removeListener(_onTrigger);
    super.dispose();
  }

  void _onTrigger() => _loadMonth();

  Future<void> _loadMonth() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _selectedDay = null;
      _dayLogs = [];
    });
    try {
      final uid = supabase.auth.currentUser?.id;
      if (uid == null) {
        if (mounted) setState(() => _loading = false);
        return;
      }
      final first =
          DateTime(_focusedMonth.year, _focusedMonth.month, 1).toUtc();
      final nextMonth =
          DateTime(_focusedMonth.year, _focusedMonth.month + 1, 1).toUtc();

      final raw = List<Map<String, dynamic>>.from(
        await supabase
            .from('dosage_logs')
            .select('scheduled_at, is_taken, is_missed')
            .eq('patient_id', uid)
            .gte('scheduled_at', first.toIso8601String())
            .lt('scheduled_at', nextMonth.toIso8601String()),
      );

      final map = <String, _DayStatus>{};
      for (final log in raw) {
        final local = DateTime.tryParse(log['scheduled_at'] as String? ?? '')?.toLocal();
        if (local == null) continue;
        final key = _dayKey(local);
        map.putIfAbsent(key, () => _DayStatus());
        if (log['is_taken'] == true) {
          map[key]!.taken++;
        } else if (log['is_missed'] == true) {
          map[key]!.missed++;
        } else {
          map[key]!.pending++;
        }
      }
      if (mounted) {
        setState(() {
          _dayMap = map;
          _loading = false;
        });
      }
    } catch (e) {
      debugPrint('CalendarTab._loadMonth error: $e');
      if (mounted) {
        setState(() => _loading = false);
        AppSnackBar.showError(context, 'Could not load calendar data.');
      }
    }
  }

  Future<void> _selectDay(DateTime day) async {
    if (!mounted) return;
    setState(() {
      _selectedDay = day;
      _loadingDay = true;
      _dayLogs = [];
    });
    try {
      final uid = supabase.auth.currentUser?.id;
      if (uid == null) {
        if (mounted) setState(() => _loadingDay = false);
        return;
      }
      final dayStart = DateTime(day.year, day.month, day.day).toUtc();
      final dayEnd = dayStart.add(const Duration(days: 1));

      final rawLogs = List<Map<String, dynamic>>.from(
        await supabase
            .from('dosage_logs')
            .select(
                'id, prescription_id, dose_number, scheduled_at, is_taken, is_missed, taken_at, medicine_name, dosage_amount, illness_name')
            .eq('patient_id', uid)
            .gte('scheduled_at', dayStart.toIso8601String())
            .lt('scheduled_at', dayEnd.toIso8601String())
            .order('scheduled_at'),
      );

      // Use denormalized fields directly; fall back to prescription lookup
      // only for old rows that haven't been backfilled yet.
      final needsLookup = rawLogs.where((l) => l['medicine_name'] == null).toList();
      if (needsLookup.isNotEmpty) {
        final rxIds =
            needsLookup.map((l) => l['prescription_id'] as String).toSet().toList();
        final rxRaw = List<Map<String, dynamic>>.from(
          await supabase
              .from('prescriptions')
              .select('id, medicine_name, dosage, illness_name')
              .inFilter('id', rxIds),
        );
        final rxMap = {for (final r in rxRaw) r['id'] as String: r};
        for (final log in needsLookup) {
          final rx = rxMap[log['prescription_id']] ?? {};
          log['medicine_name'] = rx['medicine_name'] ?? 'Medicine';
          log['dosage_amount'] = rx['dosage'] ?? '';
          log['illness_name'] = rx['illness_name'] ?? '';
        }
      }
      // Normalize field names for the tile widget
      for (final log in rawLogs) {
        log['dosage'] ??= log['dosage_amount'] ?? '';
      }

      if (mounted) {
        setState(() {
          _dayLogs = rawLogs;
          _loadingDay = false;
        });
      }
    } catch (e) {
      debugPrint('CalendarTab._selectDay error: $e');
      if (mounted) {
        setState(() => _loadingDay = false);
        AppSnackBar.showError(context, 'Could not load day details.');
      }
    }
  }

  // ── Navigation ───────────────────────────────────────────────────────────
  void _prevMonth() {
    setState(() =>
        _focusedMonth = DateTime(_focusedMonth.year, _focusedMonth.month - 1));
    _loadMonth();
  }

  void _nextMonth() {
    final now = DateTime.now();
    final limit = DateTime(now.year, now.month + 1);
    final next = DateTime(_focusedMonth.year, _focusedMonth.month + 1);
    if (next.isAfter(limit)) return;
    setState(() => _focusedMonth = next);
    _loadMonth();
  }

  bool get _canGoNext {
    final now = DateTime.now();
    final limit = DateTime(now.year, now.month + 1);
    return _focusedMonth.isBefore(limit);
  }

  // ─────────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = Theme.of(context).textTheme.bodySmall?.color;

    return RefreshIndicator(
      color: _kPrimary,
      onRefresh: _loadMonth,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(
            parent: ClampingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          const SizedBox(height: 16),
          _buildCalendarCard(isDark),
          const SizedBox(height: 16),
          if (_selectedDay != null) _buildDayDetail(isDark, muted),
          if (_selectedDay == null) _buildLegend(isDark, muted),
        ],
      ),
    );
  }

  // ── Calendar card ─────────────────────────────────────────────────────────
  Widget _buildCalendarCard(bool isDark) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF111827) : Colors.white,
        borderRadius: BorderRadius.circular(_kRadius),
        boxShadow: isDark
            ? []
            : [
                BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 12,
                    offset: const Offset(0, 4)),
              ],
      ),
      child: Column(children: [
        _buildMonthHeader(isDark),
        _buildWeekdayRow(isDark),
        _loading
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child:
                    Center(child: CircularProgressIndicator(color: _kPrimary)),
              )
            : _buildDayGrid(isDark),
        const SizedBox(height: 8),
      ]),
    );
  }

  // ── Month header row ──────────────────────────────────────────────────────
  Widget _buildMonthHeader(bool isDark) {
    final months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December'
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
      child: Row(children: [
        IconButton(
          icon: const Icon(Icons.chevron_left_rounded),
          onPressed: _prevMonth,
          color: _kPrimary,
        ),
        Expanded(
          child: Text(
            '${months[_focusedMonth.month - 1]} ${_focusedMonth.year}',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
        ),
        IconButton(
          icon: Icon(Icons.chevron_right_rounded,
              color: _canGoNext ? _kPrimary : Colors.grey.shade400),
          onPressed: _canGoNext ? _nextMonth : null,
        ),
      ]),
    );
  }

  // ── Weekday labels ────────────────────────────────────────────────────────
  Widget _buildWeekdayRow(bool isDark) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: days
            .map((d) => Expanded(
                  child: Center(
                    child: Text(d,
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: d == 'Sun'
                                ? Colors.red.shade300
                                : Colors.grey.shade500)),
                  ),
                ))
            .toList(),
      ),
    );
  }

  // ── Day grid ──────────────────────────────────────────────────────────────
  Widget _buildDayGrid(bool isDark) {
    final firstDay = DateTime(_focusedMonth.year, _focusedMonth.month, 1);
    // weekday: Mon=1 .. Sun=7. We want Mon at col 0 → offset = weekday - 1
    final startOffset = firstDay.weekday - 1;
    final daysInMonth =
        DateTime(_focusedMonth.year, _focusedMonth.month + 1, 0).day;
    final today = DateTime.now();
    final todayOnly = DateTime(today.year, today.month, today.day);

    final cells = <Widget>[];

    // Empty offset cells
    for (int i = 0; i < startOffset; i++) {
      cells.add(const SizedBox());
    }

    // Day cells
    for (int d = 1; d <= daysInMonth; d++) {
      final date = DateTime(_focusedMonth.year, _focusedMonth.month, d);
      final key = _dayKey(date);
      final status = _dayMap[key];
      final isFuture = date.isAfter(todayOnly);
      final isToday = date == todayOnly;
      final isSel = _selectedDay != null && _dayKey(_selectedDay!) == key;
      final dotColor = status?.dotColor(isDark) ?? Colors.transparent;

      cells.add(
        GestureDetector(
          onTap: isFuture ? null : () => _selectDay(date),
          child: Container(
            margin: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: isSel
                  ? _kPrimary.withValues(alpha: 0.15)
                  : isToday
                      ? _kPrimary.withValues(alpha: 0.08)
                      : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              border: isToday
                  ? Border.all(color: _kPrimary.withValues(alpha: 0.5), width: 1.5)
                  : isSel
                      ? Border.all(color: _kPrimary, width: 1.5)
                      : null,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '$d',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight:
                        isToday || isSel ? FontWeight.w800 : FontWeight.w500,
                    color: isFuture
                        ? Colors.grey.shade400
                        : isToday
                            ? _kPrimary
                            : null,
                  ),
                ),
                const SizedBox(height: 2),
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: isFuture ? Colors.transparent : dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: GridView.count(
        crossAxisCount: 7,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        childAspectRatio: 1.0,
        children: cells,
      ),
    );
  }

  // ── Day detail panel ──────────────────────────────────────────────────────
  Widget _buildDayDetail(bool isDark, Color? muted) {
    final day = _selectedDay!;
    final weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec'
    ];
    final label =
        '${weekdays[day.weekday - 1]}, ${day.day} ${months[day.month - 1]}';

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF111827) : Colors.white,
        borderRadius: BorderRadius.circular(_kRadius),
        boxShadow: isDark
            ? []
            : [
                BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 12,
                    offset: const Offset(0, 4)),
              ],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Row(children: [
            const Icon(Icons.calendar_today_rounded,
                size: 16, color: _kPrimary),
            const SizedBox(width: 8),
            Text(label,
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            const Spacer(),
            GestureDetector(
              onTap: () => setState(() {
                _selectedDay = null;
                _dayLogs = [];
              }),
              child: Icon(Icons.close_rounded,
                  size: 18, color: Colors.grey.shade500),
            ),
          ]),
        ),
        const Divider(height: 1),
        if (_loadingDay)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(child: CircularProgressIndicator(color: _kPrimary)),
          )
        else if (_dayLogs.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
            child: Center(
              child: Text('No doses scheduled on this day.',
                  style: TextStyle(color: muted)),
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.all(12),
            itemCount: _dayLogs.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, i) =>
                _DoseLogTile(log: _dayLogs[i], isDark: isDark, muted: muted),
          ),
      ]),
    );
  }

  // ── Legend ────────────────────────────────────────────────────────────────
  Widget _buildLegend(bool isDark, Color? muted) {
    Widget dot(Color c) => Container(
          width: 10,
          height: 10,
          margin: const EdgeInsets.only(right: 6),
          decoration: BoxDecoration(color: c, shape: BoxShape.circle),
        );

    Widget item(Color c, String label) => Row(children: [
          dot(c),
          Text(label, style: TextStyle(fontSize: 12, color: muted)),
        ]);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF111827) : Colors.white,
        borderRadius: BorderRadius.circular(_kRadius),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Legend',
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.w700, color: muted)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 16,
          runSpacing: 8,
          children: [
            item(const Color(0xFF16A34A), 'All taken'),
            item(const Color(0xFFDC2626), 'All missed'),
            item(Colors.orange, 'Has missed doses'),
            item(_kPrimary, 'Taken + pending'),
            item(Colors.grey, 'Pending / future'),
          ],
        ),
        const SizedBox(height: 8),
        Text('Tap any past day to see dose details.',
            style: TextStyle(fontSize: 11, color: muted)),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Individual dose log tile
// ─────────────────────────────────────────────────────────────────────────────
class _DoseLogTile extends StatelessWidget {
  final Map<String, dynamic> log;
  final bool isDark;
  final Color? muted;
  const _DoseLogTile({required this.log, required this.isDark, this.muted});

  @override
  Widget build(BuildContext context) {
    final isTaken = log['is_taken'] == true;
    final isMissed = log['is_missed'] == true;
    final scheduled = DateTime.tryParse(log['scheduled_at'] as String? ?? '')?.toLocal() ?? DateTime.now();
    final takenAt = log['taken_at'] != null
        ? DateTime.tryParse(log['taken_at'] as String)?.toLocal()
        : null;

    Color statusColor;
    IconData statusIcon;
    String statusText;

    if (isTaken) {
      statusColor = const Color(0xFF16A34A);
      statusIcon = Icons.check_circle_rounded;
      statusText = takenAt != null ? 'Taken at ${_fmt12(takenAt)}' : 'Taken';
    } else if (isMissed) {
      statusColor = const Color(0xFFDC2626);
      statusIcon = Icons.cancel_rounded;
      statusText = 'Missed · was due at ${_fmt12(scheduled)}';
    } else {
      statusColor = Colors.grey;
      statusIcon = Icons.schedule_rounded;
      statusText = 'Pending at ${_fmt12(scheduled)}';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C2333) : statusColor.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: statusColor.withValues(alpha: 0.2)),
      ),
      child: Row(children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10)),
          child: Icon(statusIcon, color: statusColor, size: 18),
        ),
        const SizedBox(width: 10),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            '${log['medicine_name'] ?? 'Medicine'}  ·  ${log['dosage'] ?? ''}',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            '${log['illness_name'] ?? ''}  ·  Dose ${log['dose_number']}',
            style: TextStyle(fontSize: 11, color: muted),
          ),
          const SizedBox(height: 3),
          Text(statusText,
              style: TextStyle(
                  fontSize: 11,
                  color: statusColor,
                  fontWeight: FontWeight.w600)),
        ])),
      ]),
    );
  }
}
