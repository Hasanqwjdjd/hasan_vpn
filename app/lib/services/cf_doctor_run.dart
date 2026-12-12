import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cf_doctor.dart';
import 'cf_probes.dart';

/// اجرای Cloudflare Doctor — پورت `DoctorEngine` و `DoctorRunner`.
/// یک اجرا چند دقیقه طول می‌کشد، پس در سطح برنامه زندگی می‌کند، نه صفحه.
class CfDoctorRun extends ChangeNotifier {
  static const String reportKey = 'cf_doctor_report_v1';
  static const int stageMs = 240000;

  static final CfDoctorRun instance = CfDoctorRun._();
  CfDoctorRun._();

  final CfDoctorPlan plan = const CfDoctorPlan();
  final CfDataBudget budget = CfDataBudget(3 * 1024 * 1024);

  bool _running = false;
  bool _failed = false;
  int _step = 0;
  double _fraction = 0;
  String _current = '';
  String _report = '';
  CfAdvice? _advice;
  List<CfEvidence> _rows = const [];
  Set<String> _flags = <String>{};
  List<String> _decisions = <String>[];
  bool _complete = false;
  DateTime? _started;

  bool get running => _running;
  bool get failed => _failed;
  int get step => _step;
  double get fraction => _fraction;
  String get current => _current;
  String get report => _report;
  CfAdvice? get advice => _advice;
  List<CfEvidence> get rows => _rows;
  Set<String> get flags => _flags;
  List<String> get decisions => _decisions;
  bool get complete => _complete;

  static const List<String> stepNames = ['triage', 'baseline', 'done'];

  Future<void> loadReport() async {
    final prefs = await SharedPreferences.getInstance();
    _report = prefs.getString(reportKey) ?? '';
    notifyListeners();
  }

  void stop() {
    _stopRequested = true;
  }

  bool _stopRequested = false;

