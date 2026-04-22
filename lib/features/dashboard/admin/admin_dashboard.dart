

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../main.dart';
import '../../../utils/app_helpers.dart';
import '../../../screens/auth/login_screen.dart';

// =============================================================================
// ADMIN DASHBOARD (shell + navigation)
// =============================================================================
class AdminDashboard extends StatefulWidget {
  const AdminDashboard({super.key});
  @override State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  int    _currentIndex = 0;
  String _adminName    = '';

  @override
  void initState() {
    super.initState();
    _loadAdminName();
  }

  Future<void> _loadAdminName() async {
    final uid = supabase.auth.currentUser?.id;
    if (uid == null) return;
    try {
      final data = await supabase
          .from('profiles').select('name').eq('id', uid).maybeSingle();
      if (data == null) return;
      if (mounted) setState(() => _adminName = (data['name'] as String?) ?? '');
    } catch (_) {}
  }

  Future<void> _logout() async {
    try {
      await supabase.auth.signOut();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()), (_) => false);
    } catch (_) {
      if (!mounted) return;
      AppSnackBar.showError(context, 'Logout failed. Please try again.');
    }
  }

  Future<void> _editAdminName() async {
    final ctrl = TextEditingController(text: _adminName);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Name',
            style: TextStyle(fontWeight: FontWeight.w700)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            hintText: 'Admin name',
            prefixIcon: Icon(Icons.person_outline_rounded),
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('Save',
                  style: TextStyle(fontWeight: FontWeight.w700))), 
        ],
      ),
    );
    if (saved == null || saved.isEmpty || saved == _adminName) return;
    try {
      await supabase.from('profiles').update({'name': saved})
          .eq('id', supabase.auth.currentUser!.id);
      if (mounted) setState(() => _adminName = saved);
      if (mounted) AppSnackBar.showSuccess(context, 'Name updated!');
    } catch (_) {
      if (mounted) AppSnackBar.showError(context, 'Failed to update name.');
    }
  }

  void _openSettings() {
    showModalBottomSheet(
      context: context, showDragHandle: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          // ── Profile row ─────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(children: [
              CircleAvatar(
                backgroundColor: kPrimaryColor.withValues(alpha: 0.15),
                radius: 24,
                child: Text(
                  _adminName.isNotEmpty ? _adminName[0].toUpperCase() : 'A',
                  style: TextStyle(
                      color: kPrimaryColor,
                      fontSize: 20,
                      fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_adminName.isNotEmpty ? _adminName : 'Admin',
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 16)),
                Text('Administrator',
                    style: TextStyle(
                        fontSize: 12, color: Colors.grey.shade500)),
              ])),
              IconButton(
                icon: Icon(Icons.edit_rounded, color: kPrimaryColor),
                tooltip: 'Edit name',
                onPressed: () {
                  Navigator.pop(context);
                  _editAdminName();
                },
              ),
            ]),
          ),
          const Divider(height: 1),
          ValueListenableBuilder<ThemeMode>(
            valueListenable: themeNotifier,
            builder: (context, mode, _) => SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Dark Mode',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('Switch between light and dark theme'),
              value: mode == ThemeMode.dark,
              activeThumbColor: kPrimaryColor,
              onChanged: (val) => themeNotifier.value =
                  val ? ThemeMode.dark : ThemeMode.light,
            ),
          ),
          const Divider(height: 1),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.logout_rounded, color: Colors.red),
            title: const Text('Logout',
                style: TextStyle(color: Colors.red, fontWeight: FontWeight.w600)),
            onTap: () { Navigator.pop(context); _logout(); },
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages  = [const AdminOverviewTab(), const AdminUsersTab()];
    const titles = ['Admin Overview', 'Manage Users'];
    return Scaffold(
      appBar: AppBar(
        backgroundColor: kPrimaryColor,
        foregroundColor: Colors.white,
        title: Text(titles[_currentIndex],
            style: const TextStyle(fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
              icon: const Icon(Icons.settings_outlined),
              onPressed: _openSettings),
        ],
      ),
      body: pages[_currentIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (i) => setState(() => _currentIndex = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              selectedIcon: Icon(Icons.dashboard_rounded),
              label: 'Overview'),
          NavigationDestination(
              icon: Icon(Icons.manage_accounts_outlined),
              selectedIcon: Icon(Icons.manage_accounts_rounded),
              label: 'Users'),
        ],
      ),
    );
  }
}

