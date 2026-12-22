import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/app_services.dart';
import 'core/supabase_config.dart';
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
  final services = await createAppServices(auth: auth);
  runApp(PulseDriveApp(services: services));
}
