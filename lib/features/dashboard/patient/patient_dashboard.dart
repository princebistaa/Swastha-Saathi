import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:swastha_saathi/screens/auth/login_screen.dart';
import '../../../main.dart';
import '../../../utils/app_helpers.dart';
import '../../../services/notification_service.dart';
import 'calendar_tab.dart';
import 'medical_history.dart';

const _kPrimary = Color(0xFF33B0F4);
const _kRadius = 16.0;


enum _DoseState { readyNow, waiting, missed }

_DoseState _doseState(String? raw) {
  if (raw == null) return _DoseState.readyNow;
  final due = DateTime.tryParse(raw)?.toLocal();
  if (due == null) return _DoseState.readyNow;
  final diff = due.difference(DateTime.now());
  if (diff.inMinutes > 30) return _DoseState.waiting;
  if (diff.inMinutes >= -30) return _DoseState.readyNow;
  return _DoseState.missed;
}

int _intervalHours(String freq) {
  final f = freq.toLowerCase().trim();
  if (f.contains('four') || f.contains('4')) return 6;
  if (f.contains('three') || f.contains('thrice') || f.contains('3')) return 8;
  if (f.contains('twice') || f.contains('2')) return 12;
  return 24;
}

int _doseCount(String freq) {
  final f = freq.toLowerCase().trim();
  if (f.contains('four') || f.contains('4')) return 4;
  if (f.contains('three') || f.contains('thrice') || f.contains('3')) return 3;
  if (f.contains('twice') || f.contains('2')) return 2;
  return 1;
}

String _fmt12(DateTime dt) {
  final h = dt.hour == 0 ? 12 : (dt.hour > 12 ? dt.hour - 12 : dt.hour);
  final m = dt.minute.toString().padLeft(2, '0');
  return '$h:$m ${dt.hour >= 12 ? "PM" : "AM"}';
}

String _humanDiff(DateTime due) {
  final diff = due.difference(DateTime.now());
  if (diff.isNegative) {
    final a = diff.abs();
    return a.inMinutes < 60
        ? 'overdue ${a.inMinutes}m'
        : 'overdue ${a.inHours}h ${a.inMinutes % 60}m';
  }
  return diff.inMinutes < 60
      ? 'in ${diff.inMinutes}m'
      : 'in ${diff.inHours}h ${diff.inMinutes % 60}m';
}

Future<bool> _autoMiss(String uid) async {
  try {
    final cutoff = DateTime.now()
        .toUtc()
        .subtract(const Duration(minutes: 30))
        .toIso8601String();

    final rows = List<Map<String, dynamic>>.from(
      await supabase
          .from('dosage_logs')
          .select('id, prescription_id')
          .eq('patient_id', uid)
          .eq('is_taken', false)
          .eq('is_missed', false)
          .gt('dose_number', 1)
          .lt('scheduled_at', cutoff),
    );

    if (rows.isEmpty) return false;

    final logIds = rows.map((r) => r['id'] as String).toList();
    await supabase
        .from('dosage_logs')
        .update({'is_missed': true}).inFilter('id', logIds);

    final affectedPrescIds =
        rows.map((r) => r['prescription_id'] as String).toSet();
    for (final prescId in affectedPrescIds) {
      await _checkCompletion(prescId);
    }

    return true;
  } catch (e) {
    debugPrint('_autoMiss error: $e');
    return false;
  }
}

Future<void> _checkCompletion(String prescId) async {
  try {
    final rxRows = List<Map<String, dynamic>>.from(await supabase
        .from('prescriptions')
        .select('frequency, duration_days, total_doses, is_active')
        .eq('id', prescId)
        .limit(1));

    if (rxRows.isEmpty) return;
    final rx = rxRows.first;
    if (rx['is_active'] != true) return;

    final freq = rx['frequency'] as String? ?? 'Once daily';
    final days = rx['duration_days'] as int? ?? 1;
    final dbTotal = rx['total_doses'] as int? ?? 0;
    final total = dbTotal > 0 ? dbTotal : days * _doseCount(freq);

    final allLogs = List<Map<String, dynamic>>.from(
      await supabase
          .from('dosage_logs')
          .select('is_taken, is_missed')
          .eq('prescription_id', prescId),
    );
    final resolved = allLogs
        .where((l) => l['is_taken'] == true || l['is_missed'] == true)
        .length;

    if (resolved >= total) {
      await supabase
          .from('prescriptions')
          .update({'is_active': false}).eq('id', prescId);
    }
  } catch (e) {
    debugPrint('_checkCompletion error: $e');
  }
}

// =============================================================================
// PATIENT DASHBOARD SHELL
// =============================================================================
class PatientDashboard extends StatefulWidget {
  const PatientDashboard({super.key});
  @override
  State<PatientDashboard> createState() => _PatientDashboardState();
}

class _PatientDashboardState extends State<PatientDashboard> {
  int _idx = 0;
  String _name = '';
  String _displayId = '';
  bool _profileLoaded = false;

  final _homeKey = GlobalKey<_HomeTabState>();
  final _medsKey = GlobalKey<_MedsTabState>();
  final _calendarRefresh = ValueNotifier<int>(0);
  final _historyRefresh = ValueNotifier<int>(0);

  Timer? _autoMissTimer;
  StreamSubscription<AuthState>? _authSub;

  void _reloadAll({bool quiet = false}) {
    _homeKey.currentState?._load(quiet: quiet);
    _medsKey.currentState?._load(quiet: quiet);
    _calendarRefresh.value++;
    _historyRefresh.value++;
  }