// =============================================================================
// TAB 1 — OVERVIEW
// =============================================================================
class AdminOverviewTab extends StatefulWidget {
  const AdminOverviewTab({super.key});
  @override State<AdminOverviewTab> createState() => _AdminOverviewTabState();
}

class _AdminOverviewTabState extends State<AdminOverviewTab> {
  bool   _loading      = true;
  int    _doctorCount  = 0;
  int    _patientCount = 0;
  int    _activeRxCount = 0;
  int    _atRiskCount  = 0;
  int    _totalRxCount = 0;
  double _adherencePct = 0;
  List<Map<String, dynamic>> _recent = [];

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      // ── Basic counts ────────────────────────────────────────────────────
      final doctorRes  = await supabase.from('profiles').select('id').eq('role', 'doctor');
      final patientRes = await supabase.from('profiles').select('id').eq('role', 'patient');

      // ── Prescriptions ────────────────────────────────────────────────────
      final allRx    = List<Map<String, dynamic>>.from(
          await supabase.from('prescriptions').select('id, is_active') as List);
      final activeRx = allRx.where((r) => r['is_active'] == true).length;

      // ── At-risk patients today ────────────────────────────────────────────
      final todayStart = DateTime.now().toLocal()
          .copyWith(hour: 0, minute: 0, second: 0, millisecond: 0, microsecond: 0)
          .toUtc();
      final todayEnd = todayStart.add(const Duration(days: 1));
      final missedRaw = List<Map<String, dynamic>>.from(
          await supabase
              .from('dosage_logs')
              .select('patient_id')
              .eq('is_missed', true)
              .gte('scheduled_at', todayStart.toIso8601String())
              .lt('scheduled_at', todayEnd.toIso8601String()) as List);
      final atRiskIds = missedRaw.map((r) => r['patient_id'] as String).toSet();

      // ── Adherence (last 30 days) ──────────────────────────────────────────
      final ago30 = DateTime.now().subtract(const Duration(days: 30)).toUtc();
      final logs  = List<Map<String, dynamic>>.from(
          await supabase
              .from('dosage_logs')
              .select('is_taken, is_missed')
              .gte('scheduled_at', ago30.toIso8601String())
              .lt('scheduled_at', todayEnd.toIso8601String()) as List);
      final settled = logs.where((l) =>
          l['is_taken'] == true || l['is_missed'] == true).length;
      final taken   = logs.where((l) => l['is_taken'] == true).length;
      final adh     = settled > 0 ? taken / settled * 100.0 : 0.0;

      // ── Recent signups ────────────────────────────────────────────────────
      final recentRows = List<Map<String, dynamic>>.from(
          await supabase
              .from('profiles')
              .select('id, name, display_id, role, created_at')
              .order('created_at', ascending: false)
              .limit(6) as List);

