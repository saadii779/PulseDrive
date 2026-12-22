import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import 'app_state.dart';
import 'core/supabase_config.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/car_photo.dart';
import 'features/auth/auth_gate.dart';
import 'features/shell/home_shell.dart';
import 'services/auth/auth_service.dart';
import 'services/auth/supabase_auth_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AuthService auth = DisabledAuthService();
  if (SupabaseConfig.isSet) {
    // Restores the saved session from the phone; needs no internet.
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.publishableKey,
    );
    auth = SupabaseAuthService(Supabase.instance.client.auth);
  }
  await CarPhoto.preload();
  runApp(PulseDriveApp(auth: auth));
}

class PulseDriveApp extends StatefulWidget {
  const PulseDriveApp({super.key, required this.auth});

  final AuthService auth;

  @override
  State<PulseDriveApp> createState() => _PulseDriveAppState();
}

class _PulseDriveAppState extends State<PulseDriveApp> {
  final _state = AppState();

  @override
  void dispose() {
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AuthScope(
    notifier: widget.auth,
    child: AppScope(
      notifier: _state,
      child: MaterialApp(
        title: 'PulseDrive',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        // Dark status bar icons on the light background.
        builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: Colors.transparent,
          ),
          child: child!,
        ),
        home: const AuthGate(child: HomeShell()),
      ),
    ),
  );
}