  @override
  void initState() {
    super.initState();
    _loadProfile();


    _autoMissTimer =
        Timer.periodic(const Duration(minutes: 1), (_) => _tickAutoMiss());

    // Redirect to login when session expires.
    _authSub = supabase.auth.onAuthStateChange.listen((data) {
      if (data.event == AuthChangeEvent.signedOut) {
        if (!mounted) return;
        Navigator.of(context).pushAndRemoveUntil(
          PageRouteBuilder(
            pageBuilder: (_, __, ___) => const LoginScreen(),
            transitionsBuilder: (_, a, __, c) =>
                FadeTransition(opacity: a, child: c),
            transitionDuration: const Duration(milliseconds: 350),
          ),
          (_) => false,
        );
      }
    });
  }

  @override
  void dispose() {
    _autoMissTimer?.cancel();
    _authSub?.cancel();
    super.dispose();
  }

  Future<void> _tickAutoMiss() async {
    if (!mounted) return;
    final uid = supabase.auth.currentUser?.id;
    if (uid == null) return;
    final changed = await _autoMiss(uid);
    if (changed) {
      _reloadAll(quiet: true);
    } else if (mounted) {
      // Trigger UI rebuild so countdown timers update.
      _homeKey.currentState?.setState(() {});
      _medsKey.currentState?.setState(() {});
    }
  }

  Future<void> _loadProfile() async {
    final user = supabase.auth.currentUser;
    if (user == null) return;
    try {
      final uid = user.id;
      final data = await supabase
          .from('profiles')
          .select('name, display_id')
          .eq('id', uid)
          .maybeSingle();
      if (data == null) {
        final meta = (user.userMetadata?['name'] as String?)?.trim() ?? '';
        if (mounted) {
          setState(() {
            _name = meta.isNotEmpty ? meta : 'Patient';
            _displayId = '';
            _profileLoaded = true;
          });
        }
        return;
      }
      final dbName = (data['name'] as String?)?.trim() ?? '';
      final metaName = (user.userMetadata?['name'] as String?)?.trim() ?? '';
      final resolved = dbName.isNotEmpty ? dbName : metaName;
      if (dbName.isEmpty && metaName.isNotEmpty) {
        supabase
            .from('profiles')
            .update({'name': metaName})
            .eq('id', uid)
            .then((_) {})
            .catchError((_) {});
      }
      if (mounted) {
        setState(() {
          _name = resolved.isNotEmpty ? resolved : 'Patient';
          _displayId = (data['display_id'] as String?) ?? '';
          _profileLoaded = true;
        });
      }
    } catch (e) {
      debugPrint('_loadProfile error: $e');
      final meta = (user.userMetadata?['name'] as String?)?.trim() ?? '';
      if (mounted) {
        setState(() {
          _name = meta.isNotEmpty ? meta : 'Patient';
          _profileLoaded = true;
        });
      }
    }
  }

  Future<void> _fullRefresh() async {
    await _loadProfile();
    final uid = supabase.auth.currentUser?.id;
    if (uid != null) await _autoMiss(uid);
    _reloadAll();
  }

