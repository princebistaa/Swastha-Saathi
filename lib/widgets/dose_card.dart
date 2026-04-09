// lib/widgets/dose_card.dart
//
// States:
// • Locked  — before the take window (scheduled - 30min). Grey, lock icon.
// • Due     — inside the ±30 min window. Blue/orange, tappable.
// • Missed  — deadline (scheduled + 30min) passed without taking. Red, ✗ icon.
// • Taken   — already ticked. Green, ✓ icon.

import 'package:flutter/material.dart';
import '../../utils/time_helper.dart';

const _kRadius = 16.0;

class DoseCard extends StatelessWidget {
  final String medicineName;
  final String dosage;
  final String scheduledTime; // "14:00" 24h
  final bool isTaken;
  final bool isMissed;        // true = deadline passed, auto-marked missed
  final VoidCallback onTap;

  const DoseCard({
    super.key,
    required this.medicineName,
    required this.dosage,
    required this.scheduledTime,
    required this.isTaken,
    this.isMissed = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // ── Compute card state ────────────────────────────────────────────────
    final inWindow = TimeHelper.isInTakeWindow(scheduledTime);
    final isLocked = !isTaken && !isMissed && !inWindow;

    final timeLabel = TimeHelper.formatTo12Hour(scheduledTime);

    final String statusText;
    final Color  statusColor;
    final IconData cardIcon;

    if (isTaken) {
      statusText  = 'Taken ✓';
      statusColor = const Color(0xFF16A34A);
      cardIcon    = Icons.check_circle_rounded;
    } else if (isMissed) {
      statusText  = 'Missed · was due at $timeLabel';
      statusColor = const Color(0xFFDC2626);
      cardIcon    = Icons.cancel_rounded;
    } else if (isLocked) {
      statusText  = 'Available at $timeLabel';
      statusColor = Colors.grey;
      cardIcon    = Icons.lock_clock_rounded;
    } else {
      // In the take window
      statusText  = TimeHelper.dueStatusLabel(scheduledTime, isTaken: false);
      statusColor = TimeHelper.dueStatusColor(scheduledTime, isTaken: false);
      cardIcon    = DateTime.now().isAfter(
        TimeHelper.minutesUntilDue(scheduledTime) <= 0
            ? DateTime.now()
            : DateTime.now(),
      ) ? Icons.alarm_rounded : Icons.alarm_rounded;
    }

    // ── Colors ────────────────────────────────────────────────────────────
    final Color borderColor;
    final Color bgColor;

    if (isTaken) {
      borderColor = const Color(0xFF16A34A).withOpacity(0.3);
      bgColor     = isDark ? const Color(0xFF0D1B12) : const Color(0xFFF0FFF4);
    } else if (isMissed) {
      borderColor = const Color(0xFFDC2626).withOpacity(0.35);
      bgColor     = isDark ? const Color(0xFF1A0A0A) : const Color(0xFFFFF5F5);
    } else if (isLocked) {
      borderColor = isDark ? const Color(0xFF374151) : const Color(0xFFE5E7EB);
      bgColor     = isDark ? const Color(0xFF111827) : const Color(0xFFF9FAFB);
    } else {
      borderColor = statusColor.withOpacity(0.35);
      bgColor     = isDark ? const Color(0xFF0B1220) : Colors.white;
    }

    // Only in-window, non-taken, non-missed cards are tappable
    final tappable = !isLocked && !isTaken && !isMissed;

    return Opacity(
      opacity: (isLocked || isMissed) ? 0.65 : 1.0,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(_kRadius),
          border: Border.all(color: borderColor, width: 1.2),
          boxShadow: (isLocked || isTaken || isMissed)
              ? []
              : [
                  BoxShadow(
                    color: statusColor.withOpacity(0.10),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(_kRadius),
          child: InkWell(
            onTap: tappable ? onTap : null,
            borderRadius: BorderRadius.circular(_kRadius),
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              child: Row(
                children: [
                  // ── Left icon ────────────────────────────────────────
                  Container(
                    width: 46, height: 46,
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(cardIcon, color: statusColor, size: 24),
                  ),
                  const SizedBox(width: 14),

                  // ── Medicine info ─────────────────────────────────────
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          medicineName,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: (isLocked || isMissed) ? Colors.grey : null,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          dosage.isNotEmpty
                              ? '$dosage · $timeLabel'
                              : timeLabel,
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey.shade500),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            if (isLocked) ...[
                              const Icon(Icons.lock_outline_rounded,
                                  size: 11, color: Colors.grey),
                              const SizedBox(width: 3),
                            ],
                            if (isMissed) ...[
                              const Icon(Icons.error_outline_rounded,
                                  size: 11, color: Color(0xFFDC2626)),
                              const SizedBox(width: 3),
                            ],
                            Expanded(
                              child: Text(
                                statusText,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: statusColor,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(width: 10),

                  // ── Right action button ───────────────────────────────
                  _ActionButton(
                    isTaken: isTaken,
                    isMissed: isMissed,
                    isLocked: isLocked,
                    statusColor: statusColor,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// ACTION BUTTON
// ─────────────────────────────────────────────────────────────────────────────

class _ActionButton extends StatelessWidget {
  final bool isTaken;
  final bool isMissed;
  final bool isLocked;
  final Color statusColor;

  const _ActionButton({
    required this.isTaken,
    required this.isMissed,
    required this.isLocked,
    required this.statusColor,
  });

  @override
  Widget build(BuildContext context) {
    if (isTaken) {
      return Container(
        width: 34, height: 34,
        decoration: const BoxDecoration(
            color: Color(0xFF16A34A), shape: BoxShape.circle),
        child: const Icon(Icons.check_rounded, color: Colors.white, size: 18),
      );
    }
    if (isMissed) {
      return Container(
        width: 34, height: 34,
        decoration: BoxDecoration(
            color: const Color(0xFFDC2626).withOpacity(0.10),
            shape: BoxShape.circle),
        child: const Icon(Icons.close_rounded,
            color: Color(0xFFDC2626), size: 18),
      );
    }
    if (isLocked) {
      return Container(
        width: 34, height: 34,
        decoration: BoxDecoration(
            color: Colors.grey.withOpacity(0.10), shape: BoxShape.circle),
        child: const Icon(Icons.lock_rounded, color: Colors.grey, size: 16),
      );
    }
    // In window — tappable
    return Container(
      width: 34, height: 34,
      decoration: BoxDecoration(
        color: statusColor.withOpacity(0.12),
        shape: BoxShape.circle,
        border: Border.all(color: statusColor.withOpacity(0.5)),
      ),
      child: Icon(Icons.check_rounded, color: statusColor, size: 18),
    );
  }
}
