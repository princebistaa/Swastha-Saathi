
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../main.dart';
import '../../utils/app_helpers.dart';
import '../auth/login_screen.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ADMIN DASHBOARD  (shell + navigation)//

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({super.key});

  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  int _currentIndex = 0;

  Future<void> _logout() async {
    try {
      await supabase.auth.signOut();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (_) => false,
      );
    } catch (_) {
      if (!mounted) return;
      AppSnackBar.showError(context, 'Logout failed. Please try again.');
    }
  }

  void _openSettings() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ValueListenableBuilder<ThemeMode>(
              valueListenable: themeNotifier,
              builder: (context, mode, _) => SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Dark Mode',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text('Switch between light and dark theme'),
                value: mode == ThemeMode.dark,
                activeColor: kPrimaryColor,
                onChanged: (val) => themeNotifier.value =
                    val ? ThemeMode.dark : ThemeMode.light,
              ),
            ),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.logout_rounded, color: Colors.red),
              title: const Text('Logout',
                  style: TextStyle(
                      color: Colors.red, fontWeight: FontWeight.w600)),
              onTap: () {
                Navigator.pop(context);
                _logout();
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const pages = [AdminOverviewTab(), AdminUsersTab()];
    const titles = ['Admin Overview', 'Manage Users'];

    return Scaffold(
      appBar: AppBar(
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

// ─────────────────────────────────────────────────────────────────────────────
// TAB 1 — OVERVIEW  (stats cards + recent signups)
// ─────────────────────────────────────────────────────────────────────────────

class AdminOverviewTab extends StatefulWidget {
  const AdminOverviewTab({super.key});

  @override
  State<AdminOverviewTab> createState() => _AdminOverviewTabState();
}

class _AdminOverviewTabState extends State<AdminOverviewTab> {
  bool _loading = true;
  int _doctorCount = 0;
  int _patientCount = 0;
  List<Map<String, dynamic>> _recent = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      // Count doctors
      final doctorRes = await supabase
          .from('profiles')
          .select('id')
          .eq('role', 'doctor');

      final patientRes = await supabase
          .from('profiles')
          .select('id')
          .eq('role', 'patient');

      // 5 most recent signups
      final recentRows = List<Map<String, dynamic>>.from(
        await supabase
            .from('profiles')
            .select('id, name, display_id, role, created_at')
            .order('created_at', ascending: false)
            .limit(5),
      );

      if (!mounted) return;
      setState(() {
        _doctorCount = doctorRes.length;
        _patientCount = patientRes.length;
        _recent = recentRows;
        _loading = false;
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
      color: const Color(0xFF33B0F4),
      onRefresh: _load,
      child: ListView(
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          if (_loading)
            const Padding(
                padding: EdgeInsets.only(top: 60),
                child: Center(child: CircularProgressIndicator()))
          else ...[
            // ── Stats Row ──────────────────────────────────────────────
            Row(
              children: [
                Expanded(
                    child: _StatCard(
                  icon: Icons.local_hospital_rounded,
                  label: 'Total Doctors',
                  count: _doctorCount,
                  color: const Color(0xFF0EA5E9),
                  bgColor: const Color(0xFFE0F2FE),
                  darkBgColor: const Color(0xFF082F49),
                )),
                const SizedBox(width: 12),
                Expanded(
                    child: _StatCard(
                  icon: Icons.people_rounded,
                  label: 'Total Patients',
                  count: _patientCount,
                  color: const Color(0xFF10B981),
                  bgColor: const Color(0xFFD1FAE5),
                  darkBgColor: const Color(0xFF064E3B),
                )),
              ],
            ),
            const SizedBox(height: 20),

            // ── Recent Signups ─────────────────────────────────────────
            const Text('Recent Signups',
                style:
                    TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),

            if (_recent.isEmpty)
              Center(
                  child: Text('No users yet.',
                      style: TextStyle(color: muted)))
            else
              ..._recent.map((u) => _UserRow(user: u, showDelete: false)),
          ],
        ],
      ),
    );
  }
}


// ─────────────────────────────────────────────────────────────────────────────
// TAB 2 — USERS  (searchable list with delete)
// ─────────────────────────────────────────────────────────────────────────────

class AdminUsersTab extends StatefulWidget {
  const AdminUsersTab({super.key});

  @override
  State<AdminUsersTab> createState() => _AdminUsersTabState();
}

class _AdminUsersTabState extends State<AdminUsersTab> {
  bool _loading = true;
  List<Map<String, dynamic>> _all = [];
  List<Map<String, dynamic>> _filtered = [];
  final _searchCtrl = TextEditingController();
  String _selectedRole = 'All';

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
    setState(() => _loading = true);
    try {
      final rows = List<Map<String, dynamic>>.from(
        await supabase
            .from('profiles')
            .select('id, name, display_id, role, email, created_at')
            .order('created_at', ascending: false),
      );

      if (!mounted) return;
      setState(() {
        _all = rows;
        _filtered = rows;
        _loading = false;
      });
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
        final name = (u['name'] ?? '').toString().toLowerCase();
        final id = (u['display_id'] ?? '').toString().toLowerCase();
        final email = (u['email'] ?? '').toString().toLowerCase();
        final roleMatch =
            _selectedRole == 'All' || u['role'] == _selectedRole.toLowerCase();
        final textMatch =
            name.contains(q) || id.contains(q) || email.contains(q);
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
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete User',
            style: TextStyle(fontWeight: FontWeight.w700)),
        content: Text(
          'Are you sure you want to delete "${user['name']}" (${user['display_id']})?\n\n'
          'This will remove all their prescriptions and dosage records.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10))),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      final userId = user['id'] as String;

      // Calls a SECURITY DEFINER RPC that deletes from auth.users
      // (See the SQL patch in the README / response notes)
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

    return Column(
      children: [
        // ── Search bar ────────────────────────────────────────────────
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
                      onPressed: () {
                        _searchCtrl.clear();
                        _filter();
                      })
                  : null,
            ),
          ),
        ),

        // ── Role filter chips ─────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            scrollDirection: Axis.horizontal,
            child: Row(
              children: ['All', 'Patient', 'Doctor', 'Admin'].map((r) {
                final active = _selectedRole == r;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(r),
                    selected: active,
                    onSelected: (_) => _setRoleFilter(r),
                    selectedColor: kPrimaryColor.withOpacity(0.2),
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

        // ── User list ─────────────────────────────────────────────────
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
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.separated(
                        physics: const ClampingScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        itemCount: _filtered.length,
                        separatorBuilder: (_, __) =>
                            const SizedBox(height: 10),
                        itemBuilder: (_, i) => _UserRow(
                          user: _filtered[i],
                          showDelete: true,
                          onDelete: () => _deleteUser(_filtered[i]),
                        ),
                      ),
                    ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// SHARED WIDGETS
// ─────────────────────────────────────────────────────────────────────────────

class _StatCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final int count;
  final Color color;
  final Color bgColor;
  final Color darkBgColor;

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
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? darkBgColor : bgColor,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withOpacity(0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(height: 14),
          Text(
            '$count',
            style: TextStyle(
                fontSize: 32, fontWeight: FontWeight.w800, color: color),
          ),
          const SizedBox(height: 4),
          Text(label,
              style: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

// Role badge colour map
Color _roleColor(String? role) {
  switch (role) {
    case 'doctor':
      return const Color(0xFF0EA5E9);
    case 'admin':
      return const Color(0xFF8B5CF6);
    default:
      return const Color(0xFF10B981);
  }
}

class _UserRow extends StatelessWidget {
  final Map<String, dynamic> user;
  final bool showDelete;
  final VoidCallback? onDelete;

  const _UserRow({
    required this.user,
    required this.showDelete,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = Theme.of(context).textTheme.bodySmall?.color;
    final role = user['role'] as String? ?? 'patient';
    final roleColor = _roleColor(role);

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
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: roleColor.withOpacity(0.15),
            child: Text(
              (user['name'] ?? 'U').substring(0, 1).toUpperCase(),
              style: TextStyle(
                  color: roleColor, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(user['name'] ?? 'Unknown',
                    style:
                        const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(user['display_id'] ?? '',
                    style: TextStyle(fontSize: 12, color: muted)),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: roleColor.withOpacity(0.12),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              role[0].toUpperCase() + role.substring(1),
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: roleColor),
            ),
          ),
          if (showDelete) ...[
            const SizedBox(width: 8),
            IconButton(
              onPressed: onDelete,
              icon:
                  const Icon(Icons.delete_outline_rounded, color: Colors.red),
              tooltip: 'Delete user',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
            ),
          ],
        ],
      ),
    );
  }
}