  void _openSettings() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ValueListenableBuilder<ThemeMode>(
            valueListenable: themeNotifier,
            builder: (_, mode, __) => SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Dark Mode',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('Switch between light and dark theme'),
              value: mode == ThemeMode.dark,
              activeThumbColor: _kPrimary,
              onChanged: (v) =>
                  themeNotifier.value = v ? ThemeMode.dark : ThemeMode.light,
            ),
          ),
          const Divider(height: 1),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.logout_rounded, color: Colors.red),
            title: const Text('Sign Out',
                style:
                    TextStyle(color: Colors.red, fontWeight: FontWeight.w600)),
            onTap: () async {
              Navigator.pop(context);
              try {
                await supabase.auth.signOut();
              } catch (_) {}
              if (mounted) {
                Navigator.of(context).pushAndRemoveUntil(
                  PageRouteBuilder(
                    pageBuilder: (_, __, ___) => const LoginScreen(),
                    transitionsBuilder: (_, a, __, child) =>
                        FadeTransition(opacity: a, child: child),
                    transitionDuration: const Duration(milliseconds: 350),
                  ),
                  (_) => false,
                );
              }
            },
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0B1120) : const Color(0xFFF0F6FB),
      appBar: AppBar(
        backgroundColor: _kPrimary,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(['Home', 'My Medicines', 'Calendar', 'History'][_idx],
            style: const TextStyle(fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: _openSettings,
          ),
        ],
      ),
      body: IndexedStack(index: _idx, children: [
        _HomeTab(
          key: _homeKey,
          name: _name,
          displayId: _displayId,
          profileLoaded: _profileLoaded,
          onRefresh: _fullRefresh,
          onMedicineCompleted: () {
            _medsKey.currentState?._load(quiet: true);
            _historyRefresh.value++;
            _calendarRefresh.value++;
          },
        ),
        _MedsTab(
          key: _medsKey,
          onRefresh: _fullRefresh,
          onMedicineCompleted: () {
            _historyRefresh.value++;
            _calendarRefresh.value++;
            _homeKey.currentState?._load(quiet: true);
          },
        ),
        CalendarTab(refreshTrigger: _calendarRefresh),
        MedicalHistoryTab(refreshTrigger: _historyRefresh),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _idx,
        onDestinationSelected: (i) => setState(() => _idx = i),
        indicatorColor: _kPrimary.withValues(alpha: 0.15),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded, color: _kPrimary),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.medication_outlined),
            selectedIcon: Icon(Icons.medication_rounded, color: _kPrimary),
            label: 'My Medicines',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month_rounded, color: _kPrimary),
            label: 'Calendar',
          ),
          NavigationDestination(
            icon: Icon(Icons.fact_check_outlined),
            selectedIcon: Icon(Icons.fact_check_rounded, color: _kPrimary),
            label: 'History',
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// TAB — HOME
// =============================================================================
class _HomeTab extends StatefulWidget {
  final String name;
  final String displayId;
  final bool profileLoaded;
  final VoidCallback onRefresh;
  final VoidCallback? onMedicineCompleted;

  const _HomeTab({
    super.key,
    required this.name,
    required this.displayId,
    required this.profileLoaded,
    required this.onRefresh,
    this.onMedicineCompleted,
  });

  @override
  State<_HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<_HomeTab> {
  bool _loading = true;
  bool _loadInFlight = false;
  bool _hasError = false;
  int _totalActive = 0;
  int _takenToday = 0;
  int _missedOnActive = 0;
  List<Map<String, dynamic>> _doses = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!mounted) return;
    if (_loadInFlight && !quiet) return;
    _loadInFlight = true;
    if (!quiet) {
      setState(() {
        _loading = true;
        _hasError = false;
      });
    }
    try {
      final uid = supabase.auth.currentUser?.id;
      if (uid == null) {
        if (mounted) setState(() => _loading = false);
        return;
      }

      final rxRaw = await supabase
          .from('prescriptions')
          .select(
              'id, medicine_name, dosage, illness_name, frequency, duration_days, start_date, hospital_name, total_doses')
          .eq('patient_id', uid)
          .eq('is_active', true);
      final rxList = List<Map<String, dynamic>>.from(rxRaw);

      final now = DateTime.now();
      final todayDay = DateTime(now.year, now.month, now.day);

      int startedCount = 0;
      int missedCount = 0;
      final doses = <Map<String, dynamic>>[];
      for (final rx in rxList) {
        final startStr = rx['start_date'] as String?;
        final startDate = startStr != null ? DateTime.tryParse(startStr) : null;
        final startDay = startDate != null
            ? DateTime(startDate.year, startDate.month, startDate.day)
            : null;

        if (startDay != null && startDay.isAfter(todayDay)) continue;
        startedCount++;

        final logsRaw = List<Map<String, dynamic>>.from(await supabase
            .from('dosage_logs')
            .select('id, is_taken, is_missed')
            .eq('prescription_id', rx['id']));
        final takenCount = logsRaw.where((l) => l['is_taken'] == true).length;
        final rxMissedCount = logsRaw.where((l) => l['is_missed'] == true).length;
        missedCount += rxMissedCount;
        final frequency = rx['frequency'] as String? ?? 'Once daily';
        final durationDays = rx['duration_days'] as int? ?? 1;
        final dbTotal = rx['total_doses'] as int? ?? 0;
        final totalDoses =
            dbTotal > 0 ? dbTotal : durationDays * _doseCount(frequency);

        final log = await supabase
            .from('dosage_logs')
            .select('id, prescription_id, dose_number, scheduled_at')
            .eq('prescription_id', rx['id'])
            .eq('is_taken', false)
            .eq('is_missed', false)
            .order('dose_number', ascending: true)
            .limit(1)
            .maybeSingle();
        if (log != null) {
          doses.add({
            ...rx,
            ...log,
            'taken_count': takenCount,
            'missed_count': rxMissedCount,
            'total_doses': totalDoses,
          });
        }
      }

      final todayStart = DateTime.now()
          .toLocal()
          .copyWith(hour: 0, minute: 0, second: 0, millisecond: 0);
      final todayEnd = todayStart.add(const Duration(days: 1));
      final takenRaw = await supabase
          .from('dosage_logs')
          .select('id')
          .eq('patient_id', uid)
          .eq('is_taken', true)
          .gte('taken_at', todayStart.toUtc().toIso8601String())
          .lt('taken_at', todayEnd.toUtc().toIso8601String());

      if (mounted) {
        setState(() {
          _totalActive = startedCount;
          _takenToday = (takenRaw as List).length;
          _missedOnActive = missedCount;
          _doses = doses;
          _loading = false;
        });
      }
    } catch (e) {
      debugPrint('HomeTab._load error: $e');
      if (mounted && !quiet) {
        setState(() {
          _loading = false;
          _hasError = true;
        });
        AppSnackBar.showError(
            context, 'Could not load medicines. Pull to retry.');
      } else if (mounted) {
        setState(() => _loading = false);
      }
    } finally {
      _loadInFlight = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return RefreshIndicator(
      color: _kPrimary,
      onRefresh: () => _load(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          _HeaderCard(
            name: widget.name,
            displayId: widget.displayId,
            profileLoaded: widget.profileLoaded,
            totalActive: _totalActive,
            takenToday: _takenToday,
            isDark: isDark,
          ),
          const SizedBox(height: 22),
          Row(children: [
            const Text("Today's Medicines",
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const Spacer(),
            if (!_loading && _doses.isNotEmpty)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: _kPrimary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text('${_doses.length} pending',
                    style: const TextStyle(
                        fontSize: 12,
                        color: _kPrimary,
                        fontWeight: FontWeight.w600)),
              ),
          ]),
          const SizedBox(height: 12),
          if (_loading)
            ...List.generate(
                3, (i) => _SkeletonCard(isDark: isDark, delay: i * 120))
          else if (_hasError)
            _ErrorRetryCard(
              isDark: isDark,
              message: 'Could not load your medicines.',
              onRetry: _load,
            )
          else if (_doses.isEmpty)
            _AllDoneCard(
              allDone: _totalActive > 0 && _missedOnActive == 0,
              allMissed:
                  _totalActive > 0 && _missedOnActive > 0 && _doses.isEmpty,
              isDark: isDark,
            )
          else
            ..._doses.map(
              (d) => _DoseCard(
                key: ValueKey(d['id']),
                item: d,
                isDark: isDark,
                onTaken: () {
                  setState(() {
                    _doses.removeWhere((dose) => dose['id'] == d['id']);
                    _takenToday++;
                  });
                  _load(quiet: true);
                  widget.onMedicineCompleted?.call();
                },
              ),
            ),
        ],
      ),
    );
  }
}

