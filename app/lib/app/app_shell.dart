import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controllers/app_state.dart';
import '../controllers/connection.dart';
import '../l10n/s.dart';
import '../screens/home_board.dart';
import '../ui/fx/fx.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';
import 'back_nav.dart';
import 'registry.dart';

/// پوستهٔ ناوبری — استک تب‌ها + بازگشت درست + مصرف کم حافظه.
///
/// تغییرات مهم نسبت به نسخهٔ قبل:
///  • هر تب Navigator جدا نداشت که با pop خالی و سیاه شود. صفحه مستقیم
///    ساخته می‌شود و بازگشت از طریق [AppNav] انجام می‌شود.
///  • فقط صفحهٔ فعال در درخت ویجت است؛ تب‌های قبلی dispose می‌شوند. این
///    کار حافظه، layout و باتری را کم می‌کند و صفحهٔ کهنه/سیاه نمی‌ماند.
///  • تصویر زمینه واقعاً رسم می‌شود (قبلاً WallpaperView هیچ‌جا استفاده
///    نمی‌شد و صفحه‌خانه کاملاً سیاه بود).
///  • در پس‌زمینه حلقه‌های UI متوقف می‌شوند؛ تونل VPN دست‌نخورده می‌ماند.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => AppShellState();
}

class AppShellState extends State<AppShell> with WidgetsBindingObserver {
  static AppShellState? _instance;

  /// تب‌های باز روی home (آخرین عضو، صفحهٔ فعال است).
  final List<String> _stack = [];

  @override
  void initState() {
    super.initState();
    _instance = this;
    WidgetsBinding.instance.addObserver(this);
    AppNav.onCloseTab = goBack;
    // وضعیت بومی را یک‌بار با state دارت هم‌تراز کن (قبلاً هیچ‌جا صدا
    // زده نمی‌شد، پس بعد از باز شدن اپ وضعیت «متصل» گم می‌شد).
    unawaited(ConnectionController.instance.reconcileOnBoot());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (AppNav.onCloseTab == goBack) AppNav.onCloseTab = null;
    if (_instance == this) _instance = null;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = ConnectionController.instance;
    if (state == AppLifecycleState.resumed) {
      if (c.connected) c.startLoops();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      // در پس‌زمینه UI نباید پول و ترافیک بکشد. تونل متصل می‌ماند.
      c.stopLoops();
    }
  }

  static void openTab(String id) => _instance?._open(id);

  void _open(String id) {
    if (_stack.isNotEmpty && _stack.last == id) return;
    setState(() => _stack.add(id));
  }

  void goBack() {
    if (_stack.isNotEmpty) {
      setState(() => _stack.removeLast());
      return;
    }
    _confirmExit();
  }

  Future<bool> _onWillPop() async {
    if (_stack.isNotEmpty) {
      goBack();
      return false;
    }
    await _confirmExit();
    return false;
  }

  Future<void> _confirmExit() async {
    await showIosAlert(
      context,
      title: S.t('exit_the_app'),
      confirmLabel: S.t('exit'),
      cancelLabel: S.t('stay'),
      destructive: true,
      onConfirm: () {
        SystemNavigator.pop();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final pal = IosPal.of(context);
    final ap = AppearanceStore.instance;
    final id = _stack.isEmpty ? 'home' : _stack.last;

    return WillPopScope(
      onWillPop: _onWillPop,
      child: Scaffold(
        backgroundColor: pal.background,
        body: Stack(
          children: [
            if (id == 'home')
              Positioned.fill(
                child: RepaintBoundary(
                  child: WallpaperView(
                    preset: wallpaperById(ap.wallpaperId),
                    blur: ap.wallpaperBlur,
                  ),
                ),
              ),
            Positioned.fill(
              child: RepaintBoundary(
                child: KeyedSubtree(
                  key: ValueKey<String>(id),
                  child: _buildPage(id, ap),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPage(String id, AppearanceStore ap) {
    if (id == 'home') {
      return HomeBoard(
        appearance: ap,
        onOpenTab: (next) {
          if (next == 'home') return;
          _open(next);
        },
      );
    }
    final d = destinationById(id);
    if (d == null) return const SizedBox.shrink();
    return d.builder(context);
  }
}
