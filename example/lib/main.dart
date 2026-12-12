import 'dart:async';

import 'package:adkit/adkit.dart';
import 'package:adkit_csj/adkit_csj.dart';
import 'package:adkit_fake/adkit_fake.dart';
import 'package:adkit_gdt/adkit_gdt.dart';
import 'package:adkit_ks/adkit_ks.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() {
  runApp(const AdKitExampleApp());
}

/// Example application demonstrating AdKit rewarded video mediation.
class AdKitExampleApp extends StatelessWidget {
  /// Creates an [AdKitExampleApp].
  const AdKitExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AdKit Example',
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.indigo),
      home: const RewardedDemoPage(),
    );
  }
}

/// Demo page allowing interactive testing with Fake or native SDK adapters.
class RewardedDemoPage extends StatefulWidget {
  /// Creates a [RewardedDemoPage].
  const RewardedDemoPage({super.key});

  @override
  State<RewardedDemoPage> createState() => _RewardedDemoPageState();
}

class _RewardedDemoPageState extends State<RewardedDemoPage> {
  final AdLogBuffer _logBuffer = AdLogBuffer();
  final List<String> _logs = [];
  bool _initialized = false;
  bool _useFake = true;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    unawaited(_initAdKit());
  }

  Future<void> _initAdKit() async {
    await AdKit.reset();
    final config = AdKitConfig.fromJson({
      'version': 1,
      'enabled': true,
      'circuit_breaker': {'failure_threshold': 4, 'cooldown_seconds': 300},
      'placements': {
        'reward_main': {
          'total_timeout_ms': 30000,
          'show_timeout_ms': 5000,
          'routes': [
            {
              'when': {
                'platform': ['ios', '*'],
              },
              'tiers':
                  _useFake
                      ? [
                        {
                          'parallel': false,
                          'load_timeout_ms': 3000,
                          'sources': [
                            {
                              'network': 'fake',
                              'unit_id': 'fake_reward_unit',
                              'floor_ecpm': 0,
                            },
                          ],
                        },
                      ]
                      : [
                        {
                          'parallel': false,
                          'load_timeout_ms': 3000,
                          'sources': [
                            {
                              'network': 'csj',
                              // GroMore mediation mode (`useMediation: true`) expects
                              // mediation unit IDs (typically `10`-prefixed).
                              'unit_id': 'YOUR_CSJ_MEDIATION_HIGH_UNIT_ID',
                              'floor_ecpm': 26000,
                            },
                          ],
                        },
                        {
                          'parallel': false,
                          'load_timeout_ms': 3000,
                          'sources': [
                            {
                              'network': 'gdt',
                              'unit_id': 'YOUR_GDT_HIGH_FLOOR_UNIT_ID',
                              'floor_ecpm': 26000,
                            },
                          ],
                        },
                        {
                          'parallel': false,
                          'load_timeout_ms': 4500,
                          'sources': [
                            {
                              'network': 'csj',
                              'unit_id': 'YOUR_CSJ_FALLBACK_MEDIATION_ID',
                              'floor_ecpm': 0,
                            },
                          ],
                        },
                        {
                          'parallel': false,
                          'load_timeout_ms': 4500,
                          'sources': [
                            {
                              'network': 'gdt',
                              'unit_id': 'YOUR_GDT_FALLBACK_UNIT_ID',
                              'floor_ecpm': 0,
                            },
                          ],
                        },
                        {
                          'parallel': false,
                          'load_timeout_ms': 4500,
                          'sources': [
                            {
                              'network': 'ks',
                              'unit_id': 'YOUR_KS_FALLBACK_UNIT_ID',
                              'floor_ecpm': 0,
                            },
                          ],
                        },
                      ],
            },
          ],
        },
      },
    });

    await AdKit.initialize(
      adapters: [
        if (_useFake)
          FakeRewardedAdapter(
            defaultBehavior: const FakeAdBehavior(
              loadDelay: Duration(milliseconds: 250),
              ecpm: 3000,
            ),
          )
        else ...[
          GdtAdapter(appId: 'YOUR_GDT_APP_ID'),
          CsjAdapter(appId: 'YOUR_CSJ_APP_ID', useMediation: true),
          KsAdapter(appId: 'YOUR_KS_APP_ID'),
        ],
      ],
      defaultConfig: config,
      logger: (record) {
        _logBuffer.call(record);
        _appendLog(record.toString());
      },
    );

    if (mounted) {
      setState(() => _initialized = true);
      _appendLog('Initialized (${_useFake ? 'Fake' : 'CSJ + GDT + KS'})');
    }
  }

  Future<void> _warmUp() async {
    if (!_initialized) return;
    _appendLog('Warming up SDK adapters...');
    await AdKit.instance.warmUp();
    _appendLog('Warm-up complete');
  }

  Future<void> _showRewarded() async {
    if (!_initialized || _loading) return;
    setState(() => _loading = true);

    final session = AdKit.instance.showRewarded(
      placement: 'reward_main',
      verification: const ServerSideVerification(
        userId: 'demo_user',
        customData: 'demo_ticket_001',
      ),
    );

    final sub = session.events.listen((event) {
      _appendLog('Event: ${event.runtimeType}');
    });

    final outcome = await session.outcome;
    await sub.cancel();

    if (!mounted) return;
    setState(() => _loading = false);

    switch (outcome) {
      case RewardEarned(:final source, :final networkTransId, :final waited):
        _appendLog(
          'RewardEarned from ${source.network} '
          '(tx=$networkTransId, waited=${waited.inMilliseconds}ms)',
        );
      case AdDismissed(:final source):
        _appendLog('AdDismissed from ${source.network}');
      case AdUnavailable(:final reason):
        _appendLog('AdUnavailable: ${reason.name}');
      case AdFailed(:final error):
        _appendLog('AdFailed: ${error.code.name} - ${error.message}');
    }
  }

  Future<void> _copyLogs() async {
    final text = _logBuffer.exportText();
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Copied ${_logBuffer.records.length} log lines')),
    );
  }

  void _clearLogs() {
    _logBuffer.clear();
    if (!mounted) return;
    setState(_logs.clear);
  }

  void _appendLog(String line) {
    if (!mounted) return;
    setState(() {
      _logs.insert(0, line);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('AdKit Rewarded Demo')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              title: const Text('Use Fake Adapter (offline)'),
              subtitle: Text(
                _useFake ? 'adkit_fake' : 'adkit_csj + adkit_gdt + adkit_ks',
              ),
              value: _useFake,
              onChanged: (value) {
                setState(() {
                  _useFake = value;
                  _initialized = false;
                });
                unawaited(_initAdKit());
              },
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _initialized ? _warmUp : null,
                    child: const Text('Warm Up'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: _initialized && !_loading ? _showRewarded : null,
                    child: Text(_loading ? 'Loading...' : 'Show Rewarded'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                const Text(
                  'Logs',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                TextButton(
                  onPressed: _copyLogs,
                  child: const Text('Copy Logs'),
                ),
                TextButton(onPressed: _clearLogs, child: const Text('Clear')),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                itemCount: _logs.length,
                itemBuilder:
                    (_, index) => Text(
                      _logs[index],
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                      ),
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
