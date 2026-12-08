import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../survival/round_result.dart';
import 'models.dart';

class AccountFailure implements Exception {
  const AccountFailure(this.message, {this.status, this.unavailable = false});
  final String message;
  final int? status;
  final bool unavailable;
  @override
  String toString() => message;
}

abstract interface class SessionStore {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> clear();
}

class SecureSessionStore implements SessionStore {
  const SecureSessionStore();
  static const _storage = FlutterSecureStorage();
  static const _key = 'gestureplay.account.session.v1';
  @override
  Future<String?> read() => _storage.read(key: _key);
  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);
  @override
  Future<void> clear() => _storage.delete(key: _key);
}

class _Session {
  const _Session(this.token, this.expires, this.player);
  final String token;
  final DateTime expires;
  final PlayerProfile player;
}

/// Real HTTP implementation. PostgreSQL credentials never enter Flutter.
class ApiAccountGateway extends ChangeNotifier
    implements AccountGateway, AccountDataGateway, AdminGateway {
  ApiAccountGateway({
    http.Client? client,
    this.store = const SecureSessionStore(),
    this.timeout = const Duration(seconds: 8),
    String? serverUrl,
  }) : _client = client ?? http.Client(),
       _serverUrl = serverUrl ?? defaultUrl;

  final http.Client _client;
  final SessionStore store;
  final Duration timeout;
  String _serverUrl;
  _Session? _session;
  bool offline = false, needsSignIn = false;
  String? notice;
  bool _disposed = false;
  String get serverUrl => _serverUrl;
  String get storageScope => Uri.encodeComponent(_serverUrl);
  PlayerProfile? get player => _session?.player;
  static String get defaultUrl {
    const defined = String.fromEnvironment('GESTUREPLAY_API_URL');
    if (defined.isNotEmpty) return normalizeUrl(defined);
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? 'http://10.0.2.2:8000'
        : 'http://127.0.0.1:8000';
  }

  static String normalizeUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.port < 1 ||
        uri.port > 65535) {
      throw const AccountFailure(
        'Nhập địa chỉ máy chủ hợp lệ, ví dụ http://192.168.1.10:8000.',
      );
    }
    final h = uri.host.toLowerCase();
    final octets = h.split('.').map(int.tryParse).toList();
    final ipv4 =
        octets.length == 4 &&
        octets.every((n) => n != null && n >= 0 && n <= 255);
    final private =
        h == 'localhost' ||
        h == '::1' ||
        ipv4 &&
            (octets[0] == 127 ||
                octets[0] == 10 ||
                octets[0] == 192 && octets[1] == 168 ||
                octets[0] == 172 && octets[1]! >= 16 && octets[1]! <= 31);
    if (uri.scheme == 'http' && !private) {
      throw const AccountFailure(
        'Máy chủ trên Internet cần địa chỉ HTTPS. HTTP chỉ dùng trong mạng nội bộ.',
      );
    }
    return uri.toString().replaceFirst(RegExp(r'/+$'), '');
  }

  Future<void> initialize() async {
    final p = await SharedPreferences.getInstance();
    final saved = p.getString('account.serverUrl');
    _serverUrl = normalizeUrl(saved ?? _serverUrl);
  }

  @override
  bool get configured => true;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> setServerUrl(String value) async {
    if (_session != null) {
      throw const AccountFailure('Đăng xuất trước khi đổi máy chủ tài khoản.');
    }
    final url = normalizeUrl(value);
    final p = await SharedPreferences.getInstance();
    if (!await p.setString('account.serverUrl', url)) {
      throw const AccountFailure(
        'Chưa lưu được địa chỉ máy chủ trên thiết bị.',
      );
    }
    _serverUrl = url;
    notice = null;
    _changed();
  }

  Future<dynamic> _request(
    String method,
    String path, {
    Object? body,
    bool authenticated = true,
    String? token,
  }) async {
    final session = _session;
    if (authenticated && session == null && token == null) {
      throw const AccountFailure('Bạn cần đăng nhập lại.', status: 401);
    }
    final request = http.Request(method, Uri.parse('$_serverUrl/api$path'))
      ..followRedirects = false
      ..headers['Accept'] = 'application/json';
    if (authenticated) {
      request.headers['Authorization'] = 'Bearer ${token ?? session!.token}';
    }
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    http.Response response;
    try {
      response = await (() async => http.Response.fromStream(
        await _client.send(request),
      ))().timeout(timeout);
    } catch (_) {
      offline = true;
      _changed();
      throw const AccountFailure(
        'Không kết nối được máy chủ tài khoản. Kiểm tra địa chỉ máy chủ, Wi-Fi và dịch vụ đang chạy.',
        unavailable: true,
      );
    }
    if (authenticated && token == null && !identical(session, _session)) {
      throw const AccountFailure('Tài khoản đã thay đổi. Yêu cầu cũ đã dừng.');
    }
    dynamic data;
    try {
      data = response.bodyBytes.isEmpty
          ? null
          : jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      throw const AccountFailure(
        'Máy chủ trả dữ liệu không hợp lệ. Kiểm tra lại địa chỉ kết nối.',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (response.statusCode == 401 &&
          authenticated &&
          token == null &&
          identical(session, _session)) {
        _session = null;
        needsSignIn = true;
        notice =
            'Phiên đăng nhập đã hết hạn. Kết quả đang chờ vẫn được giữ trên thiết bị; đăng nhập lại để gửi.';
        await store.clear();
      }
      offline = response.statusCode >= 500;
      _changed();
      throw AccountFailure(
        data is Map && data['detail'] is String
            ? data['detail'] as String
            : 'Yêu cầu chưa thành công. Vui lòng thử lại.',
        status: response.statusCode,
        unavailable: response.statusCode >= 500,
      );
    }
    if (offline) {
      offline = false;
      _changed();
    }
    return data;
  }

  Future<void> checkConnection() async {
    final data = await _request('GET', '/health', authenticated: false);
    if (data is! Map ||
        data['service'] != 'gestureplay' ||
        data['schema'] != 2) {
      throw const AccountFailure(
        'Địa chỉ này chưa phải máy chủ GesturePlay tương thích.',
      );
    }
  }

  Future<void> _persist(_Session session) => store.write(
    jsonEncode({
      'server': _serverUrl,
      'token': session.token,
      'expires_at': session.expires.toUtc().toIso8601String(),
      'player': session.player.toJson(),
    }),
  );

  Future<PlayerProfile?> restoreSession() async {
    final text = await store.read();
    if (text == null) return null;
    try {
      final data = jsonDecode(text) as Map<String, dynamic>;
      if (data['server'] != _serverUrl) return null;
      final expiry = DateTime.parse(data['expires_at'] as String);
      if (!expiry.isAfter(DateTime.now())) {
        await store.clear();
        notice = 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
        return null;
      }
      _session = _Session(
        data['token'] as String,
        expiry,
        PlayerProfile.fromJson(
          Map<String, dynamic>.from(data['player'] as Map),
        ),
      );
    } catch (_) {
      await store.clear();
      notice = 'Chưa đọc được phiên đăng nhập cũ. Vui lòng đăng nhập lại.';
      return null;
    }
    try {
      final data = await _request('GET', '/me');
      final current = _session!;
      _session = _Session(
        current.token,
        current.expires,
        PlayerProfile.fromJson(Map<String, dynamic>.from(data as Map)),
      );
      await _persist(_session!);
    } on AccountFailure catch (e) {
      if (e.status == 401) return null;
      if (!e.unavailable) rethrow;
      offline = true; // A previously signed-in player can keep playing offline.
    }
    needsSignIn = false;
    return _session?.player;
  }

  Future<PlayerProfile> _authenticate(
    String path,
    Map<String, String> body,
  ) async {
    final data = Map<String, dynamic>.from(
      await _request('POST', path, body: body, authenticated: false) as Map,
    );
    final session = _Session(
      data['token'] as String,
      DateTime.parse(data['expires_at'] as String),
      PlayerProfile.fromJson(Map<String, dynamic>.from(data['player'] as Map)),
    );
    try {
      await _persist(session);
    } catch (_) {
      try {
        await _request('POST', '/auth/logout', token: session.token);
      } catch (_) {
        /* No local session was kept. */
      }
      throw const AccountFailure(
        'Chưa lưu được phiên đăng nhập an toàn. Kiểm tra bộ nhớ thiết bị rồi thử lại.',
      );
    }
    _session = session;
    needsSignIn = false;
    notice = null;
    offline = false;
    _changed();
    return session.player;
  }

  @override
  Future<PlayerProfile> signIn(String email, String password) => _authenticate(
    '/auth/login',
    {'email': email.trim(), 'password': password},
  );
  @override
  Future<PlayerProfile> signUp(String name, String email, String password) =>
      _authenticate('/auth/register', {
        'display_name': name.trim(),
        'email': email.trim(),
        'password': password,
      });

  @override
  Future<void> signOut() async {
    final old = _session;
    // Drop the local session immediately, even when the server is unreachable.
    await store.clear();
    _session = null;
    needsSignIn = false;
    notice = null;
    if (old != null) {
      try {
        await _request('POST', '/auth/logout', token: old.token);
      } catch (_) {
        notice =
            'Đã đăng xuất trên thiết bị. Máy chủ đang mất kết nối nên phiên từ xa sẽ hết hạn theo thời hạn đã cấp.';
      }
    }
    _changed();
  }

  @override
  Future<PlayerProfile> rename(String name) async {
    final data = await _request(
      'PATCH',
      '/me',
      body: {'display_name': name.trim()},
    );
    final current = _session!;
    final updated = PlayerProfile.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
    _session = _Session(current.token, current.expires, updated);
    await _persist(_session!);
    _changed();
    return updated;
  }

  @override
  Future<List<RoundResult>> history() async {
    final owner = _session;
    final rows = <RoundResult>[];
    int? offset = 0;
    while (offset != null) {
      final data =
          await _request('GET', '/results?limit=200&offset=$offset') as Map;
      if (!identical(owner, _session)) {
        throw const AccountFailure('Tài khoản đã thay đổi.');
      }
      rows.addAll(
        (data['items'] as List).map(
          (r) => RoundResult.fromJson(Map<String, dynamic>.from(r as Map)),
        ),
      );
      final next = data['next_offset'] as int?;
      if (next != null && next <= offset) {
        throw const AccountFailure('Máy chủ trả trang lịch sử không hợp lệ.');
      }
      offset = next;
    }
    return rows;
  }

  @override
  Future<void> saveResult(
    RoundResult result, {
    required String playerId,
  }) async {
    if (_session?.player.id != playerId) {
      throw const AccountFailure('Kết quả thuộc tài khoản khác.');
    }
    await _request('PUT', '/results/${result.id}', body: result.toJson());
  }

  @override
  Future<Map<String, dynamic>> fetchSettings() async =>
      Map<String, dynamic>.from(await _request('GET', '/settings') as Map);
  @override
  Future<void> saveSettings(Map<String, dynamic> values) async {
    await _request('PUT', '/settings', body: values);
  }

  @override
  Future<List<Map<String, dynamic>>> practiceProgress() async =>
      (await _request('GET', '/practice') as List)
          .map((r) => Map<String, dynamic>.from(r as Map))
          .toList();
  @override
  Future<void> savePractice(Map<String, dynamic> attempt) async {
    await _request('PUT', '/practice/${attempt['id']}', body: attempt);
  }

  @override
  Future<AdminStats> fetchAdminStats() async {
    final data = await _request('GET', '/admin/stats');
    return AdminStats.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<List<AdminUserSummary>> fetchAdminUsers({
    String? query,
    String? role,
    bool? isActive,
    int offset = 0,
    int limit = 50,
  }) async {
    final params = <String, String>{
      'offset': '$offset',
      'limit': '$limit',
      if (query != null && query.isNotEmpty) 'query': query,
      if (role != null && role.isNotEmpty) 'role': role,
      if (isActive != null) 'is_active': '$isActive',
    };
    final uri = Uri(path: '/admin/users', queryParameters: params);
    final data = await _request('GET', uri.toString());
    final items = (data['items'] as List);
    return items
        .map((u) => AdminUserSummary.fromJson(Map<String, dynamic>.from(u as Map)))
        .toList();
  }

  @override
  Future<Map<String, dynamic>> fetchAdminUserDetail(String userId) async {
    final data = await _request('GET', '/admin/users/$userId');
    return Map<String, dynamic>.from(data as Map);
  }

  @override
  Future<void> setUserActive(String userId, bool isActive) async {
    await _request('PATCH', '/admin/users/$userId/status', body: {'is_active': isActive});
  }

  @override
  Future<void> setUserRole(String userId, String role) async {
    await _request('PATCH', '/admin/users/$userId/role', body: {'role': role});
  }

  @override
  Future<List<AdminRoundItem>> fetchAdminResults({
    String? userId,
    String? query,
    String? difficulty,
    bool? won,
    String? startDate,
    String? endDate,
    int offset = 0,
    int limit = 50,
  }) async {
    final params = <String, String>{
      'offset': '$offset',
      'limit': '$limit',
      if (userId != null && userId.isNotEmpty) 'user_id': userId,
      if (query != null && query.isNotEmpty) 'query': query,
      if (difficulty != null && difficulty.isNotEmpty) 'difficulty': difficulty,
      if (won != null) 'won': '$won',
      if (startDate != null && startDate.isNotEmpty) 'start_date': startDate,
      if (endDate != null && endDate.isNotEmpty) 'end_date': endDate,
    };
    final uri = Uri(path: '/admin/results', queryParameters: params);
    final data = await _request('GET', uri.toString());
    final items = (data['items'] as List);
    return items
        .map((r) => AdminRoundItem.fromJson(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  @override
  Future<AdminRoundItem> fetchAdminResultDetail(String roundId) async {
    final data = await _request('GET', '/admin/results/$roundId');
    return AdminRoundItem.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<Map<String, dynamic>> fetchAdminPractice({String? query}) async {
    final params = <String, String>{
      if (query != null && query.isNotEmpty) 'query': query,
    };
    final uri = Uri(path: '/admin/practice', queryParameters: params.isEmpty ? null : params);
    final data = await _request('GET', uri.toString());
    return Map<String, dynamic>.from(data as Map);
  }

  @override
  void dispose() {
    _disposed = true;
    _client.close();
    super.dispose();
  }
}