// =============================================================================
// TAB — MY MEDICINES
// =============================================================================
class _MedsTab extends StatefulWidget {
  final VoidCallback onRefresh;
  final VoidCallback? onMedicineCompleted;
  const _MedsTab(
      {super.key, required this.onRefresh, this.onMedicineCompleted});
  @override
  State<_MedsTab> createState() => _MedsTabState();
}

class _MedsTabState extends State<_MedsTab> {
  bool _loading = true;
  bool _hasError = false;
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!mounted) return;
    if (!quiet) {
      setState(() {
        _loading = true;
        _hasError = false;
      });
    }
    try {
      final uid = supabase.auth.currentUser?.id;
      if (uid == null) {
        if (mounted) setState(() => _loading = false);
        return;
      }

      final rxRaw = await supabase
          .from('prescriptions')
          .select(
              'id, illness_name, medicine_name, dosage, frequency, duration_days, total_doses, start_date')
          .eq('patient_id', uid)
          .eq('is_active', true)
          .order('illness_name');
      final rxList = List<Map<String, dynamic>>.from(rxRaw);

      final now = DateTime.now();
      final todayDay = DateTime(now.year, now.month, now.day);

      final items = <Map<String, dynamic>>[];
      bool completedAny = false;
      for (final rx in rxList) {
        final startStr = rx['start_date'] as String?;
        final startDate = startStr != null ? DateTime.tryParse(startStr) : null;
        final startDay = startDate != null
            ? DateTime(startDate.year, startDate.month, startDate.day)
            : null;
        if (startDay != null && startDay.isAfter(todayDay)) continue;

        final logsRaw = List<Map<String, dynamic>>.from(await supabase
            .from('dosage_logs')
            .select('id, dose_number, scheduled_at, is_taken, is_missed')
            .eq('prescription_id', rx['id'])
            .order('dose_number', ascending: true));

        final frequency = rx['frequency'] as String? ?? 'Once daily';
        final durationDays = rx['duration_days'] as int? ?? 1;
        final dbTotal = rx['total_doses'] as int? ?? 0;
        final totalDoses =
            dbTotal > 0 ? dbTotal : durationDays * _doseCount(frequency);
        final takenDoses = logsRaw.where((l) => l['is_taken'] == true).length;
        final missedDoses = logsRaw.where((l) => l['is_missed'] == true).length;
        final remaining =
            (totalDoses - takenDoses - missedDoses).clamp(0, totalDoses);

        // All doses resolved — mark inactive and move to history
        if (remaining == 0) {
          _checkCompletion(rx['id'] as String);
          completedAny = true;
          continue;
        }

        final pendingLogs = logsRaw
            .where((l) => l['is_taken'] != true && l['is_missed'] != true)
            .toList()
          ..sort((a, b) =>
              (a['dose_number'] as int).compareTo(b['dose_number'] as int));
        final nextAt = pendingLogs.isNotEmpty
            ? pendingLogs.first['scheduled_at'] as String?
            : null;

        items.add({
          'medicine_name': rx['medicine_name'],
          'dosage': rx['dosage'],
          'illness_name': rx['illness_name'],
          'frequency': frequency,
          'duration_days': durationDays,
          'total_doses': totalDoses,
          'taken_doses': takenDoses,
          'missed_doses': missedDoses,
          'remaining_doses': remaining,
          'next_at': nextAt,
          'start_date': rx['start_date'],
        });
      }
      if (mounted) {
        setState(() {
          _items = items;
          _loading = false;
        });
      }
      if (completedAny) {
        widget.onMedicineCompleted?.call();
      }
    } catch (e) {
      debugPrint('MedsTab._load error: $e');
      if (mounted && !quiet) {
        setState(() {
          _loading = false;
          _hasError = true;
        });
        AppSnackBar.showError(
            context, 'Could not load medicines. Pull to retry.');
      } else if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Widget _buildGroupedList(bool isDark) {
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final item in _items) {
      final illness = item['illness_name'] as String? ?? 'Other';
      grouped.putIfAbsent(illness, () => []).add(item);
    }
    final groups = grouped.entries.toList();

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      itemCount: groups.fold<int>(0, (sum, g) => sum + 1 + g.value.length),
      itemBuilder: (_, rawIndex) {
        int cursor = 0;
        for (final group in groups) {
          if (rawIndex == cursor) {
            return _IllnessHeader(name: group.key, isDark: isDark);
          }
          cursor++;
          final itemIdx = rawIndex - cursor;
          if (itemIdx < group.value.length) {
            return _MedicineStatsCard(
                item: group.value[itemIdx], isDark: isDark);
          }
          cursor += group.value.length;
        }
        return const SizedBox.shrink();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return RefreshIndicator(
      color: _kPrimary,
      onRefresh: () => _load(),
      child: _loading
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: List.generate(
                  3, (i) => _SkeletonCard(isDark: isDark, delay: i * 120)),
            )
          : _hasError
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  children: [
                    _ErrorRetryCard(
                      isDark: isDark,
                      message: 'Could not load medicines.',
                      onRetry: _load,
                    ),
                  ],
                )
              : _items.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: const [
                        _EmptyState(
                          icon: Icons.medication_outlined,
                          title: 'No Active Medicines',
                          subtitle:
                              'Your current prescriptions will appear here.',
                        ),
                      ],
                    )
                  : _buildGroupedList(isDark),
    );
  }
}