      if (!mounted) return;
      setState(() {
        _doctorCount   = (doctorRes  as List).length;
        _patientCount  = (patientRes as List).length;
        _activeRxCount = activeRx;
        _totalRxCount  = allRx.length;
        _atRiskCount   = atRiskIds.length;
        _adherencePct  = adh;
        _recent        = recentRows;
        _loading       = false;
      });
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      AppSnackBar.showError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      AppSnackBar.showError(context, 'Could not load stats.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodySmall?.color;
    return RefreshIndicator(
      color: kPrimaryColor,
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(
            parent: ClampingScrollPhysics()),
        padding: const EdgeInsets.all(16),
        children: [
          if (_loading)
            const Padding(
                padding: EdgeInsets.only(top: 60),
                child: Center(child: CircularProgressIndicator()))
          else ...[
            // ── 2×2 Stats grid ────────────────────────────────────────
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 1.55,
              children: [
                _StatCard(
                  icon: Icons.local_hospital_rounded,
                  label: 'Total Doctors',
                  count: _doctorCount,
                  color: const Color(0xFF0EA5E9),
                  bgColor: const Color(0xFFE0F2FE),
                  darkBgColor: const Color(0xFF082F49),
                ),
                _StatCard(
                  icon: Icons.people_rounded,
                  label: 'Total Patients',
                  count: _patientCount,
                  color: const Color(0xFF10B981),
                  bgColor: const Color(0xFFD1FAE5),
                  darkBgColor: const Color(0xFF064E3B),
                ),
                _StatCard(
                  icon: Icons.medication_rounded,
                  label: 'Active Prescriptions',
                  count: _activeRxCount,
                  color: const Color(0xFF8B5CF6),
                  bgColor: const Color(0xFFEDE9FE),
                  darkBgColor: const Color(0xFF2E1065),
                ),
                _StatCard(
                  icon: Icons.warning_amber_rounded,
                  label: 'At Risk Today',
                  count: _atRiskCount,
                  color: const Color(0xFFEF4444),
                  bgColor: const Color(0xFFFEE2E2),
                  darkBgColor: const Color(0xFF450A0A),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // ── Adherence card ────────────────────────────────────────
            _AdherenceCard(pct: _adherencePct, totalRx: _totalRxCount),
            const SizedBox(height: 20),

            // ── Recent Signups ────────────────────────────────────────
            const Text('Recent Signups',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            if (_recent.isEmpty)
              Center(child: Text('No users yet.', style: TextStyle(color: muted)))
            else
              ..._recent.map((u) => _UserRow(user: u, showDelete: false)),
          ],
        ],
      ),
    );
  }
}

// =============================================================================
// TAB 2 — USERS (search + filter + delete)
// =============================================================================
class AdminUsersTab extends StatefulWidget {
  const AdminUsersTab({super.key});
  @override State<AdminUsersTab> createState() => _AdminUsersTabState();
}

class _AdminUsersTabState extends State<AdminUsersTab> {
  bool   _loading      = true;
  List<Map<String, dynamic>> _all      = [];
  List<Map<String, dynamic>> _filtered = [];
  final _searchCtrl  = TextEditingController();
  String _selectedRole = 'All';

  @override
  void initState() { super.initState(); _load(); _searchCtrl.addListener(_filter); }
  @override
  void dispose() { _searchCtrl.dispose(); super.dispose(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rows = List<Map<String, dynamic>>.from(
          await supabase
              .from('profiles')
              .select('id, name, display_id, role, email, created_at')
              .order('created_at', ascending: false) as List);
      if (!mounted) return;
      setState(() { _all = rows; _filtered = rows; _loading = false; });
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      AppSnackBar.showError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  void _filter() {
    final q = _searchCtrl.text.toLowerCase();
    setState(() {
      _filtered = _all.where((u) {
        final name      = (u['name']       ?? '').toString().toLowerCase();
        final id        = (u['display_id'] ?? '').toString().toLowerCase();
        final email     = (u['email']      ?? '').toString().toLowerCase();
        final roleMatch = _selectedRole == 'All' ||
            u['role'] == _selectedRole.toLowerCase();
        final textMatch = name.contains(q) || id.contains(q) || email.contains(q);
        return roleMatch && textMatch;
      }).toList();
    });
  }

  void _setRoleFilter(String role) {
    setState(() => _selectedRole = role);
    _filter();
  }

  Future<void> _deleteUser(Map<String, dynamic> user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete User',
            style: TextStyle(fontWeight: FontWeight.w700)),
        content: Text(
          'Are you sure you want to delete "${user['name']}" (${user['display_id']})?\n\n'
          'This will remove all their prescriptions and dosage records.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10))),
              child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final userId = user['id'] as String;
      await supabase.rpc('admin_delete_user', params: {'user_id': userId});
      if (!mounted) return;
      setState(() {
        _all.removeWhere((u) => u['id'] == userId);
        _filtered.removeWhere((u) => u['id'] == userId);
      });
      AppSnackBar.showSuccess(context, '${user['name']} has been deleted.');
    } on PostgrestException catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      AppSnackBar.showError(context, 'Could not delete user. Try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodySmall?.color;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: TextField(
          controller: _searchCtrl,
          decoration: InputDecoration(
            hintText: 'Search by name, ID or email…',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _searchCtrl.text.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.clear_rounded),
                    onPressed: () { _searchCtrl.clear(); _filter(); })
                : null,
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const ClampingScrollPhysics(),
          child: Row(
            children: ['All', 'Patient', 'Doctor', 'Admin'].map((r) {
              final active = _selectedRole == r;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilterChip(
                  label: Text(r),
                  selected: active,
                  onSelected: (_) => _setRoleFilter(r),
                  selectedColor: kPrimaryColor.withValues(alpha: 0.2),
                  checkmarkColor: kPrimaryColor,
                  labelStyle: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: active ? kPrimaryColor : null),
                ),
              );
            }).toList(),
          ),
        ),
      ),
      Expanded(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _filtered.isEmpty
                ? Center(
                    child: Text(
                      _all.isEmpty
                          ? 'No users found.'
                          : 'No results for "${_searchCtrl.text}".',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: muted),
                    ))
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.separated(
                      physics: const ClampingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      itemCount: _filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, i) => _UserRow(
                        user: _filtered[i],
                        showDelete: true,
                        onDelete: () => _deleteUser(_filtered[i]),
                      ),
                    ),
                  ),
      ),
    ]);
  }
}

