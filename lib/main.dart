import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import 'auth/auth_service.dart';
import 'backend/supabase_backend.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/room_list_screen.dart';
import 'screens/solo_screen.dart';
import 'state/app_state.dart';
import 'theme/hapju_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
  runApp(HapjuApp(state: AppState(), auth: await AuthService.start()));
}

class Routes {
  Routes._();

  static const home = '/';
  static const rooms = '/rooms';
  static const solo = '/solo';
}

class HapjuApp extends StatefulWidget {
  const HapjuApp({super.key, required this.state, required this.auth});

  final AppState state;
  final AuthService auth;

  @override
  State<HapjuApp> createState() => _HapjuAppState();
}

class _HapjuAppState extends State<HapjuApp> {
  final _navigator = GlobalKey<NavigatorState>();
  late final AppLifecycleListener _lifecycle;

  AppState get _state => widget.state;

  @override
  void initState() {
    super.initState();
    widget.auth.addListener(_onAuth);
    _lifecycle =
        AppLifecycleListener(onResume: () => unawaited(_state.refreshBands()));
    _onAuth();
  }

  void _onAuth() {
    final account = widget.auth.account;
    if (account != null) {
      unawaited(_state.attach(
          SupabaseBackend(Supabase.instance.client, account.id), account.name));
    } else if (_state.myId.isNotEmpty) {
      _state.detach();
      _navigator.currentState?.popUntil((r) => r.isFirst);
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    widget.auth.removeListener(_onAuth);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AuthScope(
      auth: widget.auth,
      child: AppScope(
        state: _state,
        child: MaterialApp(
          navigatorKey: _navigator,
          title: 'Hapju',
          debugShowCheckedModeBanner: false,
          theme: buildHapjuTheme(),
          initialRoute: Routes.home,
          routes: {
            Routes.home: (context) => AuthScope.of(context).account == null
                ? const LoginScreen()
                : const HomeScreen(),
            Routes.rooms: (_) => const RoomListScreen(),
            Routes.solo: (_) => const SoloScreen(),
          },
        ),
      ),
    );
  }
}