class _IllnessHeader extends StatelessWidget {
  final String name;
  final bool isDark;
  const _IllnessHeader({required this.name, required this.isDark});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 10),
      child: Row(children: [
        Container(
          width: 4,
          height: 20,
          decoration: BoxDecoration(
              color: _kPrimary, borderRadius: BorderRadius.circular(2)),
        ),
        const SizedBox(width: 10),
        Text(name,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
      ]),
    );
  }
}

class _MedicineStatsCard extends StatelessWidget {
  final Map<String, dynamic> item;
  final bool isDark;
  const _MedicineStatsCard({required this.item, required this.isDark});

  @override
  Widget build(BuildContext context) {
    final medicineName = item['medicine_name'] as String? ?? 'Medicine';
    final dosage = item['dosage'] as String? ?? '';
    final frequency = item['frequency'] as String? ?? 'Once daily';
    final durationDays = item['duration_days'] as int? ?? 1;
    final total = item['total_doses'] as int? ?? 0;
    final taken = item['taken_doses'] as int? ?? 0;
    final missed = item['missed_doses'] as int? ?? 0;
    final remaining = item['remaining_doses'] as int? ?? 0;
    final nextAt = item['next_at'] as String?;
    final completed = taken + missed;
    final progress = total == 0 ? 0.0 : (completed / total).clamp(0.0, 1.0);
    final pct = (progress * 100).round();
    final nextDue =
        nextAt != null ? DateTime.tryParse(nextAt)?.toLocal() : null;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF111827) : Colors.white,
        borderRadius: BorderRadius.circular(_kRadius),
        boxShadow: isDark
            ? []
            : [
                BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 14,
                    offset: const Offset(0, 3))
              ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(medicineName,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700)),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: _kPrimary.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text('$pct%',
                  style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: _kPrimary)),
            ),
          ]),
          const SizedBox(height: 2),
          Text('$dosage · $frequency · $durationDays days',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade500)),
          const SizedBox(height: 10),
          Stack(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 10,
                backgroundColor:
                    isDark ? const Color(0xFF1F2937) : const Color(0xFFE5E7EB),
                valueColor: AlwaysStoppedAnimation<Color>(
                  missed > 0 && taken == 0
                      ? const Color(0xFFDC2626)
                      : missed > 0
                          ? Colors.orange
                          : _kPrimary,
                ),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            _MiniChip(
                count: taken, label: 'Taken', color: const Color(0xFF16A34A)),
            const SizedBox(width: 8),
            _MiniChip(
                count: missed, label: 'Missed', color: const Color(0xFFDC2626)),
            const SizedBox(width: 8),
            _MiniChip(count: remaining, label: 'Left', color: Colors.grey),
          ]),
          if (nextDue != null) ...[
            const SizedBox(height: 8),
            Row(children: [
              Icon(Icons.schedule_rounded,
                  size: 14, color: Colors.grey.shade400),
              const SizedBox(width: 4),
              Text('Next: ${_fmt12(nextDue)}',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade500)),
            ]),
          ],
        ]),
      ),
    );
  }
}

class _MiniChip extends StatelessWidget {
  final int count;
  final String label;
  final Color color;
  const _MiniChip(
      {required this.count, required this.label, required this.color});
  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 4),
          Text('$count $label',
              style: TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w600, color: color)),
        ],
      );
}

// =============================================================================
// DOSE CARD  (StatefulWidget — double-tap guard + spinner)
// =============================================================================
class _DoseCard extends StatefulWidget {
  final Map<String, dynamic> item;
  final bool isDark;
  final VoidCallback onTaken;
  const _DoseCard(
      {super.key,
      required this.item,
      required this.isDark,
      required this.onTaken});
  @override
  State<_DoseCard> createState() => _DoseCardState();
}

class _DoseCardState extends State<_DoseCard> {
  bool _taking = false;

