import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'country_flag.dart';
import 'mili_i18n.dart';

/// Represents a single active VPN exit location plotted on [IpRouteMap].
class RouteDestination {
  final String id;
  final String routeLabel;
  final String countryCode;
  final String city;
  final double? lat;
  final double? lon;
  final Color? accent;

  const RouteDestination({
    required this.id,
    required this.routeLabel,
    required this.countryCode,
    required this.city,
    this.lat,
    this.lon,
    this.accent,
  });

  /// Distinct semantic palette per route category (ZedSecure / FlClash style).
  static Color accentForRoute(String id, Color primary) => switch (id) {
    'ai' => const Color(0xFF38BDF8),
    'streaming' => const Color(0xFFA78BFA),
    'dev' => const Color(0xFFFBBF24),
    'social' => const Color(0xFFF472B6),
    _ => primary,
  };
}

/// Merged map pin representing one physical exit location (potentially carrying
/// multiple route categories such as AI + Streaming + Social in DE).
class MergedRoutePin {
  final String countryCode;
  final String city;
  final double lat;
  final double lon;
  final List<String> routeLabels;
  final Color accent;
  final bool isPrimary;

  const MergedRoutePin({
    required this.countryCode,
    required this.city,
    required this.lat,
    required this.lon,
    required this.routeLabels,
    required this.accent,
    required this.isPrimary,
  });
}

/// High-resolution multi-location animated radar world map for the IP inspector.
///
/// Renders detailed vector continents over a subtle radar coordinate grid,
/// plotting the user's origin and EVERY active exit destination simultaneously
/// with color-coded curved arcs, traveling pulses, and custom vector flags.
/// Wrapped in [RepaintBoundary] and respects [motionEnabled] /
/// [MediaQuery.disableAnimations] so it stays fluid on low-end phones.
class IpRouteMap extends StatefulWidget {
  final double? originLat;
  final double? originLon;
  final String originLabel;
  final String originCountry;

  final double? destLat;
  final double? destLon;
  final String destLabel;
  final String destCountry;

  /// Optional list of all active exit destinations (Global + per-category routes).
  /// When non-empty, all unique exit locations are plotted simultaneously.
  final List<RouteDestination> destinations;

  final String engineLabel;
  final bool connected;
  final bool motionEnabled;
  final double height;

  const IpRouteMap({
    super.key,
    this.originLat,
    this.originLon,
    required this.originLabel,
    required this.originCountry,
    this.destLat,
    this.destLon,
    required this.destLabel,
    required this.destCountry,
    this.destinations = const [],
    required this.engineLabel,
    required this.connected,
    this.motionEnabled = true,
    this.height = 204,
  });

  /// Parses an ipinfo.io `"lat,lon"` coordinate string if present.
  static ({double lat, double lon})? parseLoc(String? loc) {
    if (loc == null || loc.trim().isEmpty) return null;
    final parts = loc.split(',');
    if (parts.length != 2) return null;
    final lat = double.tryParse(parts[0].trim());
    final lon = double.tryParse(parts[1].trim());
    if (lat == null || lon == null) return null;
    return (lat: lat.clamp(-85.0, 85.0), lon: lon.clamp(-180.0, 180.0));
  }

  /// Approximate country center fallback when an IP lookup omits lat/lon.
  static ({double lat, double lon})? coordsForCountry(String code) =>
      _countryCenters[code.trim().toUpperCase()];

  static ({double lat, double lon}) countryCoords(String code) {
    return _countryCenters[code.trim().toUpperCase()] ??
        const (lat: 50.1, lon: 8.7);
  }

