import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'chat/spike/spike_benchmark_screen.dart';

void main(List<String> args) {
  WidgetsFlutterBinding.ensureInitialized();
  Widget? benchmarkHome;
  if (!kReleaseMode) {
    String? profileBenchOut;
    String? homeBenchOut;
    for (var i = 0; i < args.length; i++) {
      if (args[i] == '--profile-bench' && i + 1 < args.length) {
        profileBenchOut = args[i + 1];
      } else if (args[i] == '--home-bench' && i + 1 < args.length) {
        homeBenchOut = args[i + 1];
      }
    }
    final isSpike = args.contains('--spike') || profileBenchOut != null;
    final openChatterPanel = args.contains('--chatter-panel-open');
    final hoverActive = args.contains('--hover-active');
    if (homeBenchOut != null) {
      benchmarkHome = HomeBenchmarkScreen(
        profileBenchOutputPath: homeBenchOut,
        openChatterPanel: openChatterPanel,
      );
    } else if (isSpike) {
      benchmarkHome = SpikeBenchmarkScreen(
        profileBenchOutputPath: profileBenchOut,
        hoverActive: hoverActive,
      );
    }
  }
  runApp(
    ProviderScope(
      child: EchoChatApp(home: benchmarkHome),
    ),
  );
}