  @override
  Widget build(BuildContext context) {
    final scheduledAt = widget.item['scheduled_at'] as String?;
    final currentDose = widget.item['dose_number'] as int? ?? 1;
    final rawState = _doseState(scheduledAt);
    final frequency = widget.item['frequency'] as String? ?? 'Once daily';
    final durationDays = widget.item['duration_days'] as int? ?? 1;
    final totalDoses = (widget.item['total_doses'] as int?) ??
        (durationDays * _doseCount(frequency));
    final intervalHrs = _intervalHours(frequency);
    final due =
        scheduledAt != null ? DateTime.tryParse(scheduledAt)?.toLocal() : null;
    final medicineName = widget.item['medicine_name'] as String? ?? 'Medicine';
    final dosage = widget.item['dosage'] as String? ?? '';
    final illnessName = widget.item['illness_name'] as String? ?? '';

    final takenCount = (widget.item['taken_count'] as int?) ?? 0;
    final missedBefore = (widget.item['missed_count'] as int?) ?? 0;

   
    final _DoseState state;
    if (currentDose == 1) {
      state = _DoseState.readyNow;
    } else if (rawState == _DoseState.waiting && missedBefore > 0) {
      state = _DoseState.readyNow;
    } else {
      state = rawState;
    }

    final isWaiting = state == _DoseState.waiting;
    final isMissed = state == _DoseState.missed;
    final isLocked = isWaiting || isMissed;

    // State visuals
    final Color stateColor;
    final IconData stateIcon;
    final String stateText;

    if (isMissed) {
      stateColor = const Color(0xFFDC2626);
      stateIcon = Icons.cancel_rounded;
      stateText = due != null ? 'Missed · was due at ${_fmt12(due)}' : 'Missed';
    } else if (isWaiting) {
      stateColor = Colors.grey;
      stateIcon = Icons.lock_clock_rounded;
      stateText = due != null
          ? 'Next dose ${_humanDiff(due)} · ${_fmt12(due)}'
          : 'Scheduled';
    } else {
      stateColor = _kPrimary;
      stateIcon = Icons.medication_rounded;
      if (currentDose == 1) {
        stateText = 'Take first dose to start schedule';
      } else if (missedBefore > 0) {
        stateText = 'Catch up — take now';
      } else {
        stateText = 'Ready to take now';
      }
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: widget.isDark ? const Color(0xFF111827) : Colors.white,
        borderRadius: BorderRadius.circular(_kRadius),
        boxShadow: widget.isDark
            ? []
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 14,
                  offset: const Offset(0, 3),
                )
              ],
      ),
      child: Column(children: [
        // ── Top row ────────────────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: isLocked
                    ? Colors.grey.withValues(alpha: 0.12)
                    : _kPrimary.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(Icons.medication_rounded,
                  color: isLocked ? Colors.grey : _kPrimary, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
                child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(medicineName,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: isLocked ? Colors.grey.shade500 : null)),
                Text('$dosage · $illnessName',
                    style:
                        TextStyle(fontSize: 13, color: Colors.grey.shade500)),
              ],
            )),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: isLocked
                    ? Colors.grey.withValues(alpha: 0.10)
                    : _kPrimary.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text('$takenCount/$totalDoses',
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: isLocked ? Colors.grey : _kPrimary)),
            ),
          ]),
        ),

        // ── Status row ─────────────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 2),
          child: Row(children: [
            Icon(stateIcon, size: 15, color: stateColor),
            const SizedBox(width: 6),
            Expanded(
                child: Text(stateText,
                    style: TextStyle(
                        fontSize: 13,
                        color: stateColor,
                        fontWeight: FontWeight.w600))),
          ]),
        ),

        // ── Frequency info ─────────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '$frequency · $durationDays days · every ${intervalHrs}h',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade400),
            ),
          ),
        ),

        // ── Action ─────────────────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          child: SizedBox(
            width: double.infinity,
            child: isLocked
                // Locked pill (non-tappable)
                ? Container(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    decoration: BoxDecoration(
                      color: isMissed
                          ? const Color(0xFFDC2626).withValues(alpha: 0.08)
                          : (widget.isDark
                              ? const Color(0xFF1F2937)
                              : const Color(0xFFF3F4F6)),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isMissed
                            ? const Color(0xFFDC2626).withValues(alpha: 0.30)
                            : (widget.isDark
                                ? const Color(0xFF374151)
                                : const Color(0xFFE5E7EB)),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          isMissed
                              ? Icons.cancel_rounded
                              : Icons.lock_clock_rounded,
                          size: 18,
                          color: isMissed
                              ? const Color(0xFFDC2626)
                              : Colors.grey.shade400,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          isMissed
                              ? (due != null
                                  ? 'Missed · due ${_fmt12(due)}'
                                  : 'Missed')
                              : (due != null
                                  ? 'Next dose at ${_fmt12(due)}'
                                  : 'Next dose scheduled'),
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                            color: isMissed
                                ? const Color(0xFFDC2626)
                                : Colors.grey.shade500,
                          ),
                        ),
                      ],
                    ),
                  )
                // Take Now button
                : ElevatedButton.icon(
                    onPressed: _taking ? null : () => _take(context),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _kPrimary,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: _kPrimary.withValues(alpha: 0.5),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    icon: _taking
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.check_circle_outline, size: 20),
                    label: Text(
                      _taking ? 'Saving…' : 'Take Now',
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 15),
                    ),
                  ),
          ),
        ),
      ]),
    );
  }

  Future<void> _take(BuildContext context) async {
    if (_taking) return;
    HapticFeedback.mediumImpact();
    setState(() => _taking = true);

    final logId = widget.item['id'] as String;
    final prescId = widget.item['prescription_id'] as String;
    final frequency = widget.item['frequency'] as String? ?? 'Once daily';
    final days = widget.item['duration_days'] as int? ?? 1;
    final currentDose = widget.item['dose_number'] as int? ?? 1;
    final totalDoses =
        (widget.item['total_doses'] as int?) ?? (days * _doseCount(frequency));
    final interval = _intervalHours(frequency);
    final now = DateTime.now().toUtc();

    final patientId = supabase.auth.currentUser?.id;
    if (patientId == null) {
      if (context.mounted) {
        AppSnackBar.showError(
            context, 'Session expired. Please sign in again.');
      }
      if (mounted) setState(() => _taking = false);
      return;
    }

    // Window guard for dose 2+ (dose 1 has no window — patient starts anytime)
    if (currentDose > 1) {
      final scheduledRaw = widget.item['scheduled_at'] as String?;
      if (scheduledRaw != null) {
        final scheduled = DateTime.tryParse(scheduledRaw)?.toUtc();
        if (scheduled != null &&
            now.difference(scheduled).inMinutes.abs() > 30) {
          if (context.mounted) {
            AppSnackBar.showError(context, 'Dose window has passed.');
          }
          if (mounted) setState(() => _taking = false);
          return;
        }
      }
    }

    try {
      final rpcResult = await supabase.rpc('take_dose', params: {
        'p_log_id': logId,
      });

      final result = rpcResult as Map<String, dynamic>? ?? {};
      if (result['ok'] != true) {
        final err = result['error'] as String? ?? 'Unknown error';
        debugPrint('_take: take_dose RPC failed: $err');
        if (context.mounted) {
          AppSnackBar.showError(context, 'Could not save dose: $err');
        }
        if (mounted) setState(() => _taking = false);
        return;
      }

      final medName = widget.item['medicine_name'] as String? ?? '';
      final medDosage = widget.item['dosage'] as String? ?? '';
      final illnessName = widget.item['illness_name'] as String? ?? '';
      final rxHospital = widget.item['hospital_name'] as String?;

      String? doctorId;
      String? patientName;
      String? doctorName;
      if (currentDose == 1) {
        final rxRows = List<Map<String, dynamic>>.from(await supabase
            .from('prescriptions')
            .select('doctor_id, patient_name, doctor_name, hospital_name')
            .eq('id', prescId)
            .limit(1));
        final rxRow = rxRows.isEmpty ? null : rxRows.first;
        doctorId = rxRow?['doctor_id'] as String?;
        patientName = rxRow?['patient_name'] as String?;
        doctorName = rxRow?['doctor_name'] as String?;
      } else {
        final doseRows = List<Map<String, dynamic>>.from(await supabase
            .from('dosage_logs')
            .select('taken_at, doctor_id, patient_name, doctor_name')
            .eq('prescription_id', prescId)
            .eq('dose_number', 1)
            .limit(1));
        final dose1 = doseRows.isEmpty ? null : doseRows.first;
        doctorId = dose1?['doctor_id'] as String?;
        patientName = dose1?['patient_name'] as String?;
        doctorName = dose1?['doctor_name'] as String?;
      }

      if (currentDose < totalDoses) {
        final DateTime t0;
        if (currentDose == 1) {
          t0 = now;
        } else {
          final firstRows = List<Map<String, dynamic>>.from(await supabase
              .from('dosage_logs')
              .select('taken_at')
              .eq('prescription_id', prescId)
              .eq('dose_number', 1)
              .eq('is_taken', true)
              .limit(1));
          final firstDose = firstRows.isEmpty ? null : firstRows.first;
          t0 = firstDose != null
              ? (DateTime.tryParse(firstDose['taken_at'] as String)?.toUtc() ??
                  now)
              : now;
        }

        final existingLogs = List<Map<String, dynamic>>.from(
          await supabase
              .from('dosage_logs')
              .select('dose_number')
              .eq('prescription_id', prescId)
              .gt('dose_number', currentDose),
        );
        final existingNumbers =
            existingLogs.map((l) => l['dose_number'] as int).toSet();

        final inserts = <Map<String, dynamic>>[];
        for (int d = currentDose + 1; d <= totalDoses; d++) {
          if (existingNumbers.contains(d)) continue;
          final scheduledAt = t0.add(Duration(hours: interval * (d - 1)));
          inserts.add({
            'prescription_id': prescId,
            'patient_id': patientId,
            if (doctorId != null) 'doctor_id': doctorId,
            'dose_number': d,
            'scheduled_at': scheduledAt.toIso8601String(),
            'is_taken': false,
            'is_missed': false,
            'medicine_name': medName,
            'dosage_amount': medDosage,
            'illness_name': illnessName,
            'frequency': frequency,
            'duration_days': days,
            'total_doses': totalDoses,
            if (patientName != null) 'patient_name': patientName,
            if (doctorName != null) 'doctor_name': doctorName,
            if (rxHospital != null) 'hospital_name': rxHospital,
          });
        }
        if (inserts.isNotEmpty) {
          final inserted = List<Map<String, dynamic>>.from(
            await supabase
                .from('dosage_logs')
                .insert(inserts)
                .select('id, scheduled_at'),
          );
          // Schedule push notifications for every new dose
          for (final row in inserted) {
            final sAt = DateTime.tryParse(row['scheduled_at'] as String);
            if (sAt != null) {
              NotificationService.instance.scheduleDoseNotification(
                logId: row['id'] as String,
                medicineName: medName,
                dosage: medDosage,
                scheduledAtUtc: sAt.toUtc(),
              );
            }
          }
        }
      }

      NotificationService.instance.cancelDoseNotification(logId);
      await _checkCompletion(prescId);

      if (context.mounted) {
        HapticFeedback.heavyImpact();
        AppSnackBar.showSuccess(
          context,
          currentDose < totalDoses
              ? 'Dose $currentDose/$totalDoses taken!'
              : 'All doses completed!',
        );
        widget.onTaken();
      }
    } on PostgrestException catch (e) {
      debugPrint('DoseCard._take Postgrest error: $e');
      if (context.mounted) {
        AppSnackBar.showError(context, 'Database error: ${e.message}');
      }
    } catch (e) {
      debugPrint('DoseCard._take error: $e');
      if (context.mounted) {
        AppSnackBar.showError(
            context, 'Could not save dose. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _taking = false);
    }
  }
}

// =============================================================================
// HEADER CARD
// =============================================================================
class _HeaderCard extends StatelessWidget {
  final String name;
  final String displayId;
  final bool profileLoaded;
  final int totalActive;
  final int takenToday;
  final bool isDark;

  const _HeaderCard({
    required this.name,
    required this.displayId,
    required this.profileLoaded,
    required this.totalActive,
    required this.takenToday,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final h = DateTime.now().hour;
    final greeting = h < 12
        ? '🌤 Good Morning'
        : h < 17
            ? '☀️ Good Afternoon'
            : '🌙 Good Evening';
    final label = totalActive == 0
        ? 'No active medicines'
        : '$totalActive active medicine${totalActive == 1 ? "" : "s"}';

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
          )
        ],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(greeting,
            style: TextStyle(
                color: Colors.white.withValues(alpha: 0.85),
                fontSize: 14,
                fontWeight: FontWeight.w500)),
        const SizedBox(height: 8),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 400),
          child: profileLoaded
              ? Text(name,
                  key: const ValueKey('n'),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5))
              : Container(
                  key: const ValueKey('l'),
                  height: 28,
                  width: 180,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.20),
                    borderRadius: BorderRadius.circular(6),
                  )),
        ),
        const SizedBox(height: 6),
        if (displayId.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(displayId,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.5)),
          ),
        const SizedBox(height: 16),
        Row(children: [
          const Icon(Icons.medication_rounded, color: Colors.white, size: 18),
          const SizedBox(width: 8),
          Text(label,
              style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.90),
                  fontSize: 14,
                  fontWeight: FontWeight.w600)),
          const Spacer(),
          if (takenToday > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.20),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.check_circle_rounded,
                    color: Colors.white, size: 14),
                const SizedBox(width: 4),
                Text('$takenToday taken today',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
              ]),
            ),
        ]),
      ]),
    );
  }
}

