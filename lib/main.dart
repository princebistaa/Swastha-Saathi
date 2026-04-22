// lib/main.dart
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/ui/app_theme.dart';

import 'screens/auth/login_screen.dart';
import 'features/dashboard/admin/admin_dashboard.dart';
import 'features/dashboard/doctor/doctor_dashboard.dart';
import 'features/dashboard/patient/patient_dashboard.dart';
import 'services/notification_service.dart';

part 'app/no_stretch_scroll_behavior.dart';
part 'app/app_root.dart';
part 'app/splash_screen.dart';

const kPrimaryColor = AppTheme.primary;

final themeNotifier = ValueNotifier<ThemeMode>(ThemeMode.light);
final supabase = Supabase.instance.client;

final navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: 'https://thavgqburygqhlizvuqy.supabase.co',
    anonKey: 'sb_publishable_Zzcc0sLOqoALLSNE4p3SEw_UJUfC1KV',
  );

  await NotificationService.instance.init();

  runApp(const SwasthaSaathiApp());
}