  /// Deduplicates a list of [RouteDestination]s by geographic proximity / country
  /// so multiple routes exiting the same country share one crisp pin with combined
  /// labels, while routes in different countries render as separate pins & arcs.
  static List<MergedRoutePin> mergeDestinations({
    required List<RouteDestination> destinations,
    required Color primaryColor,
    double? fallbackLat,
    double? fallbackLon,
    String fallbackCity = '',
    String fallbackCountry = '',
  }) {
    final source = <RouteDestination>[
      ...destinations,
      if (destinations.isEmpty &&
          (fallbackCountry.trim().isNotEmpty || fallbackLat != null))
        RouteDestination(
          id: 'global',
          routeLabel: MiliLocale.t('جهانی', 'Global'),
          countryCode: fallbackCountry,
          city: fallbackCity,
          lat: fallbackLat,
          lon: fallbackLon,
          accent: primaryColor,
        ),
    ];

    final grouped = <String, List<RouteDestination>>{};
    for (final d in source) {
      final cc = CountryFlagBadge.normalize(d.countryCode);
      final key = cc.isNotEmpty
          ? cc
          : (d.city.trim().isNotEmpty ? d.city.trim().toUpperCase() : d.id);
      grouped.putIfAbsent(key, () => []).add(d);
    }

    final pins = <MergedRoutePin>[];
    var idx = 0;
    for (final entry in grouped.entries) {
      final list = entry.value;
      final first = list.first;
      final cc = CountryFlagBadge.normalize(first.countryCode);
      final fallbackCoords = cc.isNotEmpty
          ? countryCoords(cc)
          : const (lat: 50.1, lon: 8.7);
      double? lat;
      double? lon;
      String city = '';
      for (final item in list) {
        lat ??= item.lat;
        lon ??= item.lon;
        if (city.isEmpty && item.city.trim().isNotEmpty) {
          city = item.city.trim();
        }
      }
      final labels = <String>[];
      for (final item in list) {
        if (item.routeLabel.isNotEmpty && !labels.contains(item.routeLabel)) {
          labels.add(item.routeLabel);
        }
      }
      final isPrimary = list.any((e) => e.id == 'global') || idx == 0;
      final accent = isPrimary
          ? primaryColor
          : (first.accent ??
                RouteDestination.accentForRoute(first.id, primaryColor));
      pins.add(
        MergedRoutePin(
          countryCode: cc,
          city: city.isNotEmpty ? city : (cc.isNotEmpty ? cc : first.routeLabel),
          lat: (lat ?? fallbackCoords.lat).clamp(-80.0, 82.0),
          lon: (lon ?? fallbackCoords.lon).clamp(-180.0, 180.0),
          routeLabels: labels,
          accent: accent,
          isPrimary: isPrimary,
        ),
      );
      idx++;
    }
    return pins;
  }

  static const Map<String, ({double lat, double lon})> _countryCenters = {
    'IR': (lat: 35.69, lon: 51.39),
    'DE': (lat: 50.11, lon: 8.68),
    'NL': (lat: 52.37, lon: 4.90),
    'US': (lat: 38.90, lon: -77.04),
    'GB': (lat: 51.51, lon: -0.13),
    'UK': (lat: 51.51, lon: -0.13),
    'FR': (lat: 48.86, lon: 2.35),
    'FI': (lat: 60.17, lon: 24.94),
    'SE': (lat: 59.33, lon: 18.07),
    'CH': (lat: 47.37, lon: 8.54),
    'SG': (lat: 1.35, lon: 103.82),
    'JP': (lat: 35.68, lon: 139.69),
    'KR': (lat: 37.57, lon: 126.98),
    'HK': (lat: 22.32, lon: 114.17),
    'CA': (lat: 43.65, lon: -79.38),
    'AU': (lat: -33.87, lon: 151.21),
    'TR': (lat: 41.01, lon: 28.98),
    'AE': (lat: 25.20, lon: 55.27),
    'PL': (lat: 52.23, lon: 21.01),
    'IT': (lat: 45.46, lon: 9.19),
    'ES': (lat: 40.42, lon: -3.70),
    'RU': (lat: 55.75, lon: 37.62),
    'UA': (lat: 50.45, lon: 30.52),
    'IN': (lat: 19.08, lon: 72.88),
    'BR': (lat: -23.55, lon: -46.63),
    'AT': (lat: 48.21, lon: 16.37),
    'BE': (lat: 50.85, lon: 4.35),
    'NO': (lat: 59.91, lon: 10.75),
    'DK': (lat: 55.68, lon: 12.57),
    'IE': (lat: 53.35, lon: -6.26),
    'CZ': (lat: 50.08, lon: 14.44),
    'RO': (lat: 44.43, lon: 26.10),
    'BG': (lat: 42.70, lon: 23.32),
    'TW': (lat: 25.03, lon: 121.57),
    'SA': (lat: 24.71, lon: 46.68),
    'LU': (lat: 49.61, lon: 6.13),
    'EE': (lat: 59.44, lon: 24.75),
    'LV': (lat: 56.95, lon: 24.11),
    'LT': (lat: 54.69, lon: 25.28),
    'HU': (lat: 47.50, lon: 19.04),
    'GR': (lat: 37.98, lon: 23.73),
    'PT': (lat: 38.72, lon: -9.14),
    'CN': (lat: 31.23, lon: 121.47),
  };

