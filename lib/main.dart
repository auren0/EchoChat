import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'chat/spike/spike_benchmark_screen.dart';

void main(List<String> args) {
  WidgetsFlutterBinding.ensureInitialized();
  String? profileBenchOut;
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--profile-bench' && i + 1 < args.length) {
      profileBenchOut = args[i + 1];
    }
  }
  final isSpike = args.contains('--spike') || profileBenchOut != null;
  runApp(
    ProviderScope(
      child: EchoChatApp(
        home: isSpike
            ? SpikeBenchmarkScreen(profileBenchOutputPath: profileBenchOut)
            : null,
      ),
    ),
  );
}
