import 'package:arcon_club/arcon_core.dart';
import 'package:flutter/material.dart';

import 'src/i18n/i18n.dart';

/// ARCON Club — menü ve ekranlar ARCON sunucusundan gelir; webde açılan modül burada da görünür.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    ArconApp(
      config: ArconAppConfig(
        appKey: 'club',
        title: tx('ARCON CLUB'),
        startModuleKey: null,
        calls: false,
      ),
    ),
  );
}