  Future<void> start({bool full = false}) async {
    if (_running) return;
    _stopRequested = false;
    _running = true;
    _failed = false;
    _complete = false;
    _step = 0;
    _fraction = 0.02;
    _current = 'triage';
    _rows = const [];
    _flags = <String>{};
    _decisions = <String>[];
    _advice = null;
    _report = '';
    _started = DateTime.now();
    notifyListeners();

    final probes = CfNetProbes(budget);
    final rows = <CfEvidence>[];
    final deadline = DateTime.now().add(plan.maxTime);
    bool expired() =>
        _stopRequested ||
        DateTime.now().isAfter(deadline) ||
        rows.length >= plan.maxAttempts ||
        budget.exceeded;

    Future<void> add(CfProbeSpec spec, {int? timeoutMs}) async {
      if (expired()) return;
      final row = await probes.run(spec, timeoutMs ?? plan.timeoutMs);
      rows.add(row);
      _rows = List.unmodifiable(rows);
      _current = row.id;
      _fraction = (0.05 + 0.85 * (rows.length / 60).clamp(0.0, 1.0)).toDouble();
      notifyListeners();
    }

    Future<void> batch(List<CfProbeSpec> specs, {int concurrency = 6}) async {
      for (var i = 0; i < specs.length; i += concurrency) {
        if (expired()) return;
        await Future.wait(specs
            .skip(i)
            .take(concurrency)
            .map((s) => add(s)));
      }
    }

    try {
      // ---- گام ۱: آزمون‌های مقدماتی. هدف: آیا این خط اصلاً به بیرون می‌رسد؟
      for (var i = 0; i < CfDoctorPlan.witnesses.length; i++) {
        await add(CfProbeSpec(
          'T6',
          host: CfDoctorPlan.witnesses[i],
          route: i < 3 ? 'foreign' : 'domestic',
          method: 'HEAD',
        ));
      }
      await add(const CfProbeSpec('D1', kind: 'dns'));
      await add(const CfProbeSpec('X1', path: '/client/v4/ips'));
      await add(const CfProbeSpec('X2',
          host: 'www.cloudflare.com', path: '/cdn-cgi/trace'));
      await add(const CfProbeSpec('S1',
          host: 'api.cloudflare.com', path: '/client/v4/ips'));

      _step = 1;
      _flags = CfTriage.classify(rows);
      _fraction = 0.15;
      notifyListeners();

      if (_flags.contains('NO_CONNECTIVITY') ||
          _flags.contains('NO_INTERNATIONAL')) {
        _decisions.add('early_stop:${_flags.join(',')}');
      } else {
        // ---- گام ۲: آزمون‌های پایه. DNS، آدرس، نام و UDP.
        final t1 = plan.ips
            .take(full ? plan.ips.length : 12)
            .map((ip) => CfProbeSpec('T1',
                ip: ip, route: ip, kind: 'tcp', port: 443))
            .toList();
        await batch(t1);

        await batch([
          ...plan.ips
              .take(3)
              .map((ip) => CfProbeSpec('T4', ip: ip, route: ip, kind: 'tcp')),
          const CfProbeSpec('T5',
              ip: '2606:4700::1111', route: 'ipv6', kind: 'tcp'),
        ]);

        await Future.wait([
          for (final entry in const {
            'D2': '8.8.8.8',
            'D3': '8.8.4.4',
            'D4': '1.1.1.1',
            'D5': '94.140.14.14',
            'D6': '9.9.9.9',
          }.entries)
            () async {
              if (expired()) return;
              final row =
                  await probes.dns(entry.key, entry.value, timeoutMs: 4000);
              rows.add(row);
              _rows = List.unmodifiable(rows);
              _current = row.id;
              notifyListeners();
            }(),
        ]);

        await batch([
          const CfProbeSpec('S1',
              host: 'api.cloudflare.com', path: '/client/v4/ips'),
          const CfProbeSpec('S2',
              host: 'api.cloudflare.com', sni: 'api.cloudflare.com',
              path: '/client/v4/ips'),
          const CfProbeSpec('S3',
              host: 'api.cloudflare.com', sni: 'aPi.ClOuDfLaRe.CoM',
              path: '/client/v4/ips'),
          const CfProbeSpec('S4',
              host: 'api.cloudflare.com', sni: 'api.cloudflare.com.',
              path: '/client/v4/ips'),
          const CfProbeSpec('S5',
              host: 'www.microsoft.com', sni: 'www.microsoft.com',
              path: '/client/v4/ips'),
          const CfProbeSpec('S6',
              host: 'www.cloudflare.com', sni: 'www.cloudflare.com',
              path: '/client/v4/ips'),
        ], concurrency: 3);

        await batch([
          for (final port in plan.ports)
            CfProbeSpec('T2', ip: plan.ips.first, port: port),
        ], concurrency: 3);

        await add(const CfProbeSpec('X3',
            host: 'speed.cloudflare.com',
            path: '/__down?bytes=2000000',
            maxBody: 2000000),
            timeoutMs: 10000);
        final quic = await probes.quic(plan.ips.first, 3000);
        rows.add(quic);
        _rows = List.unmodifiable(rows);
        notifyListeners();

        _flags = CfTriage.classify(rows);
        notifyListeners();
      }
    } catch (e) {
      _failed = true;
      _decisions.add('internal_error:${e.runtimeType}@${stepNames[_step]}');
    } finally {
      _running = false;
      _step = 2;
      _fraction = 1;
      _complete = !_stopRequested && !expired() && !_failed;
      if (_stopRequested) _decisions.add('stop:cancelled');
      _advice = CfAdviceBuilder.build(rows, _flags, complete: _complete);
      _report = CfDoctorReport.render(
        plan: plan.version,
        rows: rows,
        flags: _flags,
        decisions: _decisions,
        complete: _complete,
        environment: {
          'net': 'unknown',
          'v6': 'y',
          'checks': '${rows.length}',
        },
        advice: _advice!,
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(reportKey, _report);
      notifyListeners();
    }
  }

  Duration get elapsed => _started == null
      ? Duration.zero
      : DateTime.now().difference(_started!);
}
