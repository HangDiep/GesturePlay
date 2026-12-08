import '../survival/round_result.dart';

class PlayerProfile {
  const PlayerProfile({
    required this.id,
    required this.displayName,
    this.email = '',
    this.role = 'user',
    this.isActive = true,
    this.createdAt,
    this.preview = false,
  });
  final String id, displayName, email, role;
  final bool isActive, preview;
  final DateTime? createdAt;

  bool get isAdmin => role == 'admin';

  Map<String, dynamic> toJson() => {
    'id': id,
    'display_name': displayName,
    'email': email,
    'role': role,
    'is_active': isActive,
    if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
  };
  factory PlayerProfile.fromJson(Map<String, dynamic> json) => PlayerProfile(
    id: json['id'] as String,
    displayName: json['display_name'] as String,
    email: (json['email'] as String?) ?? '',
    role: (json['role'] as String?) ?? 'user',
    isActive: (json['is_active'] as bool?) ?? true,
    createdAt: json['created_at'] != null ? DateTime.tryParse(json['created_at'] as String) : null,
  );
  PlayerProfile renamed(String name) =>
      PlayerProfile(
        id: id,
        displayName: name,
        email: email,
        role: role,
        isActive: isActive,
        createdAt: createdAt,
        preview: preview,
      );
}

class AdminStats {
  const AdminStats({
    required this.totalUsers,
    required this.activeUsers,
    required this.lockedUsers,
    required this.adminUsers,
    required this.totalGames,
    required this.totalWon,
    required this.totalLost,
    required this.winRate,
    required this.totalSeconds,
    required this.totalKills,
    this.bestScoreEasy,
    this.bestScoreNormal,
  });

  final int totalUsers, activeUsers, lockedUsers, adminUsers;
  final int totalGames, totalWon, totalLost, totalKills;
  final double winRate, totalSeconds;
  final int? bestScoreEasy, bestScoreNormal;

  factory AdminStats.fromJson(Map<String, dynamic> json) => AdminStats(
    totalUsers: (json['total_users'] as num?)?.toInt() ?? 0,
    activeUsers: (json['active_users'] as num?)?.toInt() ?? 0,
    lockedUsers: (json['locked_users'] as num?)?.toInt() ?? 0,
    adminUsers: (json['admin_users'] as num?)?.toInt() ?? 0,
    totalGames: (json['total_games'] as num?)?.toInt() ?? 0,
    totalWon: (json['total_won'] as num?)?.toInt() ?? 0,
    totalLost: (json['total_lost'] as num?)?.toInt() ?? 0,
    winRate: (json['win_rate'] as num?)?.toDouble() ?? 0.0,
    totalSeconds: (json['total_seconds'] as num?)?.toDouble() ?? 0.0,
    totalKills: (json['total_kills'] as num?)?.toInt() ?? 0,
    bestScoreEasy: (json['best_score_easy'] as num?)?.toInt(),
    bestScoreNormal: (json['best_score_normal'] as num?)?.toInt(),
  );
}

class AdminUserSummary {
  const AdminUserSummary({
    required this.id,
    required this.displayName,
    required this.email,
    required this.role,
    required this.isActive,
    this.createdAt,
    this.lastLoginAt,
    this.totalGames = 0,
    this.wonGames = 0,
    this.practiceCompleted = 0,
  });

  final String id, displayName, email, role;
  final bool isActive;
  final DateTime? createdAt, lastLoginAt;
  final int totalGames, wonGames, practiceCompleted;

  bool get isAdmin => role == 'admin';

  factory AdminUserSummary.fromJson(Map<String, dynamic> json) => AdminUserSummary(
    id: json['id'] as String,
    displayName: json['display_name'] as String,
    email: (json['email'] as String?) ?? '',
    role: (json['role'] as String?) ?? 'user',
    isActive: (json['is_active'] as bool?) ?? true,
    createdAt: json['created_at'] != null ? DateTime.tryParse(json['created_at'] as String) : null,
    lastLoginAt: json['last_login_at'] != null ? DateTime.tryParse(json['last_login_at'] as String) : null,
    totalGames: (json['total_games'] as num?)?.toInt() ?? 0,
    wonGames: (json['won_games'] as num?)?.toInt() ?? 0,
    practiceCompleted: (json['practice_completed'] as num?)?.toInt() ?? 0,
  );
}

class AdminPracticeLesson {
  const AdminPracticeLesson({
    required this.lessonId,
    required this.title,
    required this.completed,
    required this.attempts,
    this.completedAt,
    this.lastPracticedAt,
  });

  final String lessonId, title;
  final bool completed;
  final int attempts;
  final DateTime? completedAt, lastPracticedAt;

  factory AdminPracticeLesson.fromJson(Map<String, dynamic> json) => AdminPracticeLesson(
    lessonId: json['lesson_id'] as String,
    title: json['title'] as String,
    completed: (json['completed'] as bool?) ?? false,
    attempts: (json['attempts'] as num?)?.toInt() ?? 0,
    completedAt: json['completed_at'] != null ? DateTime.tryParse(json['completed_at'] as String) : null,
    lastPracticedAt: json['last_practiced_at'] != null ? DateTime.tryParse(json['last_practiced_at'] as String) : null,
  );
}