// =============================================================================
// SHARED WIDGETS
// =============================================================================

// ── Adherence bar card ────────────────────────────────────────────────────────
class _AdherenceCard extends StatelessWidget {
  final double pct;
  final int    totalRx;
  const _AdherenceCard({required this.pct, required this.totalRx});

  @override
  Widget build(BuildContext context) {
    final isDark   = Theme.of(context).brightness == Brightness.dark;
    final fraction = (pct / 100).clamp(0.0, 1.0);
    final Color barColor = pct >= 80
        ? const Color(0xFF10B981)
        : pct >= 50 ? Colors.orange : const Color(0xFFEF4444);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C2333) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: isDark ? [] : [
          BoxShadow(color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 10, offset: const Offset(0, 4)),
        ],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.insights_rounded, color: kPrimaryColor, size: 18),
          const SizedBox(width: 8),
          const Expanded(
            child: Text('Overall Adherence (last 30 days)',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          ),
          Text('$totalRx total Rx',
              style: TextStyle(fontSize: 11, color: Colors.grey.shade500)),
        ]),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: fraction, minHeight: 10,
            backgroundColor: isDark
                ? Colors.grey.shade800 : Colors.grey.shade200,
            valueColor: AlwaysStoppedAnimation<Color>(barColor),
          ),
        ),
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(
            totalRx == 0
                ? 'No prescription data yet'
                : '${pct.toStringAsFixed(1)}% doses taken on time',
            style: TextStyle(fontSize: 12, color: barColor,
                fontWeight: FontWeight.w700),
          ),
          Text(
            pct >= 80 ? '🟢 Good' : pct >= 50 ? '🟡 Fair' : pct > 0 ? '🔴 Poor' : '',
            style: const TextStyle(fontSize: 12),
          ),
        ]),
      ]),
    );
  }
}

// ── Stat card ─────────────────────────────────────────────────────────────────
class _StatCard extends StatelessWidget {
  final IconData icon;
  final String   label;
  final int      count;
  final Color    color;
  final Color    bgColor;
  final Color    darkBgColor;

  const _StatCard({
    required this.icon,
    required this.label,
    required this.count,
    required this.color,
    required this.bgColor,
    required this.darkBgColor,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: isDark ? darkBgColor : bgColor,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                shape: BoxShape.circle),
            child: Icon(icon, color: color, size: 18),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text('$count',
                    style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: color)),
              ),
              Text(label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 11, fontWeight: FontWeight.w500)),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Role badge colour ─────────────────────────────────────────────────────────
Color _roleColor(String? role) {
  switch (role) {
    case 'doctor': return const Color(0xFF0EA5E9);
    case 'admin':  return const Color(0xFF8B5CF6);
    default:        return const Color(0xFF10B981);
  }
}

// ── User row tile ─────────────────────────────────────────────────────────────
class _UserRow extends StatelessWidget {
  final Map<String, dynamic> user;
  final bool         showDelete;
  final VoidCallback? onDelete;

  const _UserRow({
    required this.user,
    required this.showDelete,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final isDark     = Theme.of(context).brightness == Brightness.dark;
    final muted      = Theme.of(context).textTheme.bodySmall?.color;
    final role       = user['role'] as String? ?? 'patient';
    final roleColor  = _roleColor(role);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF111827) : Colors.grey.shade50,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: isDark
                ? const Color(0xFF1F2937)
                : const Color(0xFFE5E7EB)),
      ),
      child: Row(children: [
        CircleAvatar(
          backgroundColor: roleColor.withValues(alpha: 0.15),
          child: Text(
            ((user['name'] as String?)?.isNotEmpty == true
                ? (user['name'] as String)[0]
                : 'U').toUpperCase(),
            style: TextStyle(color: roleColor, fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(user['name'] ?? 'Unknown',
              style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(user['display_id'] ?? '',
              style: TextStyle(fontSize: 12, color: muted)),
        ])),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
              color: roleColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20)),
          child: Text(
            role[0].toUpperCase() + role.substring(1),
            style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.w600, color: roleColor),
          ),
        ),
        if (showDelete) ...[
          const SizedBox(width: 8),
          IconButton(
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline_rounded, color: Colors.red),
            tooltip: 'Delete user',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
        ],
      ]),
    );
  }
}