  @override
  State<IpRouteMap> createState() => _IpRouteMapState();
}

class _IpRouteMapState extends State<IpRouteMap>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  final TransformationController _zoomCtrl = TransformationController();
  double _zoomScale = 1.0;

  void _setZoom(double scale) {
    final clamped = scale.clamp(1.0, 3.2);
    setState(() => _zoomScale = clamped);
    _zoomCtrl.value = Matrix4.diagonal3Values(clamped, clamped, 1.0);
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    );
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant IpRouteMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.connected != widget.connected ||
        oldWidget.motionEnabled != widget.motionEnabled) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    if (widget.connected && widget.motionEnabled) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
      _controller.value = 0.55;
    }
  }

  @override
  void dispose() {
    _zoomCtrl.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion =
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ||
        !widget.motionEnabled;

    final originFallback = IpRouteMap.countryCoords(
      widget.originCountry.isEmpty ? 'IR' : widget.originCountry,
    );
    final oLat = widget.originLat ?? originFallback.lat;
    final oLon = widget.originLon ?? originFallback.lon;

    final pins = IpRouteMap.mergeDestinations(
      destinations: widget.destinations,
      primaryColor: scheme.primary,
      fallbackLat: widget.destLat,
      fallbackLon: widget.destLon,
      fallbackCity: widget.destLabel,
      fallbackCountry: widget.destCountry,
    );

    final bgTop = isDark ? const Color(0xFF0A1116) : const Color(0xFFEFF5F3);
    final bgBottom = isDark ? const Color(0xFF060A0E) : const Color(0xFFE3ECE9);

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Container(
        height: widget.height,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [bgTop, bgBottom],
          ),
          border: Border.all(
            color: widget.connected
                ? scheme.primary.withValues(alpha: isDark ? 0.34 : 0.28)
                : scheme.outlineVariant.withValues(alpha: 0.45),
            width: 1,
          ),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: InteractiveViewer(
                transformationController: _zoomCtrl,
                minScale: 1.0,
                maxScale: 3.2,
                panEnabled: true,
                scaleEnabled: true,
                onInteractionEnd: (_) {
                  final next = _zoomCtrl.value.getMaxScaleOnAxis();
                  if ((next - _zoomScale).abs() > 0.04 && mounted) {
                    setState(() => _zoomScale = next);
                  }
                },
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: _controller,
                    builder: (_, _) => CustomPaint(
                      size: Size.infinite,
                      painter: _MultiLocationMapPainter(
                        originLat: oLat,
                        originLon: oLon,
                        originCode: CountryFlagBadge.normalize(
                          widget.originCountry.isEmpty ? 'IR' : widget.originCountry,
                        ),
                        pins: pins,
                        progress: reduceMotion ? 0.55 : _controller.value,
                        connected: widget.connected,
                        primary: scheme.primary,
                        isDark: isDark,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // Interactive zoom controls (above destination chips)
            PositionedDirectional(
              end: 10,
              bottom: 46,
              child: Container(
                decoration: BoxDecoration(
                  color: (isDark ? const Color(0xFF0E151C) : Colors.white)
                      .withValues(alpha: 0.86),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _setZoom(_zoomScale + 0.5),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          Symbols.add_rounded,
                          size: 15,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _setZoom(_zoomScale - 0.5),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          Symbols.remove_rounded,
                          size: 15,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    if (_zoomScale > 1.05)
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => _setZoom(1.0),
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Icon(
                            Symbols.my_location_rounded,
                            size: 14,
                            color: scheme.primary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            // Top bar: Origin + multi-exit count badge
            Positioned(
              top: 10,
              left: 10,
              right: 10,
              child: Row(
                children: [
                  _MapOriginPill(
                    countryCode: widget.originCountry.isEmpty
                        ? 'IR'
                        : widget.originCountry,
                    label: widget.originLabel,
                    isDark: isDark,
                    accent: scheme.onSurfaceVariant,
                  ),
                  const Spacer(),
                  if (pins.length > 1)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: (isDark ? const Color(0xFF0E171D) : Colors.white)
                            .withValues(alpha: 0.88),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: scheme.primary.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Symbols.hub_rounded,
                            size: 12,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            MiliLocale.t(
                              '${pins.length} مقصد فعال',
                              '${pins.length} active exits',
                            ),
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: scheme.primary,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: (isDark ? const Color(0xFF0E171D) : Colors.white)
                            .withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: scheme.outlineVariant.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Text(
                        widget.engineLabel,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            // Bottom bar: Scrollable vector-flag destination chips for EVERY active exit
            Positioned(
              bottom: 10,
              left: 10,
              right: 10,
              child: SizedBox(
                height: 28,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: pins.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (_, i) {
                    final pin = pins[i];
                    return _MapExitChip(
                      pin: pin,
                      isDark: isDark,
                      connected: widget.connected,
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MapOriginPill extends StatelessWidget {
  final String countryCode;
  final String label;
  final bool isDark;
  final Color accent;

  const _MapOriginPill({
    required this.countryCode,
    required this.label,
    required this.isDark,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: (isDark ? const Color(0xFF0E171D) : Colors.white)
            .withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CountryFlagBadge.small(countryCode: countryCode),
          const SizedBox(width: 5),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 92),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MapExitChip extends StatelessWidget {
  final MergedRoutePin pin;
  final bool isDark;
  final bool connected;

  const _MapExitChip({
    required this.pin,
    required this.isDark,
    required this.connected,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tagText = pin.routeLabels.isEmpty
        ? pin.city
        : (pin.routeLabels.length == 1
              ? '${pin.city} · ${pin.routeLabels.first}'
              : '${pin.city} (${pin.routeLabels.length})');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: (isDark ? const Color(0xFF0E171D) : Colors.white)
            .withValues(alpha: 0.90),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: connected
              ? pin.accent.withValues(alpha: 0.55)
              : scheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: connected ? pin.accent : scheme.outline,
            ),
          ),
          const SizedBox(width: 5),
          CountryFlagBadge.small(countryCode: pin.countryCode),
          const SizedBox(width: 5),
          Text(
            tagText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: scheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}

class _MultiLocationMapPainter extends CustomPainter {
  final double originLat;
  final double originLon;
  final String originCode;
  final List<MergedRoutePin> pins;
  final double progress;
  final bool connected;
  final Color primary;
  final bool isDark;

  const _MultiLocationMapPainter({
    required this.originLat,
    required this.originLon,
    required this.originCode,
    required this.pins,
    required this.progress,
    required this.connected,
    required this.primary,
    required this.isDark,
  });

  /// Equirectangular projection tuned for populated latitudes (-58° to +78°).
  Offset _project(double lat, double lon, Size size) {
    final x = ((lon + 180.0) / 360.0) * size.width;
    final y = ((78.0 - lat.clamp(-58.0, 78.0)) / 136.0) * size.height;
    return Offset(x, y);
  }

  /// Higher-resolution multi-region continent & island outlines (lon, lat).
  static const List<List<(double, double)>> _landmasses = [
    // North & Central America
    [
      (-166, 65), (-154, 71), (-136, 69), (-118, 69), (-95, 68),
      (-82, 62), (-78, 52), (-64, 60), (-54, 52), (-66, 44),
      (-75, 38), (-81, 31), (-81, 25), (-88, 30), (-97, 26),
      (-96, 19), (-88, 16), (-83, 10), (-78, 8), (-84, 9),
      (-93, 15), (-105, 20), (-110, 24), (-117, 32), (-124, 40),
      (-125, 49), (-137, 58), (-152, 60), (-163, 55),
    ],
    // Greenland
    [
      (-52, 60), (-42, 60), (-24, 70), (-20, 77), (-44, 78), (-56, 72),
    ],
    // South America
    [
      (-78, 9), (-69, 11), (-60, 8), (-50, 1), (-35, -6),
      (-38, -14), (-41, -22), (-48, -26), (-53, -34), (-63, -41),
      (-67, -54), (-74, -52), (-72, -38), (-71, -18), (-81, -5), (-79, 2),
    ],
    // Continental Europe
    [
      (-9, 37), (-9, 43), (-2, 43), (-4, 48), (2, 51), (8, 54),
      (10, 57), (14, 54), (21, 55), (24, 59), (30, 60), (42, 66),
      (56, 68), (58, 54), (48, 46), (39, 45), (30, 46), (28, 41),
      (23, 37), (18, 40), (15, 38), (12, 42), (9, 44), (4, 43),
      (0, 39), (-5, 36),
    ],
    // Scandinavia
    [
      (5, 59), (10, 64), (18, 69), (29, 71), (31, 66),
      (22, 65), (20, 60), (16, 56), (11, 58),
    ],
    // UK & Ireland
    [
      (-6, 50), (-5, 55), (-3, 58), (1, 53), (1, 51),
    ],
    // Africa
    [
      (-17, 15), (-13, 28), (-6, 36), (10, 37), (12, 33),
      (25, 32), (33, 31), (42, 12), (51, 11), (41, -2),
      (40, -15), (35, -26), (28, -33), (18, -35), (14, -22),
      (12, -6), (9, 4), (2, 6), (-8, 5), (-15, 11),
    ],
    // Madagascar
    [
      (44, -25), (49, -13), (50, -18), (47, -25),
    ],
    // Middle East + Eurasia + India + SE Asia
    [
      (27, 41), (36, 42), (42, 42), (49, 40), (52, 46),
      (58, 54), (68, 70), (96, 75), (132, 72), (168, 66),
      (160, 58), (142, 54), (135, 44), (128, 35), (122, 31),
      (120, 23), (109, 20), (109, 12), (103, 2), (99, 8),
      (96, 17), (89, 22), (81, 15), (77, 8), (73, 19),
      (67, 25), (56, 26), (59, 22), (52, 15), (44, 13),
      (39, 21), (35, 31), (35, 37),
    ],
    // Japan
    [
      (130, 32), (136, 35), (141, 38), (144, 44), (140, 42), (135, 36),
    ],
    // Indonesia / Borneo
    [
      (96, 5), (105, -6), (116, -8), (119, -2), (117, 5), (109, 1),
    ],
    // Australia
    [
      (114, -22), (122, -17), (131, -12), (136, -12), (142, -11),
      (149, -20), (153, -28), (150, -37), (141, -38), (136, -35),
      (129, -32), (115, -34), (113, -26),
    ],
    // New Zealand
    [
      (167, -46), (173, -41), (178, -37), (174, -42), (170, -46),
    ],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Subtle radar graticule grid
    final gridPaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withValues(
        alpha: isDark ? 0.045 : 0.05,
      )
      ..strokeWidth = 0.7;
    for (var lat = -30.0; lat <= 60.0; lat += 30.0) {
      final y = _project(lat, 0, size).dy;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    for (var lon = -120.0; lon <= 120.0; lon += 60.0) {
      final x = _project(0, lon, size).dx;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }

    // 2. Detailed landmasses (soft fill + crisp coastline stroke)
    final landFill = Paint()
      ..color = isDark
          ? const Color(0xFF1A2833).withValues(alpha: 0.92)
          : const Color(0xFFC5D5CF).withValues(alpha: 0.85)
      ..style = PaintingStyle.fill;
    final landStroke = Paint()
      ..color = isDark
          ? primary.withValues(alpha: 0.14)
          : const Color(0xFF9BB4AC).withValues(alpha: 0.65)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75;

    for (final poly in _landmasses) {
      final path = Path();
      for (var i = 0; i < poly.length; i++) {
        final pt = _project(poly[i].$2, poly[i].$1, size);
        if (i == 0) {
          path.moveTo(pt.dx, pt.dy);
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
      }
      path.close();
      canvas.drawPath(path, landFill);
      canvas.drawPath(path, landStroke);
    }

    // 3. Origin point + subtle radar sweep
    final origin = _project(originLat, originLon, size);
    final originColor = isDark
        ? Colors.white.withValues(alpha: 0.85)
        : const Color(0xFF334155);

    // 4. Draw EVERY active destination arc & pin
    for (var i = 0; i < pins.length; i++) {
      final pin = pins[i];
      final dest = _project(pin.lat, pin.lon, size);
      final arcColor = connected ? pin.accent : originColor.withValues(alpha: 0.4);

      final mid = Offset((origin.dx + dest.dx) / 2, (origin.dy + dest.dy) / 2);
      final dist = (dest - origin).distance;
      // Fan arc curvature slightly so nearby European pins (NL & DE) stay visually distinct
      final spread = (i.isEven ? 1.0 : 1.32) + (i * 0.14);
      final lift = math.max(18.0, dist * 0.28 * spread).clamp(18.0, 74.0);
      final control = Offset(mid.dx, math.max(10.0, mid.dy - lift));

      final arcPath = Path()
        ..moveTo(origin.dx, origin.dy)
        ..quadraticBezierTo(control.dx, control.dy, dest.dx, dest.dy);

      // Soft neon glow under arc
      if (connected) {
        canvas.drawPath(
          arcPath,
          Paint()
            ..color = arcColor.withValues(alpha: isDark ? 0.24 : 0.18)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5.2
            ..strokeCap = StrokeCap.round,
        );
      }

      // Main route arc
      canvas.drawPath(
        arcPath,
        Paint()
          ..color = arcColor.withValues(alpha: connected ? 0.90 : 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = pin.isPrimary ? 2.0 : 1.65
          ..strokeCap = StrokeCap.round,
      );

      // Traveling glowing signal packet (phase-shifted per destination)
      if (connected) {
        final t = (progress + i * 0.23) % 1.0;
        final inv = 1.0 - t;
        final pulse = Offset(
          inv * inv * origin.dx + 2 * inv * t * control.dx + t * t * dest.dx,
          inv * inv * origin.dy + 2 * inv * t * control.dy + t * t * dest.dy,
        );
        canvas.drawCircle(
          pulse,
          6.2,
          Paint()..color = arcColor.withValues(alpha: 0.26),
        );
        canvas.drawCircle(
          pulse,
          2.6,
          Paint()..color = isDark ? Colors.white : arcColor,
        );

        // Sonar ripple at destination pin
        final rippleT = (progress + i * 0.31) % 1.0;
        canvas.drawCircle(
          dest,
          4.0 + rippleT * 13.0,
          Paint()
            ..color = arcColor.withValues(alpha: (1.0 - rippleT) * 0.42)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.25,
        );
      }

      // Destination pin core
      canvas.drawCircle(
        dest,
        4.6,
        Paint()..color = isDark ? const Color(0xFF0A1116) : Colors.white,
      );
      canvas.drawCircle(dest, 3.2, Paint()..color = arcColor);

      // Compact country code tag next to pin
      if (pin.countryCode.isNotEmpty) {
        final tp = TextPainter(
          text: TextSpan(
            text: pin.countryCode,
            style: TextStyle(
              fontSize: 8.5,
              fontWeight: FontWeight.w900,
              color: isDark ? Colors.white : const Color(0xFF0F172A),
              letterSpacing: 0.3,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final dxOffset = dest.dx > size.width * 0.8 ? -tp.width - 6 : 6.0;
        final dyOffset = i.isEven ? -tp.height - 2 : 4.0;
        final tagPos = Offset(
          (dest.dx + dxOffset).clamp(4.0, size.width - tp.width - 4),
          (dest.dy + dyOffset).clamp(24.0, size.height - 42.0),
        );
        final pill = RRect.fromRectAndRadius(
          Rect.fromLTWH(tagPos.dx - 3, tagPos.dy - 1.5, tp.width + 6, tp.height + 3),
          const Radius.circular(4),
        );
        canvas.drawRRect(
          pill,
          Paint()
            ..color = (isDark ? const Color(0xFF0E171D) : Colors.white)
                .withValues(alpha: 0.85),
        );
        canvas.drawRRect(
          pill,
          Paint()
            ..color = arcColor.withValues(alpha: 0.55)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.75,
        );
        tp.paint(canvas, tagPos);
      }
    }

    // 5. Origin pin drawn on top
    canvas.drawCircle(
      origin,
      5.2,
      Paint()..color = isDark ? const Color(0xFF0A1116) : Colors.white,
    );
    canvas.drawCircle(origin, 3.4, Paint()..color = originColor);
  }

  @override
  bool shouldRepaint(_MultiLocationMapPainter old) {
    if (old.progress != progress ||
        old.connected != connected ||
        old.originLat != originLat ||
        old.originLon != originLon ||
        old.pins.length != pins.length ||
        old.primary != primary ||
        old.isDark != isDark) {
      return true;
    }
    for (var i = 0; i < pins.length; i++) {
      final a = pins[i], b = old.pins[i];
      if (a.countryCode != b.countryCode ||
          a.lat != b.lat ||
          a.lon != b.lon ||
          a.accent != b.accent ||
          a.isPrimary != b.isPrimary) {
        return true;
      }
    }
    return false;
  }
}