class AdminRoundItem {
  const AdminRoundItem({
    required this.id,
    required this.userId,
    required this.displayName,
    required this.email,
    required this.playedAt,
    this.endedAt,
    required this.won,
    required this.seconds,
    required this.score,
    required this.kills,
    required this.cores,
    required this.shots,
    required this.hits,
    required this.accuracy,
    required this.health,
    required this.difficulty,
    required this.controls,
    required this.reason,
    required this.weapon,
    this.ammo,
    this.reserve,
    this.medkits,
  });

  final String id, userId, displayName, email;
  final DateTime playedAt;
  final DateTime? endedAt;
  final bool won;
  final double seconds;
  final int score, kills, cores, shots, hits, accuracy;
  final double health;
  final String difficulty, controls, reason, weapon;
  final int? ammo, reserve, medkits;

  factory AdminRoundItem.fromJson(Map<String, dynamic> json) => AdminRoundItem(
    id: json['id'] as String,
    userId: json['user_id'] as String,
    displayName: (json['display_name'] as String?) ?? '',
    email: (json['email'] as String?) ?? '',
    playedAt: DateTime.parse(json['played_at'] as String),
    endedAt: json['ended_at'] != null ? DateTime.tryParse(json['ended_at'] as String) : null,
    won: json['won'] as bool,
    seconds: (json['seconds'] as num).toDouble(),
    score: (json['score'] as num).toInt(),
    kills: (json['kills'] as num).toInt(),
    cores: (json['cores'] as num).toInt(),
    shots: (json['shots'] as num).toInt(),
    hits: (json['hits'] as num).toInt(),
    accuracy: (json['accuracy'] as num).toInt(),
    health: (json['health'] as num).toDouble(),
    difficulty: (json['difficulty'] as String?) ?? 'normal',
    controls: (json['controls'] as String?) ?? '',
    reason: (json['reason'] as String?) ?? '',
    weapon: (json['weapon'] as String?) ?? '',
    ammo: (json['ammo'] as num?)?.toInt(),
    reserve: (json['reserve'] as num?)?.toInt(),
    medkits: (json['medkits'] as num?)?.toInt(),
  );
}

abstract interface class AdminGateway {
  Future<AdminStats> fetchAdminStats();
  Future<List<AdminUserSummary>> fetchAdminUsers({String? query, String? role, bool? isActive, int offset = 0, int limit = 50});
  Future<Map<String, dynamic>> fetchAdminUserDetail(String userId);
  Future<void> setUserActive(String userId, bool isActive);
  Future<void> setUserRole(String userId, String role);
  Future<List<AdminRoundItem>> fetchAdminResults({
    String? userId,
    String? query,
    String? difficulty,
    bool? won,
    String? startDate,
    String? endDate,
    int offset = 0,
    int limit = 50,
  });
  Future<AdminRoundItem> fetchAdminResultDetail(String roundId);
  Future<Map<String, dynamic>> fetchAdminPractice({String? query});
}

/// Optional online data capabilities; camera options remain device-specific.
abstract interface class AccountDataGateway {
  Future<Map<String, dynamic>> fetchSettings();
  Future<void> saveSettings(Map<String, dynamic> values);
  Future<List<Map<String, dynamic>>> practiceProgress();
  Future<void> savePractice(Map<String, dynamic> attempt);
}

/// The UI depends on this boundary; configure the online implementation once
/// the project's public URL/key and database are supplied.
abstract interface class AccountGateway {
  bool get configured;
  Future<PlayerProfile> signIn(String email, String password);
  Future<PlayerProfile> signUp(String name, String email, String password);
  Future<void> signOut();
  Future<PlayerProfile> rename(String name);
  Future<List<RoundResult>> history();

  /// Atomically upsert by (playerId, result.id). Verify the authenticated owner.
  /// A retry of an already committed round must return success, not insert again.
  Future<void> saveResult(RoundResult result, {required String playerId});
}

class AccountNotConfigured implements Exception {
  const AccountNotConfigured();
  @override
  String toString() =>
      'Chưa kết nối dữ liệu tài khoản. Bạn có thể chọn Trải nghiệm giao diện bên dưới.';
}

class PendingAccountGateway implements AccountGateway {
  const PendingAccountGateway();
  @override
  bool get configured => false;
  @override
  Future<PlayerProfile> signIn(String email, String password) async =>
      throw const AccountNotConfigured();
  @override
  Future<PlayerProfile> signUp(
    String name,
    String email,
    String password,
  ) async => throw const AccountNotConfigured();
  @override
  Future<PlayerProfile> rename(String name) async =>
      throw const AccountNotConfigured();
  @override
  Future<void> signOut() async {}
  @override
  Future<List<RoundResult>> history() async =>
      throw const AccountNotConfigured();
  @override
  Future<void> saveResult(
    RoundResult result, {
    required String playerId,
  }) async => throw const AccountNotConfigured();
}
