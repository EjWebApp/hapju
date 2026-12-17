/// 빌드할 때 `--dart-define-from-file=env.json` 으로 넣는 값.
/// anon key 는 공개용 키다. 데이터 보호는 Supabase 의 RLS 정책이 맡는다.
class AppConfig {
  AppConfig._();

  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// 값이 없으면 로그인 없이 목업으로만 동작한다.
  static const cloudEnabled = supabaseUrl != '' && supabaseAnonKey != '';

  /// 구글 로그인 뒤 앱으로 돌아오는 주소.
  /// AndroidManifest.xml, Info.plist, Supabase 의 Redirect URLs 와 같아야 한다.
  static const authRedirect = 'hapju://login-callback';
}
