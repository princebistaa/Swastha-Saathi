part of '../main.dart';

// =============================================================================
// APP ROOT
// =============================================================================
class SwasthaSaathiApp extends StatefulWidget {
  const SwasthaSaathiApp({super.key});
  @override
  State<SwasthaSaathiApp> createState() => _SwasthaSaathiAppState();
}

class _SwasthaSaathiAppState extends State<SwasthaSaathiApp> {
  late final _authSub = supabase.auth.onAuthStateChange.listen(_onAuthChange);

  void _onAuthChange(AuthState state) {
    if (state.event == AuthChangeEvent.signedOut) {
      NotificationService.instance.cancelAll();
      navigatorKey.currentState?.pushAndRemoveUntil(
        PageRouteBuilder(
          pageBuilder: (_, __, ___) => const LoginScreen(),
          transitionsBuilder: (_, animation, __, child) =>
              FadeTransition(opacity: animation, child: child),
          transitionDuration: const Duration(milliseconds: 350),
        ),
        (_) => false,
      );
    }
  }

  @override
  void dispose() {
    _authSub.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeNotifier,
      builder: (context, themeMode, _) {
        return MaterialApp(
          title: 'Swastha Saathi',
          debugShowCheckedModeBanner: false,
          navigatorKey: navigatorKey,
          themeMode: themeMode,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          scrollBehavior: const _NoStretchScrollBehavior(),
          home: const SplashScreen(),
        );
      },
    );
  }
}
