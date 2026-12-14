import 'package:flutter/material.dart';

import '../controllers/app_state.dart';
import '../controllers/connection.dart';
import '../controllers/servers.dart';
import '../l10n/s.dart';
import '../ui/kit/tiles.dart';
import '../ui/theme/ios_palette.dart';
import '../screens/nodes_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/cloud_screen.dart';
import '../screens/flux_screen.dart';
import '../screens/freeconfig_screen.dart';
import '../screens/game_screen.dart';
import '../screens/geph_screen.dart';
import '../screens/lantern_screen.dart';
import '../screens/quick_screen.dart';
import '../screens/scanner_screen.dart';
import '../screens/store_screen.dart';
import '../screens/transport_screen.dart';
import '../screens/widgetstudio_screen.dart';
import '../screens/add_config_screen.dart';
import '../screens/subscriptions_screen.dart';
import '../screens/wg_screen.dart';
import '../screens/mini_app_screen.dart';
import '../screens/outline_screen.dart';
import '../screens/npv_screen.dart';
import '../screens/doctor_screen.dart';
import '../screens/scout_screen.dart';
import '../screens/fenix_screen.dart';
import '../screens/gh_tunnel_screen.dart';
import '../screens/tg_proxy_screen.dart';
import '../screens/amnezia_screen.dart';
import '../screens/openvpn_screen.dart';
import '../screens/vpngate_screen.dart';
import '../screens/urnetwork_screen.dart';
import '../screens/mae_screen.dart';
import '../screens/config_studio_screen.dart';

/// رجیستری مقصدهای صفحه‌خانه — پورت `ui/home/HomeDestinations.kt`.
/// هر فاز تایل‌های جدید را اینجا اضافه می‌کند؛ فقط مقصدهایی که
/// واقعاً پیاده‌سازی شده‌اند ثبت می‌شوند (قانون بدون داروبازی).
class Destination {
  final String id;
  final String stringKey;
  final TileArt art;
  final Color tint;
  final bool modal;
  final WidgetBuilder builder;

  const Destination({
    required this.id,
    required this.stringKey,
    required this.art,
    required this.tint,
    required this.builder,
    this.modal = false,
  });

  String label() => S.t(stringKey);
}

const String _assets = 'assets/tiles';