// =============================================================================
// ALL DONE CARD
// =============================================================================
class _AllDoneCard extends StatelessWidget {
  final bool allDone;
  final bool allMissed;
  final bool isDark;
  const _AllDoneCard({
    required this.allDone,
    this.allMissed = false,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    if (allMissed) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1B0D0D) : const Color(0xFFFEF2F2),
          borderRadius: BorderRadius.circular(_kRadius),
          border: Border.all(
              color: const Color(0xFFDC2626).withValues(alpha: 0.30)),
        ),
        child: Column(children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
                color: const Color(0xFFDC2626).withValues(alpha: 0.12),
                shape: BoxShape.circle),
            child: const Icon(Icons.warning_amber_rounded,
                color: Color(0xFFDC2626), size: 40),
          ),
          const SizedBox(height: 16),
          const Text(
            'Missed Doses',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            'Some doses were missed. Stay on track with your next dose!',
            style: TextStyle(
                color: Colors.grey.shade500, fontSize: 13, height: 1.5),
            textAlign: TextAlign.center,
          ),
        ]),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0D1B12) : const Color(0xFFF0FFF4),
        borderRadius: BorderRadius.circular(_kRadius),
        border:
            Border.all(color: const Color(0xFF16A34A).withValues(alpha: 0.30)),
      ),
      child: Column(children: [
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
              color: const Color(0xFF16A34A).withValues(alpha: 0.12),
              shape: BoxShape.circle),
          child: const Icon(Icons.check_circle_rounded,
              color: Color(0xFF16A34A), size: 40),
        ),
        const SizedBox(height: 16),
        Text(
          allDone ? 'All Caught Up!' : 'No Medicines Yet',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          allDone
              ? 'All pending doses taken. Stay healthy!'
              : "Your doctor hasn't prescribed any medicines yet.",
          style:
              TextStyle(color: Colors.grey.shade500, fontSize: 13, height: 1.5),
          textAlign: TextAlign.center,
        ),
      ]),
    );
  }
}

