import 'dart:async';
import 'package:flutter/material.dart';
import 'models.dart';
import 'ui.dart';

const Color crimson = Color(0xffdf6565);
const Color forest = Color(0xff67b57a);

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({
    super.key,
    required this.gateway,
    required this.currentAdminId,
  });

  final AccountGateway gateway;
  final String currentAdminId;

  AdminGateway get adminGateway => gateway as AdminGateway;

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  // Stats
  AdminStats? _stats;
  bool _loadingStats = false;
  String? _statsError;

  // Users
  final _searchUserCtrl = TextEditingController();
  List<AdminUserSummary> _users = [];
  bool _loadingUsers = false;
  String? _usersError;
  String _userRoleFilter = 'all'; // all, user, admin
  String _userStatusFilter = 'all'; // all, active, locked

  // Results
  final _searchResultCtrl = TextEditingController();
  List<AdminRoundItem> _results = [];
  bool _loadingResults = false;
  String? _resultsError;
  String _resultDifficulty = 'all'; // all, easy, normal
  String _resultOutcome = 'all'; // all, won, lost

  // Practice
  final _searchPracticeCtrl = TextEditingController();
  Map<String, dynamic>? _practiceData;
  bool _loadingPractice = false;
  String? _practiceError;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 4, vsync: this);
    _loadAll();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _searchUserCtrl.dispose();
    _searchResultCtrl.dispose();
    _searchPracticeCtrl.dispose();
    super.dispose();
  }

  void _loadAll() {
    _loadStats();
    _loadUsers();
    _loadResults();
    _loadPractice();
  }

  Future<void> _loadStats() async {
    setState(() {
      _loadingStats = true;
      _statsError = null;
    });
    try {
      final s = await widget.adminGateway.fetchAdminStats();
      if (mounted) setState(() => _stats = s);
    } catch (e) {
      if (mounted) setState(() => _statsError = e.toString());
    } finally {
      if (mounted) setState(() => _loadingStats = false);
    }
  }

  Future<void> _loadUsers() async {
    setState(() {
      _loadingUsers = true;
      _usersError = null;
    });
    try {
      final list = await widget.adminGateway.fetchAdminUsers(
        query: _searchUserCtrl.text.trim(),
        role: _userRoleFilter == 'all' ? null : _userRoleFilter,
        isActive: _userStatusFilter == 'all'
            ? null
            : (_userStatusFilter == 'active'),
      );
      if (mounted) setState(() => _users = list);
    } catch (e) {
      if (mounted) setState(() => _usersError = e.toString());
    } finally {
      if (mounted) setState(() => _loadingUsers = false);
    }
  }

  Future<void> _loadResults() async {
    setState(() {
      _loadingResults = true;
      _resultsError = null;
    });
    try {
      final list = await widget.adminGateway.fetchAdminResults(
        query: _searchResultCtrl.text.trim(),
        difficulty: _resultDifficulty == 'all' ? null : _resultDifficulty,
        won: _resultOutcome == 'all' ? null : (_resultOutcome == 'won'),
      );
      if (mounted) setState(() => _results = list);
    } catch (e) {
      if (mounted) setState(() => _resultsError = e.toString());
    } finally {
      if (mounted) setState(() => _loadingResults = false);
    }
  }

  Future<void> _loadPractice() async {
    setState(() {
      _loadingPractice = true;
      _practiceError = null;
    });
    try {
      final p = await widget.adminGateway.fetchAdminPractice(
        query: _searchPracticeCtrl.text.trim(),
      );
      if (mounted) setState(() => _practiceData = p);
    } catch (e) {
      if (mounted) setState(() => _practiceError = e.toString());
    } finally {
      if (mounted) setState(() => _loadingPractice = false);
    }
  }

  Future<void> _toggleLock(AdminUserSummary user) async {
    final willLock = user.isActive;
    if (user.id == widget.currentAdminId && willLock) {
      _snack('Bạn không thể tự khóa tài khoản của chính mình.');
      return;
    }
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: panel,
        title: Text(
          willLock ? 'Khóa tài khoản?' : 'Mở khóa tài khoản?',
          style: const TextStyle(color: cream),
        ),
        content: Text(
          willLock
              ? 'Tài khoản "${user.displayName}" (${user.email}) sẽ bị khóa ngay lập tức. Mọi phiên đăng nhập hiện tại sẽ bị hủy và người dùng không thể đăng nhập lại.'
              : 'Mở lại quyền đăng nhập cho tài khoản "${user.displayName}" (${user.email})?',
          style: const TextStyle(color: muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: willLock ? crimson : forest,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(willLock ? 'Khóa tài khoản' : 'Mở khóa'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await widget.adminGateway.setUserActive(user.id, !willLock);
      _snack(willLock ? 'Đã khóa tài khoản.' : 'Đã mở khóa tài khoản.');
      _loadUsers();
      _loadStats();
    } catch (e) {
      _snack('Lỗi: $e');
    }
  }

  Future<void> _toggleRole(AdminUserSummary user) async {
    final willMakeAdmin = !user.isAdmin;
    if (user.id == widget.currentAdminId && !willMakeAdmin) {
      _snack('Bạn không thể tự thu hồi quyền quản trị của chính mình.');
      return;
    }
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: panel,
        title: Text(
          willMakeAdmin ? 'Cấp quyền Admin?' : 'Thu hồi quyền Admin?',
          style: const TextStyle(color: cream),
        ),
        content: Text(
          willMakeAdmin
              ? 'Cấp quyền Quản trị viên cho "${user.displayName}" (${user.email})? Người này sẽ có toàn quyền xem thống kê, quản lý người chơi và phân quyền.'
              : 'Thu hồi quyền Quản trị viên của "${user.displayName}" (${user.email}), chuyển thành Người chơi thường (User)?',
          style: const TextStyle(color: muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: willMakeAdmin ? gold : panel,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              willMakeAdmin ? 'Cấp quyền Admin' : 'Chuyển về User',
              style: TextStyle(color: willMakeAdmin ? night : crimson),
            ),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await widget.adminGateway.setUserRole(user.id, willMakeAdmin ? 'admin' : 'user');
      _snack(willMakeAdmin ? 'Đã cấp quyền Admin.' : 'Đã chuyển về User.');
      _loadUsers();
      _loadStats();
    } catch (e) {
      _snack('Lỗi: $e');
    }
  }

  void _showUserDetail(AdminUserSummary user) async {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: night,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => FutureBuilder<Map<String, dynamic>>(
        future: widget.adminGateway.fetchAdminUserDetail(user.id),
        builder: (ctx, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const SizedBox(
              height: 350,
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (snap.hasError) {
            return SizedBox(
              height: 250,
              child: Center(
                child: Text('Lỗi tải chi tiết: ${snap.error}',
                    style: const TextStyle(color: crimson)),
              ),
            );
          }
          final data = snap.data!;
          final u = Map<String, dynamic>.from(data['user'] as Map);
          final practice = (data['practice'] as List)
              .map((p) => AdminPracticeLesson.fromJson(Map<String, dynamic>.from(p as Map)))
              .toList();
          final summary = Map<String, dynamic>.from(data['summary'] as Map);

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: .75,
            minChildSize: .4,
            maxChildSize: .95,
            builder: (_, scroll) => ListView(
              controller: scroll,
              padding: const EdgeInsets.all(22),
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: u['role'] == 'admin' ? gold : teal,
                      child: Icon(
                        u['role'] == 'admin' ? Icons.shield : Icons.person,
                        color: night,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            u['display_name'] as String,
                            style: const TextStyle(
                              color: cream,
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(u['email'] as String,
                              style: const TextStyle(color: muted, fontSize: 13)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                surface(
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _metricCol('Tổng ván', '${summary['total_games'] ?? 0}'),
                      _metricCol('Thắng', '${summary['won_games'] ?? 0}'),
                      _metricCol('Kỷ lục', '${summary['best_score'] ?? 0} đ'),
                      _metricCol('Hạ gục', '${summary['total_kills'] ?? 0} quái'),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Tiến độ 11 bài thực hành cử chỉ',
                  style: TextStyle(
                    color: cream,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                for (final lesson in practice)
                  Container(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    decoration: BoxDecoration(
                      color: panel,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: lesson.completed ? teal.withValues(alpha: .4) : const Color(0xff223a45),
                      ),
                    ),
                    child: ListTile(
                      dense: true,
                      leading: Icon(
                        lesson.completed ? Icons.check_circle : Icons.radio_button_unchecked,
                        color: lesson.completed ? teal : muted,
                        size: 20,
                      ),
                      title: Text(
                        lesson.title,
                        style: TextStyle(
                          color: lesson.completed ? cream : muted,
                          fontWeight: lesson.completed ? FontWeight.w600 : FontWeight.normal,
                        ),
                      ),
                      trailing: Text(
                        '${lesson.attempts} lần thử',
                        style: const TextStyle(color: muted, fontSize: 12),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showResultDetail(AdminRoundItem round) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: panel,
        title: Row(
          children: [
            Icon(
              round.won ? Icons.emoji_events : Icons.dangerous,
              color: round.won ? gold : crimson,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                round.won ? 'Chi tiết: SỐNG SÓT' : 'Chi tiết: HY SINH',
                style: TextStyle(
                  color: round.won ? gold : crimson,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Người chơi: ${round.displayName} (${round.email})',
                    style: const TextStyle(color: cream, fontWeight: FontWeight.bold)),
                Text('Thời gian chơi: ${_formatDate(round.playedAt)}',
                    style: const TextStyle(color: muted, fontSize: 12)),
                const Divider(color: Color(0xff304954), height: 24),
                _detailRow('Điểm số', '${round.score} điểm'),
                _detailRow('Thời gian sống sót', '${round.seconds.round()} giây'),
                _detailRow('Quái đã hạ', '${round.kills} quái'),
                _detailRow('Lõi năng lượng', '${round.cores}'),
                _detailRow('Độ chính xác', '${round.accuracy}% (${round.hits}/${round.shots} trúng)'),
                _detailRow('Máu còn lại', '${round.health.round()} / 100'),
                _detailRow('Độ khó', round.difficulty == 'easy' ? 'Dễ' : 'Bình thường'),
                _detailRow('Điều khiển', round.controls),
                const Divider(color: Color(0xff304954), height: 24),
                const Text('Tài nguyên cuối lượt:',
                    style: TextStyle(color: gold, fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 6),
                _detailRow('Vũ khí trang bị', round.weapon.isEmpty ? 'Không có' : round.weapon),
                _detailRow('Đạn trong băng', '${round.ammo ?? 0} viên'),
                _detailRow('Đạn dự trữ', '${round.reserve ?? 0} viên'),
                _detailRow('Túi cứu thương', '${round.medkits ?? 0} túi'),
                if (round.reason.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  note('Lý do kết thúc: ${round.reason}', color: muted, icon: Icons.info_outline),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(color: muted, fontSize: 13)),
        Text(value, style: const TextStyle(color: cream, fontWeight: FontWeight.w600, fontSize: 13)),
      ],
    ),
  );

  Widget _metricCol(String label, String value) => Column(
    children: [
      Text(value, style: const TextStyle(color: cream, fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      Text(label, style: const TextStyle(color: muted, fontSize: 12)),
    ],
  );

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 3)),
    );
  }

  String _formatDate(DateTime? dt) {
    if (dt == null) return '—';
    final l = dt.toLocal();
    return '${l.day.toString().padLeft(2, '0')}/${l.month.toString().padLeft(2, '0')}/${l.year} ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Quản Trị Hệ Thống (Admin)'),
        backgroundColor: night,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Tải lại toàn bộ',
            onPressed: _loadAll,
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          labelColor: gold,
          unselectedLabelColor: muted,
          indicatorColor: gold,
          tabs: const [
            Tab(icon: Icon(Icons.insights), text: 'Thống kê'),
            Tab(icon: Icon(Icons.people_outline), text: 'Người chơi'),
            Tab(icon: Icon(Icons.sports_esports_outlined), text: 'Lượt chơi'),
            Tab(icon: Icon(Icons.checklist_outlined), text: 'Thực hành'),
          ],
        ),
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xff15313b), night, Color(0xff172322)],
          ),
        ),
        child: TabBarView(
          controller: _tabs,
          children: [
            _buildStatsTab(),
            _buildUsersTab(),
            _buildResultsTab(),
            _buildPracticeTab(),
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // Tab 1: Thống kê hệ thống
  // =========================================================================
  Widget _buildStatsTab() {
    if (_loadingStats) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_statsError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Lỗi tải thống kê: $_statsError',
                  style: const TextStyle(color: crimson), textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(onPressed: _loadStats, child: const Text('Thử lại')),
            ],
          ),
        ),
      );
    }
    final s = _stats;
    if (s == null) return const SizedBox.shrink();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(22),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Tổng quan hệ thống người chơi & lượt đấu',
                  style: TextStyle(color: muted, fontSize: 14)),
              const SizedBox(height: 16),
              Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  statTile('Tổng tài khoản', '${s.totalUsers}', Icons.group),
                  statTile('Đang hoạt động', '${s.activeUsers}', Icons.verified_user_outlined),
                  statTile('Tài khoản bị khóa', '${s.lockedUsers}', Icons.lock_outline),
                  statTile('Quản trị viên', '${s.adminUsers}', Icons.shield_outlined),
                  statTile('Tổng lượt chơi', '${s.totalGames}', Icons.gamepad_outlined),
                  statTile('Tỷ lệ thắng', '${s.winRate}%', Icons.emoji_events_outlined),
                  statTile('Kỷ lục (Dễ)', '${s.bestScoreEasy ?? 0} đ', Icons.star_border),
                  statTile('Kỷ lục (Normal)', '${s.bestScoreNormal ?? 0} đ', Icons.military_tech_outlined),
                  statTile('Tổng quái diệt', '${s.totalKills}', Icons.pest_control_outlined),
                  statTile('Thời gian chơi', '${(s.totalSeconds / 60).round()} phút', Icons.timer_outlined),
                ],
              ),
              const SizedBox(height: 24),
              surface(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Tỷ lệ kết quả trận đấu',
                        style: TextStyle(color: cream, fontSize: 16, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 14),
                    LinearProgressIndicator(
                      value: s.totalGames > 0 ? s.totalWon / s.totalGames : 0,
                      backgroundColor: crimson,
                      color: teal,
                      minHeight: 12,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Sống sót: ${s.totalWon} trận (${s.winRate}%)',
                            style: const TextStyle(color: teal, fontSize: 12, fontWeight: FontWeight.bold)),
                        Text('Hy sinh: ${s.totalLost} trận',
                            style: const TextStyle(color: crimson, fontSize: 12, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // Tab 2: Quản lý người chơi
  // =========================================================================
  Widget _buildUsersTab() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          color: panel.withValues(alpha: .6),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 960),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchUserCtrl,
                          decoration: InputDecoration(
                            hintText: 'Tìm theo tên hoặc email…',
                            prefixIcon: const Icon(Icons.search, color: muted),
                            suffixIcon: _searchUserCtrl.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear, size: 18),
                                    onPressed: () {
                                      _searchUserCtrl.clear();
                                      _loadUsers();
                                    },
                                  )
                                : null,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
                          ),
                          onSubmitted: (_) => _loadUsers(),
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton.icon(
                        key: const ValueKey('admin-user-search-btn'),
                        onPressed: _loadUsers,
                        icon: const Icon(Icons.search, size: 18),
                        label: const Text('Tìm'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _chip('Tất cả trạng thái', _userStatusFilter == 'all', () {
                          setState(() => _userStatusFilter = 'all');
                          _loadUsers();
                        }),
                        _chip('Đang hoạt động', _userStatusFilter == 'active', () {
                          setState(() => _userStatusFilter = 'active');
                          _loadUsers();
                        }),
                        _chip('Bị khóa', _userStatusFilter == 'locked', () {
                          setState(() => _userStatusFilter = 'locked');
                          _loadUsers();
                        }),
                        const VerticalDivider(width: 20, color: Color(0xff304954)),
                        _chip('Tất cả vai trò', _userRoleFilter == 'all', () {
                          setState(() => _userRoleFilter = 'all');
                          _loadUsers();
                        }),
                        _chip('Admin', _userRoleFilter == 'admin', () {
                          setState(() => _userRoleFilter = 'admin');
                          _loadUsers();
                        }),
                        _chip('User', _userRoleFilter == 'user', () {
                          setState(() => _userRoleFilter = 'user');
                          _loadUsers();
                        }),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: _loadingUsers
              ? const Center(child: CircularProgressIndicator())
              : _usersError != null
              ? Center(child: Text('Lỗi: $_usersError', style: const TextStyle(color: crimson)))
              : _users.isEmpty
              ? const Center(child: Text('Không tìm thấy người chơi nào.', style: TextStyle(color: muted)))
              : ListView.builder(
                  padding: const EdgeInsets.all(18),
                  itemCount: _users.length,
                  itemBuilder: (ctx, i) {
                    final u = _users[i];
                    final isSelf = u.id == widget.currentAdminId;
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 960),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: panel,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: u.isAdmin ? gold.withValues(alpha: .5) : const Color(0xff273e48),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 20,
                                      backgroundColor: u.isAdmin ? gold : teal,
                                      child: Icon(
                                        u.isAdmin ? Icons.shield : Icons.person,
                                        color: night,
                                        size: 20,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  u.displayName,
                                                  style: const TextStyle(
                                                    color: cream,
                                                    fontSize: 16,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                              if (isSelf) ...[
                                                const SizedBox(width: 8),
                                                _badge('Bạn', gold.withValues(alpha: .2), gold),
                                              ],
                                              const SizedBox(width: 6),
                                              _badge(
                                                u.isAdmin ? 'Admin' : 'User',
                                                u.isAdmin ? gold.withValues(alpha: .2) : teal.withValues(alpha: .2),
                                                u.isAdmin ? gold : teal,
                                              ),
                                              const SizedBox(width: 6),
                                              _badge(
                                                u.isActive ? 'Hoạt động' : 'Đã khóa',
                                                u.isActive ? forest.withValues(alpha: .2) : crimson.withValues(alpha: .2),
                                                u.isActive ? forest : crimson,
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 3),
                                          Text(u.email, style: const TextStyle(color: muted, fontSize: 13)),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Text('Đăng ký: ${_formatDate(u.createdAt)}',
                                        style: const TextStyle(color: muted, fontSize: 11)),
                                    const Spacer(),
                                    Text(
                                      'Ván chơi: ${u.totalGames} (${u.wonGames} thắng)  •  Thực hành: ${u.practiceCompleted}/11',
                                      style: const TextStyle(color: cream, fontSize: 12),
                                    ),
                                  ],
                                ),
                                const Divider(color: Color(0xff233740), height: 20),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  alignment: WrapAlignment.end,
                                  children: [
                                    OutlinedButton.icon(
                                      icon: const Icon(Icons.info_outline, size: 16),
                                      label: const Text('Xem chi tiết'),
                                      onPressed: () => _showUserDetail(u),
                                    ),
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: u.isAdmin ? crimson : gold,
                                      ),
                                      icon: Icon(u.isAdmin ? Icons.person_remove : Icons.shield_outlined, size: 16),
                                      label: Text(u.isAdmin ? 'Thu hồi Admin' : 'Cấp quyền Admin'),
                                      onPressed: isSelf && u.isAdmin ? null : () => _toggleRole(u),
                                    ),
                                    FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: u.isActive ? crimson : forest,
                                      ),
                                      icon: Icon(u.isActive ? Icons.lock_outline : Icons.lock_open, size: 16),
                                      label: Text(u.isActive ? 'Khóa tài khoản' : 'Mở khóa'),
                                      onPressed: isSelf ? null : () => _toggleLock(u),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // =========================================================================
  // Tab 3: Quản lý kết quả chơi
  // =========================================================================
  Widget _buildResultsTab() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          color: panel.withValues(alpha: .6),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 960),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchResultCtrl,
                          decoration: InputDecoration(
                            hintText: 'Tìm theo người chơi hoặc email…',
                            prefixIcon: const Icon(Icons.search, color: muted),
                            suffixIcon: _searchResultCtrl.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear, size: 18),
                                    onPressed: () {
                                      _searchResultCtrl.clear();
                                      _loadResults();
                                    },
                                  )
                                : null,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
                          ),
                          onSubmitted: (_) => _loadResults(),
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton.icon(
                        key: const ValueKey('admin-result-search-btn'),
                        onPressed: _loadResults,
                        icon: const Icon(Icons.search, size: 18),
                        label: const Text('Lọc'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _chip('Mọi kết quả', _resultOutcome == 'all', () {
                          setState(() => _resultOutcome = 'all');
                          _loadResults();
                        }),
                        _chip('Sống sót (Thắng)', _resultOutcome == 'won', () {
                          setState(() => _resultOutcome = 'won');
                          _loadResults();
                        }),
                        _chip('Hy sinh (Thua)', _resultOutcome == 'lost', () {
                          setState(() => _resultOutcome = 'lost');
                          _loadResults();
                        }),
                        const VerticalDivider(width: 20, color: Color(0xff304954)),
                        _chip('Mọi độ khó', _resultDifficulty == 'all', () {
                          setState(() => _resultDifficulty = 'all');
                          _loadResults();
                        }),
                        _chip('Dễ', _resultDifficulty == 'easy', () {
                          setState(() => _resultDifficulty = 'easy');
                          _loadResults();
                        }),
                        _chip('Bình thường', _resultDifficulty == 'normal', () {
                          setState(() => _resultDifficulty = 'normal');
                          _loadResults();
                        }),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: _loadingResults
              ? const Center(child: CircularProgressIndicator())
              : _resultsError != null
              ? Center(child: Text('Lỗi: $_resultsError', style: const TextStyle(color: crimson)))
              : _results.isEmpty
              ? const Center(child: Text('Không có lượt chơi nào khớp với bộ lọc.', style: TextStyle(color: muted)))
              : ListView.builder(
                  padding: const EdgeInsets.all(18),
                  itemCount: _results.length,
                  itemBuilder: (ctx, i) {
                    final r = _results[i];
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 960),
                        child: Card(
                          color: panel,
                          margin: const EdgeInsets.only(bottom: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(
                              color: r.won ? teal.withValues(alpha: .5) : crimson.withValues(alpha: .5),
                            ),
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => _showResultDetail(r),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      _badge(
                                        r.won ? 'SỐNG SÓT' : 'HY SINH',
                                        r.won ? teal.withValues(alpha: .2) : crimson.withValues(alpha: .2),
                                        r.won ? teal : crimson,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '${r.displayName} (${r.email})',
                                          style: const TextStyle(color: cream, fontWeight: FontWeight.bold),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      Text(
                                        '${r.score} điểm',
                                        style: const TextStyle(
                                          color: gold,
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      Text('Thời gian: ${r.seconds.round()}s', style: const TextStyle(color: muted, fontSize: 12)),
                                      const SizedBox(width: 14),
                                      Text('Quái diệt: ${r.kills}', style: const TextStyle(color: muted, fontSize: 12)),
                                      const SizedBox(width: 14),
                                      Text('Độ chính xác: ${r.accuracy}%', style: const TextStyle(color: muted, fontSize: 12)),
                                      const Spacer(),
                                      Text(
                                        _formatDate(r.playedAt),
                                        style: const TextStyle(color: muted, fontSize: 11),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // =========================================================================
  // Tab 4: Theo dõi thực hành
  // =========================================================================
  Widget _buildPracticeTab() {
    if (_loadingPractice) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_practiceError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Lỗi: $_practiceError', style: const TextStyle(color: crimson)),
              const SizedBox(height: 16),
              FilledButton(onPressed: _loadPractice, child: const Text('Thử lại')),
            ],
          ),
        ),
      );
    }
    final data = _practiceData;
    if (data == null) return const SizedBox.shrink();

    final lessons = (data['lessons'] as List? ?? []);
    final users = (data['users'] as List? ?? []);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Tổng quan 11 bài luyện cử chỉ tay',
                  style: TextStyle(color: cream, fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final item in lessons)
                    Container(
                      width: 170,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: panel,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xff2b444f)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item['title'] as String,
                            style: const TextStyle(color: cream, fontWeight: FontWeight.bold, fontSize: 13),
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 6),
                          Text('${item['completed_users']} người xong',
                              style: const TextStyle(color: teal, fontSize: 12)),
                          Text('${item['total_attempts']} lần thử',
                              style: const TextStyle(color: muted, fontSize: 11)),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 28),
              Row(
                children: [
                  const Text('Tiến độ thực hành từng người chơi',
                      style: TextStyle(color: cream, fontSize: 18, fontWeight: FontWeight.bold)),
                  const Spacer(),
                  SizedBox(
                    width: 250,
                    child: TextField(
                      controller: _searchPracticeCtrl,
                      decoration: InputDecoration(
                        hintText: 'Tìm người chơi…',
                        prefixIcon: const Icon(Icons.search, size: 18, color: muted),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
                      ),
                      onSubmitted: (_) => _loadPractice(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              for (final u in users)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: panel,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xff233942)),
                  ),
                  child: ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      radius: 16,
                      backgroundColor: (u['completed_lessons'] as num? ?? 0) >= 11 ? forest : teal,
                      child: Text(
                        '${u['completed_lessons'] ?? 0}',
                        style: const TextStyle(color: night, fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                    ),
                    title: Text(u['display_name'] as String,
                        style: const TextStyle(color: cream, fontWeight: FontWeight.w600)),
                    subtitle: Text(u['email'] as String, style: const TextStyle(color: muted, fontSize: 12)),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${u['completed_lessons'] ?? 0}/11 bài',
                          style: TextStyle(
                            color: (u['completed_lessons'] as num? ?? 0) >= 11 ? forest : gold,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text('${u['total_attempts'] ?? 0} lần thử',
                            style: const TextStyle(color: muted, fontSize: 11)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) => Padding(
    padding: const EdgeInsets.only(right: 6),
    child: FilterChip(
      label: Text(label, style: TextStyle(color: selected ? night : cream, fontSize: 12)),
      selected: selected,
      selectedColor: gold,
      backgroundColor: const Color(0xff182f3a),
      checkmarkColor: night,
      onSelected: (_) => onTap(),
    ),
  );

  Widget _badge(String text, Color bg, Color fg) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      text,
      style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.bold),
    ),
  );
}