final List<Destination> kDestinations = [
  // ── داک ──
  Destination(
    id: 'scanner',
    stringKey: 'nav_scanner',
    art: const TileArt.svg('$_assets/ic_glyph_radar.svg'),
    tint: Ios.tileBlue,
    builder: (_) => const ScannerScreen(),
  ),
  Destination(
    id: 'nodes',
    stringKey: 'home_v2ray',
    art: const TileArt.svg('$_assets/ic_app_v2ray.svg'),
    tint: Ios.tileBlue,
    builder: (_) => const NodesScreen(),
  ),
  Destination(
    id: 'settings',
    stringKey: 'home_settings',
    art: const TileArt.svg('$_assets/ic_app_settings.svg'),
    tint: Ios.tileGray,
    // تم/زبان از استورهای سراسری خوانده و همان‌جا ذخیره می‌شوند؛ قبلاً مقادیر
    // ثابت با کال‌بک خالی پاس می‌شد و تغییر تم/زبان هیچ اثری نداشت.
    builder: (_) => SettingsScreen(
      themeMode: AppearanceStore.instance.theme,
      language: LocaleStore.instance.lang,
      onThemeChanged: (v) => AppearanceStore.instance.setTheme(v),
      onLanguageChanged: (v) => LocaleStore.instance.set(v),
    ),
  ),
  Destination(
    id: 'cloud',
    stringKey: 'nav_cloud',
    art: const TileArt.svg('$_assets/ic_app_cloudflare.svg'),
    tint: Ios.tileTeal,
    builder: (_) => const CloudScreen(),
  ),
  // ── گرید: موتورها (فاز P2a/P2b) ──
  Destination(
    id: 'masque',
    stringKey: 'home_masque',
    art: const TileArt.svg('$_assets/ic_app_masque.svg'),
    tint: Ios.tileBlue,
    builder: (_) => const TransportScreen(transport: TransportId.masque),
  ),
  Destination(
    id: 'wireguard',
    stringKey: 'home_wireguard',
    art: const TileArt.svg('$_assets/ic_app_wireguard.svg'),
    tint: Ios.tileGreen,
    builder: (_) => const WireGuardScreen(),
  ),
  Destination(
    id: 'amnezia',
    stringKey: 'home_amnezia',
    art: const TileArt.glyph(Icons.shield_outlined),
    tint: Ios.tileTeal,
    builder: (_) => const AmneziaScreen(),
  ),
  Destination(
    id: 'openvpn',
    stringKey: 'home_openvpn',
    art: const TileArt.glyph(Icons.lock_outline),
    tint: Ios.tileOrange,
    builder: (_) => const OpenVpnScreen(),
  ),
  Destination(
    id: 'vpngate',
    stringKey: 'home_vpngate',
    art: const TileArt.glyph(Icons.public),
    tint: Ios.tileRed,
    builder: (_) => const VpnGateScreen(),
  ),
  Destination(
    id: 'mae',
    stringKey: 'home_mae',
    art: const TileArt.glyph(Icons.travel_explore),
    tint: Ios.tileIndigo,
    builder: (_) => const MaeScreen(),
  ),
  Destination(
    id: 'configstudio',
    stringKey: 'home_configstudio',
    art: const TileArt.glyph(Icons.tune),
    tint: Ios.tileTeal,
    builder: (_) => const ConfigStudioScreen(),
  ),
  Destination(
    id: 'urnetwork',
    stringKey: 'home_urnetwork',
    art: const TileArt.glyph(Icons.hub_outlined),
    tint: Ios.tileIndigo,
    builder: (_) => const UrnetworkScreen(),
  ),
  Destination(
    id: 'warp_on_warp',
    stringKey: 'home_warp_on_warp',
    art: const TileArt.svg('$_assets/ic_glyph_layers.svg'),
    tint: Ios.tileOrange,
    builder: (_) =>
        const TransportScreen(transport: TransportId.warpOnWarp),
  ),
  Destination(
    id: 'warp',
    stringKey: 'home_warp',
    art: const TileArt.svg('$_assets/ic_app_warp.svg'),
    tint: Ios.tileTeal,
    builder: (_) => const TransportScreen(transport: TransportId.warp),
  ),
  Destination(
    id: 'outline',
    stringKey: 'home_outline',
    art: const TileArt.glyph(Icons.vpn_key_outlined),
    tint: Ios.tileIndigo,
    builder: (_) => const OutlineScreen(),
  ),
  Destination(
    id: 'npv',
    stringKey: 'home_npv',
    art: const TileArt.glyph(Icons.swap_vert_circle_outlined),
    tint: Ios.tileOrange,
    builder: (_) => const NpvScreen(),
  ),
  Destination(
    id: 'doctor',
    stringKey: 'home_doctor',
    art: const TileArt.glyph(Icons.medical_services_outlined),
    tint: Ios.tileRed,
    builder: (_) => const DoctorScreen(),
  ),
  Destination(
    id: 'scout',
    stringKey: 'home_scout',
    art: const TileArt.glyph(Icons.travel_explore),
    tint: Ios.tilePurple,
    builder: (_) => const ScoutScreen(),
  ),
  Destination(
    id: 'fenix',
    stringKey: 'home_fenix',
    art: const TileArt.glyph(Icons.local_fire_department_outlined),
    tint: Ios.tileOrange,
    builder: (_) => const FenixScreen(),
  ),
  Destination(
    id: 'ghtunnel',
    stringKey: 'home_ghtunnel',
    art: const TileArt.glyph(Icons.cloud_outlined),
    tint: Ios.tileGray,
    builder: (_) => const GhTunnelScreen(),
  ),
  Destination(
    id: 'tgproxy',
    stringKey: 'home_tgproxy',
    art: const TileArt.glyph(Icons.send_outlined),
    tint: Ios.tileBlue,
    builder: (_) => const TgProxyScreen(),
  ),
  Destination(
    id: 'psiphon',
    stringKey: 'home_psiphon',
    art: const TileArt.png('$_assets/ic_app_psiphon.png'),
    tint: Ios.tileIndigo,
    builder: (_) => const TransportScreen(transport: TransportId.psiphon),
  ),
  Destination(
    id: 'tor',
    stringKey: 'home_tor',
    art: const TileArt.svg('$_assets/ic_app_tor.svg'),
    tint: Ios.tilePurple,
    builder: (_) => const TransportScreen(transport: TransportId.tor),
  ),
  Destination(
    id: 'geph',
    stringKey: 'home_geph',
    art: const TileArt.svg('$_assets/ic_app_geph.svg'),
    tint: Ios.tileBlue,
    builder: (_) => const GephScreen(),
  ),
  Destination(
    id: 'quick',
    stringKey: 'quick_connect',
    art: const TileArt.glyph(Icons.rocket_launch),
    tint: Ios.tileBlue,
    builder: (_) => const QuickConnectScreen(),
  ),
  Destination(
    id: 'flux',
    stringKey: 'flux_title_short',
    art: const TileArt.png('$_assets/ic_app_flux.png'),
    tint: Ios.tileIndigo,
    builder: (_) => const FluxScreen(),
  ),
  Destination(
    id: 'freeconfig',
    stringKey: 'home_freeconfig',
    art: const TileArt.glyph(Icons.cloud_download),
    tint: Ios.tileTeal,
    builder: (_) => const FreeConfigScreen(),
  ),
  Destination(
    id: 'lantern',
    stringKey: 'home_lantern',
    art: const TileArt.glyph(Icons.lightbulb_outline),
    tint: Ios.tileYellow,
    builder: (_) => const LanternScreen(),
  ),
  Destination(
    id: 'game',
    stringKey: 'home_game',
    art: const TileArt.svg('$_assets/ic_glyph_pad.svg'),
    tint: Ios.tileGreen,
    builder: (_) => const GameScreen(),
  ),
  Destination(
    id: 'store',
    stringKey: 'home_store',
    art: const TileArt.svg('$_assets/ic_app_store.svg'),
    tint: Ios.tileBlue,
    builder: (_) => const StoreScreen(),
  ),
  Destination(
    id: 'widgetstudio',
    stringKey: 'studio_home_tile',
    art: const TileArt.glyph(Icons.widgets_outlined),
    tint: Ios.tileIndigo,
    builder: (_) => const WidgetStudioScreen(),
  ),
  // افزودن کانفیگ — تمام فرم‌های پروتکل (Siphon/Aether/Chain/HY2/WARP/SSH/
  // SOCKS5/DNS Tunnel/MasterDNS) فقط از این صفحه در دسترس‌اند.
  Destination(
    id: 'addconfig',
    stringKey: 'add_config',
    art: const TileArt.glyph(Icons.add_circle_outline),
    tint: Ios.tileGreen,
    builder: (_) => AddConfigScreen(
      language: LocaleStore.instance.lang,
      onServerAdded: (server) => ServerRepository.instance.addServer(server),
      onServerAddedWithoutTest: (server) =>
          ServerRepository.instance.addServer(server),
    ),
  ),
  // مدیریت اشتراک‌ها — با مهاجرت پوسته به این رجیستری، این صفحه باید یک
  // مقصد داشت وگرنه افزودن/حذف اشتراک از برنامه حذف می‌شد.

  Destination(
    id: 'miniapp',
    stringKey: 'home_miniapp',
    art: const TileArt.glyph(Icons.apps),
    tint: Ios.tileIndigo,
    builder: (_) => const MiniAppScreen(),
  ),
  Destination(
    id: 'subscriptions',
    stringKey: 'subscriptions',
    art: const TileArt.svg('$_assets/ic_glyph_layers.svg'),
    tint: Ios.tilePink,
    builder: (_) => SubscriptionsScreen(
      subscriptions: ServerRepository.instance.subs,
      onChanged: (next) => ServerRepository.instance.setSubs(next),
      language: LocaleStore.instance.lang,
    ),
  ),
];

Destination? destinationById(String id) {
  for (final d in kDestinations) {
    if (d.id == id) return d;
  }
  return null;
}

/// داک — ترتیب MLM: اسکنر/V2Ray/تنظیمات/ابر.
const List<String> kDockIds = ['scanner', 'nodes', 'settings', 'cloud'];

/// چیدمان پیش‌فرض برد — ترتیب MLM (HomeDestinations.kt BOARD_DEFAULT).
const List<String> kBoardDefault = [
  'masque',
  'wireguard',
  'amnezia',
  'openvpn',
  'vpngate',
  'urnetwork',
  'mae',
  'configstudio',
  'outline',
  'npv',
  'doctor',
  'scout',
  'fenix',
  'tgproxy',
  'warp_on_warp',
  'warp',
  'psiphon',
  'tor',
  'geph',
  'quick',
  'flux',
  'freeconfig',
  'lantern',
  'game',
  'store',
  'widgetstudio',
  'miniapp',
];
