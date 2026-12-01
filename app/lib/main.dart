import 'dart:async';

import 'package:flutter/material.dart';

import 'app.dart';
import 'bootstrap.dart';
import 'diagnostics/app_logger.dart';

Future<void> main(List<String> args) async {
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      // A handful of avatars and game icons, decoded at display size: the
      // default 100 MB cache only lets RAM grow while the app sits in the tray.
      PaintingBinding.instance.imageCache.maximumSizeBytes = 40 << 20;
      final boot = await bootstrap(args);
      runApp(
        NsoRpcApp(
          state: boot.state,
          services: boot.services,
          navigatorKey: boot.navigatorKey,
          splash: true,
        ),
      );
    },
    (error, stack) =>
        AppLogger.instance.error('Uncaught error (zone)', error, stack),
  );
}
