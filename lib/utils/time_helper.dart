// lib/utils/time_helper.dart

import 'package:flutter/material.dart';

class TimeHelper {
  // ─────────────────────────────────────────────────────────────────────────
  // normalizeTime — "Morning"→"08:00", "14:30:00"→"14:30", null if bad input
  // ─────────────────────────────────────────────────────────────────────────
  static String? normalizeTime(String raw) {
    final t = raw.trim().toLowerCase();
    if (t == 'morning')   return '08:00';
    if (t == 'afternoon') return '13:00';
    if (t == 'evening')   return '18:00';
    if (t == 'night')     return '21:00';
    final parts = raw.trim().split(':');
    if (parts.length >= 2) {
      final h = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (h != null && m != null && h >= 0 && h <= 23 && m >= 0 && m <= 59) {
        return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
      }
    }
    return null;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // _scheduledDateTime — build today's scheduled DateTime from "HH:MM"
  // ─────────────────────────────────────────────────────────────────────────
  static DateTime? _scheduled(String scheduledTime) {
    final norm = normalizeTime(scheduledTime);
    if (norm == null) return null;
    final parts = norm.split(':');
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day,
        int.parse(parts[0]), int.parse(parts[1]));
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Take Window Rules
  // ┌──────────────────────────────────────────────────────────────────────┐
  // │  LOCKED     │  TAKE WINDOW (available)   │  MISSED (deadline over)  │
  // │ before -30m │ scheduled -30m → +30m      │ after scheduled +30m     │
  // └──────────────────────────────────────────────────────────────────────┘
  // ─────────────────────────────────────────────────────────────────────────

  /// True if NOW is within the ±30 min window around scheduled time.
  static bool isInTakeWindow(String scheduledTime) {
    final s = _scheduled(scheduledTime);
    if (s == null) return true; // fail open — never lock patient on bad data
    final now = DateTime.now();
    final windowStart = s.subtract(const Duration(minutes: 30));
    final windowEnd   = s.add(const Duration(minutes: 30));
    return !now.isBefore(windowStart) && !now.isAfter(windowEnd);
  }

  /// True if the deadline (scheduled + 30 min) has passed and dose not taken.
  static bool isMedicineMissed(String scheduledTime) {
    final s = _scheduled(scheduledTime);
    if (s == null) return false; // fail open — don't auto-miss on bad data
    final deadline = s.add(const Duration(minutes: 30));
    return DateTime.now().isAfter(deadline);
  }

  /// True if dose can be taken right now (alias of isInTakeWindow).
  static bool isMedicineDue(String scheduledTime) => isInTakeWindow(scheduledTime);

  // ─────────────────────────────────────────────────────────────────────────
  // parseDosesPerDay  —  "3 times daily" → 3
  // ─────────────────────────────────────────────────────────────────────────
  static int parseDosesPerDay(String frequency) {
    final f = frequency.toLowerCase().trim();
    if (f.contains('once')   || f.contains('1 time')  || f.contains('24 hour')) return 1;
    if (f.contains('twice')  || f.contains('2 time')  || f.contains('12 hour')) return 2;
    if (f.contains('thrice') || f.contains('3 time')  || f.contains('8 hour'))  return 3;
    if (f.contains('4 time') || f.contains('6 hour'))                            return 4;
    final match = RegExp(r'\b([1-4])\b').firstMatch(f);
    if (match != null) return int.parse(match.group(1)!);
    return 1;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // calculateDoseTimes  —  anchor + interval → ["08:00", "14:00", "20:00"]
  // ─────────────────────────────────────────────────────────────────────────
  static List<String> calculateDoseTimes(DateTime anchor, int dosesPerDay) {
    if (dosesPerDay <= 0) dosesPerDay = 1;
    final intervalHours = 24 ~/ dosesPerDay;
    return List.generate(dosesPerDay, (i) {
      final t = anchor.add(Duration(hours: intervalHours * i));
      return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    });
  }

  // ─────────────────────────────────────────────────────────────────────────
  // dueStatusLabel — human-readable status string shown on the dose card
  // ─────────────────────────────────────────────────────────────────────────
  static String dueStatusLabel(String scheduledTime, {required bool isTaken}) {
    if (isTaken) return 'Taken ✓';
    final s = _scheduled(scheduledTime);
    if (s == null) return 'Take now';
    final now      = DateTime.now();
    final deadline = s.add(const Duration(minutes: 30));
    final minsToS  = s.difference(now).inMinutes;          // positive = future
    final minsToD  = deadline.difference(now).inMinutes;   // positive = window open

    if (minsToD < 0)  return 'Missed';                          // past deadline
    if (minsToS > 30) return 'Upcoming · ${formatTo12Hour(scheduledTime)}'; // locked
    if (minsToS > 0)  return 'Due in ${minsToS}m · take by ${formatTo12Hour(_dt(deadline))}';
    // Past scheduled, still in window
    final overdue = (-minsToS);
    return overdue == 0
        ? 'Take now · by ${formatTo12Hour(_dt(deadline))}'
        : '${overdue}m overdue · take by ${formatTo12Hour(_dt(deadline))}';
  }

  // ─────────────────────────────────────────────────────────────────────────
  // dueStatusColor
  // ─────────────────────────────────────────────────────────────────────────
  static const Color _primary = Color(0xFF33B0F4);
  static const Color _green   = Color(0xFF16A34A);
  static const Color _orange  = Color(0xFFEA580C);
  static const Color _red     = Color(0xFFDC2626);

  static Color dueStatusColor(String scheduledTime, {required bool isTaken}) {
    if (isTaken) return _green;
    final s = _scheduled(scheduledTime);
    if (s == null) return _primary;
    final now      = DateTime.now();
    final deadline = s.add(const Duration(minutes: 30));
    if (now.isAfter(deadline))      return _red;    // missed
    if (now.isAfter(s))             return _orange; // overdue but in window
    return _primary;                                // upcoming or due soon
  }

  // ─────────────────────────────────────────────────────────────────────────
  // formatTo12Hour  →  "14:30" or "Evening" → "2:30 PM"
  // ─────────────────────────────────────────────────────────────────────────
  static String formatTo12Hour(String time) {
    final norm = normalizeTime(time);
    if (norm == null) return time;
    try {
      final parts = norm.split(':');
      int hour = int.parse(parts[0]);
      final min = parts[1].padLeft(2, '0');
      final ampm = hour >= 12 ? 'PM' : 'AM';
      if (hour == 0)      hour = 12;
      else if (hour > 12) hour -= 12;
      return '$hour:$min $ampm';
    } catch (_) {
      return time;
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // minutesUntilDue  (negative = overdue)
  // ─────────────────────────────────────────────────────────────────────────
  static int minutesUntilDue(String scheduledTime) {
    final s = _scheduled(scheduledTime);
    if (s == null) return 0;
    return s.difference(DateTime.now()).inMinutes;
  }

  // Internal helper — DateTime → "HH:MM" string
  static String _dt(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}