// =============================================================================
// EMPTY STATE
// =============================================================================
class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 80),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 60, color: Colors.grey.shade300),
          const SizedBox(height: 18),
          Text(title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(subtitle,
              style: TextStyle(color: Colors.grey.shade500, height: 1.5),
              textAlign: TextAlign.center),
        ]),
      );
}

// =============================================================================
// SKELETON LOADING CARD
// =============================================================================
class _SkeletonCard extends StatefulWidget {
  final bool isDark;
  final int delay;
  const _SkeletonCard({required this.isDark, this.delay = 0});
  @override
  State<_SkeletonCard> createState() => _SkeletonCardState();
}

class _SkeletonCardState extends State<_SkeletonCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 900))
      ..repeat(reverse: true);
    _opacity = Tween(begin: 0.3, end: 0.7).animate(_ctrl);
    if (widget.delay > 0) {
      Future.delayed(Duration(milliseconds: widget.delay), () {
        if (mounted) _ctrl.forward();
      });
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        height: 90,
        decoration: BoxDecoration(
          color:
              widget.isDark ? const Color(0xFF1F2937) : const Color(0xFFE5E7EB),
          borderRadius: BorderRadius.circular(_kRadius),
        ),
      ),
    );
  }
}

// =============================================================================
// ERROR + RETRY CARD
// =============================================================================
class _ErrorRetryCard extends StatelessWidget {
  final bool isDark;
  final String message;
  final VoidCallback onRetry;
  const _ErrorRetryCard({
    required this.isDark,
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1B1010) : const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(_kRadius),
        border:
            Border.all(color: const Color(0xFFDC2626).withValues(alpha: 0.25)),
      ),
      child: Column(children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
              color: const Color(0xFFDC2626).withValues(alpha: 0.10),
              shape: BoxShape.circle),
          child: const Icon(Icons.wifi_off_rounded,
              color: Color(0xFFDC2626), size: 32),
        ),
        const SizedBox(height: 14),
        Text(message,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            textAlign: TextAlign.center),
        const SizedBox(height: 6),
        Text('Check your connection and try again.',
            style: TextStyle(
                color: Colors.grey.shade500, fontSize: 13, height: 1.4),
            textAlign: TextAlign.center),
        const SizedBox(height: 18),
        SizedBox(
          width: 140,
          child: OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Retry'),
            style: OutlinedButton.styleFrom(
              foregroundColor: _kPrimary,
              side: const BorderSide(color: _kPrimary),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),
      ]),
    );
  }
}
