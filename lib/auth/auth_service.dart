import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';

/// 로그인한 사람. 화면이 Supabase 타입을 직접 알 필요가 없게 감쌌다.
class Account {
  const Account({required this.id, required this.name, required this.email});

  /// 이름 규칙은 기존 웹과 같다: full_name → name → 이메일 앞부분.
  factory Account.from({
    required String id,
    String? email,
    Map<String, dynamic>? metadata,
  }) {
    final mail = email ?? '';
    final candidates = [
      metadata?['full_name'],
      metadata?['name'],
      mail.split('@').first,
    ];
    final name = candidates
        .whereType<String>()
        .map((e) => e.trim())
        .firstWhere((e) => e.isNotEmpty, orElse: () => '이름 없음');
    return Account(id: id, name: name, email: mail);
  }

  final String id;
  final String name;
  final String email;
}

/// 구글 로그인 (Supabase Auth). 기존 웹과 같은 프로젝트라 계정이 이어진다.
class AuthService extends ChangeNotifier {
  AuthService._(this._client) {
    final client = _client;
    if (client == null) return;
    _setUser(client.auth.currentUser);
    _sub = client.auth.onAuthStateChange.listen(
      (data) {
        error = null;
        _setUser(data.session?.user);
        notifyListeners();
      },
      onError: (Object e) {
        error = _message(e);
        notifyListeners();
      },
    );
  }

  /// 로그인 없이 목업으로 쓰는 상태 (env.json 이 없을 때, 테스트)
  AuthService.disabled() : this._(null);

  static Future<AuthService> start() async {
    if (!AppConfig.cloudEnabled) return AuthService.disabled();
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabaseAnonKey,
    );
    return AuthService._(Supabase.instance.client);
  }

  final SupabaseClient? _client;
  StreamSubscription<AuthState>? _sub;

  Account? account;

  /// 마지막 로그인 실패 안내문
  String? error;

  bool get enabled => _client != null;
  bool get needsLogin => enabled && account == null && !guest;

  /// 로그인 없이 둘러보는 중 (목업 데이터로 모든 화면을 볼 수 있다)
  bool guest = false;

  void continueAsGuest() {
    guest = true;
    notifyListeners();
  }

  void _setUser(User? u) {
    account = u == null
        ? null
        : Account.from(id: u.id, email: u.email, metadata: u.userMetadata);
  }

  /// 브라우저를 열어 구글 계정을 고른다. 결과는 앱 링크로 돌아온 뒤
  /// onAuthStateChange 로 들어온다.
  Future<void> signInWithGoogle() async {
    final client = _client;
    if (client == null) return;
    error = null;
    notifyListeners();
    try {
      final opened = await client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: AppConfig.authRedirect,
        queryParams: const {'prompt': 'select_account'},
      );
      if (!opened) error = '브라우저를 열지 못했어요';
    } catch (e) {
      error = _message(e);
    }
    notifyListeners();
  }

  Future<void> signOut() async {
    try {
      // 이 기기에서만 로그아웃한다. 웹 로그인은 그대로 둔다.
      await _client?.auth.signOut(scope: SignOutScope.local);
    } catch (e) {
      error = _message(e);
      notifyListeners();
    }
  }

  static String _message(Object e) {
    if (e is AuthRetryableFetchException) return '인터넷 연결을 확인해 주세요';
    if (e is AuthException) return '로그인하지 못했어요: ${e.message}';
    return '로그인하지 못했어요. 다시 시도해 주세요';
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

class AuthScope extends InheritedNotifier<AuthService> {
  const AuthScope({super.key, required AuthService auth, required super.child})
      : super(notifier: auth);

  static AuthService of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AuthScope>()!.notifier!;
}
