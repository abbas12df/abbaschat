import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../services/admin_api_service.dart';
import '../services/cyber_telemetry_service.dart';
import 'world_landmass_data.dart';

/// Strategic global infrastructure node rendered in 3D & listed in the HUD.
class _InfraNode {
  final String id;
  final String code;
  final String titleAr;
  final String regionLabel;
  final double latRad;
  final double lonRad;
  final Color color;
  final bool isHub;

  const _InfraNode({
    required this.id,
    required this.code,
    required this.titleAr,
    required this.regionLabel,
    required this.latRad,
    required this.lonRad,
    required this.color,
    this.isHub = false,
  });

  factory _InfraNode.deg({
    required String id,
    required String code,
    required String titleAr,
    required String regionLabel,
    required double latDeg,
    required double lonDeg,
    required Color color,
    bool isHub = false,
  }) {
    return _InfraNode(
      id: id,
      code: code,
      titleAr: titleAr,
      regionLabel: regionLabel,
      latRad: latDeg * math.pi / 180.0,
      lonRad: lonDeg * math.pi / 180.0,
      color: color,
      isHub: isHub,
    );
  }
}

class CyberGlobeWidget extends StatefulWidget {
  final EngineMetricsSnapshot metrics;
  final VoidCallback? onSendRealPing;
  final VoidCallback? onClearThreats;

  const CyberGlobeWidget({
    super.key,
    required this.metrics,
    this.onSendRealPing,
    this.onClearThreats,
  });

  @override
  State<CyberGlobeWidget> createState() => _CyberGlobeWidgetState();
}

class _CyberGlobeWidgetState extends State<CyberGlobeWidget>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  StreamSubscription<CyberMeteorEvent>? _meteorSub;

  // Start centered on Baghdad / Middle East (lon ~ 44.36°E -> -0.774 rad)
  double _autoYaw = -0.774;
  double _manualYaw = 0.0;
  double _pitch = 0.42; // ~24° N axial view showing Iraq, Europe, Asia & Africa
  double _zoom = 1.06;
  bool _isDragging = false;

  // Interactive Cyberspace Visual Layer Controls
  bool _showHexShield = true;
  bool _showSubmarineCables = true;
  bool _showDayNight = true;
  bool _showScannerWave = true;
  bool _autoRotateEnabled = true;

  // Live 3D Mouse Hover Position inside Canvas
  Offset? _hoverPos;

  // Smooth Camera Fly-To target when clicking a global server node or user IP pin
  int? _focusedNodeIndex;
  String? _focusedUserUid;
  double? _targetTotalYaw;
  double? _targetPitch;
  double? _targetZoom;

  double _threatBlend = 0.0; // 0.0 = Cyber Cyan Shield, 1.0 = Breach Crimson
  double _shieldFlash = 0.0; // Pulses when outer shield intercepts a blocked probe
  Duration _lastElapsed = Duration.zero;

  final List<_ActiveMeteor> _meteors = []; // External security threat vectors only
  final List<_ActiveMessageRelayFlow> _relayFlows = []; // 2-hop Sender -> DB -> Receiver IP flows
  final List<_ImpactRipple> _ripples = [];
  final List<_StarPoint> _stars = [];
  final List<_QuantumMote> _quantumMotes = [];
  final List<_GreatCircleArc> _arcs = [];
  final math.Random _rng = math.Random(77);

  static final List<_InfraNode> _nodes = [
    _InfraNode.deg(
      id: 'baghdad_hq',
      code: 'BGD-HQ',
      titleAr: 'مركز بغداد الرئيسي (HQ)',
      regionLabel: '33.3°N 44.4°E • العراق',
      latDeg: 33.3152,
      lonDeg: 44.3661,
      color: const Color(0xFFFFD60A), // Royal Cyber Gold
      isHub: true,
    ),
    _InfraNode.deg(
      id: 'firebase_rtdb',
      code: 'FB-SGP',
      titleAr: 'محرك Firebase RTDB',
      regionLabel: 'Asia-SE1 • سنغافورة',
      latDeg: 1.3521,
      lonDeg: 103.8198,
      color: const Color(0xFF00B4FF), // Electric Sapphire Blue
    ),
    _InfraNode.deg(
      id: 'supabase_eu',
      code: 'SB-FRA',
      titleAr: 'محرك Supabase Relay',
      regionLabel: 'EU-Central • فرانكفورت',
      latDeg: 50.1109,
      lonDeg: 8.6821,
      color: const Color(0xFF00F566), // Neon Matrix Emerald
    ),
    _InfraNode.deg(
      id: 'firestore_us',
      code: 'FS-IAD',
      titleAr: 'سحابة المصادقة Firestore',
      regionLabel: 'US-East • فيرجينيا',
      latDeg: 39.0438,
      lonDeg: -77.4874,
      color: const Color(0xFFC77DFF), // Space Amethyst Violet
    ),
    _InfraNode.deg(
      id: 'vercel_edge',
      code: 'VCL-LDN',
      titleAr: 'بوابة إشعارات Vercel',
      regionLabel: 'Global Edge • لندن',
      latDeg: 51.5074,
      lonDeg: -0.1278,
      color: const Color(0xFFFF4D9D), // Laser Magenta Rose
    ),
  ];

  @override
  void initState() {
    super.initState();
    _initStarfieldAndArcs();

    _threatBlend = widget.metrics.isUnderAttack ? 1.0 : 0.0;

    _meteorSub = CyberTelemetryService.instance.meteorStream.listen((event) {
      _spawnMeteorForEvent(event);
    });

    _ticker = createTicker(_onTick)..start();
  }

  void _initStarfieldAndArcs() {
    for (int i = 0; i < 220; i++) {
      final isHeroFlare = i % 19 == 0;
      _stars.add(
        _StarPoint(
          nx: _rng.nextDouble(),
          ny: _rng.nextDouble(),
          radius: isHeroFlare
              ? (1.75 + _rng.nextDouble() * 0.85)
              : (0.42 + _rng.nextDouble() * 1.25),
          twinkleSpeed: 0.8 + _rng.nextDouble() * 3.1,
          phase: _rng.nextDouble() * math.pi * 2,
          colorType: _rng.nextInt(5),
          depth: 0.18 + _rng.nextDouble() * 0.82,
        ),
      );
    }

    // 32 drifting 3D cyberspace quantum motes around orbital shell
    for (int m = 0; m < 32; m++) {
      _quantumMotes.add(
        _QuantumMote(
          latRad: (_rng.nextDouble() * 2.0 - 1.0) * 1.22,
          lonRad: _rng.nextDouble() * math.pi * 2,
          shellFactor: 1.18 + _rng.nextDouble() * 0.56,
          orbitSpeed: (0.04 + _rng.nextDouble() * 0.14) *
              (_rng.nextBool() ? 1.0 : -1.0),
          size: 0.85 + _rng.nextDouble() * 1.45,
          phase: _rng.nextDouble() * math.pi * 2,
          colorIndex: m % 4,
        ),
      );
    }

    final hub = _nodes.first;
    for (int i = 1; i < _nodes.length; i++) {
      final dest = _nodes[i];
      _arcs.add(
        _GreatCircleArc(
          startLat: hub.latRad,
          startLon: hub.lonRad,
          endLat: dest.latRad,
          endLon: dest.lonRad,
          heightFactor: 0.16 + (i % 3) * 0.06,
          baseSpeed: 0.28 + (i * 0.05),
          phase: i * 0.27,
          color: dest.color,
        ),
      );
    }
  }

  static const List<Color> _userPinPalette = [
    Color(0xFF00FFA3), // Mint Neon
    Color(0xFF38BDF8), // Sky Laser
    Color(0xFFF472B6), // Cyber Pink
    Color(0xFFFBBF24), // Warm Gold
    Color(0xFFA78BFA), // Soft Violet
    Color(0xFF4ADE80), // Neon Green
  ];

  /// Computes distinct 3D user pins from live IP Geolocation, applying a small
  /// local angular spread if multiple users share the exact same city/router IP.
  List<_ResolvedUserPin> _buildResolvedUserPins() {
    final endpoints = widget.metrics.userEndpoints.values.toList()
      ..sort((a, b) {
        if (a.isOnline != b.isOnline) return a.isOnline ? -1 : 1;
        if (a.isExactIpGeo != b.isExactIpGeo) return a.isExactIpGeo ? -1 : 1;
        return a.displayName.compareTo(b.displayName);
      });
    if (endpoints.isEmpty) return const [];

    final pins = <_ResolvedUserPin>[];
    for (int i = 0; i < endpoints.length; i++) {
      final ep = endpoints[i];
      double latDeg = ep.latDeg;
      double lonDeg = ep.lonDeg;

      // Check how many earlier pins are within 3.8 degrees (same city/router IP)
      int nearbyCount = 0;
      for (int j = 0; j < i; j++) {
        final prev = endpoints[j];
        if ((prev.latDeg - latDeg).abs() < 3.8 &&
            (prev.lonDeg - lonDeg).abs() < 3.8) {
          nearbyCount++;
        }
      }
      if (nearbyCount > 0) {
        final spreadAngle = nearbyCount * 2.15;
        latDeg = (latDeg + math.sin(spreadAngle) * 3.4).clamp(-80.0, 80.0);
        lonDeg = lonDeg + math.cos(spreadAngle) * 4.0;
      }

      pins.add(
        _ResolvedUserPin(
          endpoint: ep,
          latRad: latDeg * math.pi / 180.0,
          lonRad: lonDeg * math.pi / 180.0,
          color: _userPinPalette[i % _userPinPalette.length],
        ),
      );
    }
    return pins;
  }

  void _spawnMeteorForEvent(CyberMeteorEvent event) {
    final isAttack = event.type == MeteorType.securityAttack;
    final isBreach = isAttack && event.outcome == 'breached';
    final isBlockedAttack = isAttack && !isBreach;
    final isSupa = event.type == MeteorType.supabaseMessage;
    final isDiag = event.id.contains('diag_');

    // Distinct signature color + gradient tail per stream
    Color primaryMeteorColor;
    Color tailMeteorColor;
    if (isBlockedAttack) {
      primaryMeteorColor = const Color(0xFFFF9100); // Fiery Amber Plasma
      tailMeteorColor = const Color(0xFFFF3D00);
    } else if (isBreach) {
      primaryMeteorColor = const Color(0xFFFF003C); // Laser Crimson Alert
      tailMeteorColor = const Color(0xFF990024);
    } else if (isDiag) {
      primaryMeteorColor = isSupa
          ? const Color(0xFFFFD60A) // Golden Diagnostic Pulse (Supabase)
          : const Color(0xFFD946EF); // Fuchsia-Violet Diagnostic Pulse (Firebase)
      tailMeteorColor = isSupa
          ? const Color(0xFFF97316)
          : const Color(0xFF7E22CE);
    } else if (isSupa) {
      final variant = event.id.hashCode.abs() % 2;
      primaryMeteorColor = variant == 0
          ? const Color(0xFF00F566) // Neon Matrix Emerald
          : const Color(0xFFA3E635); // Electric Spring Lime
      tailMeteorColor = const Color(0xFF059669);
    } else {
      final variant = event.id.hashCode.abs() % 3;
      if (variant == 0) {
        primaryMeteorColor = const Color(0xFF00B4FF); // Electric Sapphire
        tailMeteorColor = const Color(0xFF1D4ED8);
      } else if (variant == 1) {
        primaryMeteorColor = const Color(0xFF818CF8); // Indigo Starlight
        tailMeteorColor = const Color(0xFF4338CA);
      } else {
        primaryMeteorColor = const Color(0xFF22D3EE); // Glacial Cyan
        tailMeteorColor = const Color(0xFF0E7490);
      }
    }

    // -------------------------------------------------------------------------
    // CASE A: Sent Messages -> 2-Hop Relay Simulation (Sender IP -> DB -> Receiver IP)
    // -------------------------------------------------------------------------
    if (!isAttack) {
      final resolvedPins = _buildResolvedUserPins();
      _ResolvedUserPin? senderPin;
      _ResolvedUserPin? receiverPin;

      for (final p in resolvedPins) {
        if (event.senderId != null && p.endpoint.uid == event.senderId) {
          senderPin = p;
        }
        if (event.receiverId != null && p.endpoint.uid == event.receiverId) {
          receiverPin = p;
        }
      }
      // If receiver wasn't matched or equals sender, pick another known user pin if available
      if ((receiverPin == null || receiverPin.endpoint.uid == senderPin?.endpoint.uid) &&
          resolvedPins.length >= 2) {
        for (final p in resolvedPins) {
          if (p.endpoint.uid != senderPin?.endpoint.uid) {
            receiverPin = p;
            break;
          }
        }
      }

      double sLat = senderPin?.latRad ?? (33.3152 * math.pi / 180.0);
      double sLon = senderPin?.lonRad ?? (44.3661 * math.pi / 180.0);
      double rLat = receiverPin?.latRad ?? (30.5085 * math.pi / 180.0);
      double rLon = receiverPin?.lonRad ?? (47.7804 * math.pi / 180.0);

      // Ensure visible angular separation if Sender & Receiver share identical coordinates
      if ((sLat - rLat).abs() < 0.045 && (sLon - rLon).abs() < 0.045) {
        sLat += 0.024;
        sLon -= 0.032;
        rLat -= 0.024;
        rLon += 0.032;
      }

      // Database Relay Server Node: index 2 = Supabase (Frankfurt), index 1 = Firebase (Singapore)
      final dbNode = isSupa ? _nodes[2] : _nodes[1];

      final senderTag = senderPin != null
          ? '${senderPin.endpoint.displayName} (${senderPin.endpoint.city})'
          : (event.senderId != null && event.senderId!.length >= 5
                ? 'مرسل ${event.senderId!.substring(0, 5)} • العراق'
                : 'المرسل الأول • العراق');

      final receiverTag = receiverPin != null
          ? '${receiverPin.endpoint.displayName} (${receiverPin.endpoint.city} • ${receiverPin.endpoint.ip})'
          : (event.receiverId != null && event.receiverId!.length >= 5
                ? 'مستلم ${event.receiverId!.substring(0, 5)} • العراق'
                : 'المستخدم الثاني • IP');

      if (_relayFlows.length >= 24) {
        _relayFlows.removeAt(0);
      }

      _relayFlows.add(
        _ActiveMessageRelayFlow(
          event: event,
          senderLat: sLat,
          senderLon: sLon,
          dbLat: dbNode.latRad,
          dbLon: dbNode.lonRad,
          receiverLat: rLat,
          receiverLon: rLon,
          senderTag: senderTag,
          dbCode: dbNode.code,
          receiverTag: receiverTag,
          primaryColor: primaryMeteorColor,
          tailColor: tailMeteorColor,
          dbColor: dbNode.color,
          progress: 0.0,
          speed: 0.42, // ~2.4s smooth 2-hop flight + 0.5s delivery glow
        ),
      );
      return;
    }

    // -------------------------------------------------------------------------
    // CASE B: External Security Attack -> Outer Threat Vector Intercepted by Shield
    // -------------------------------------------------------------------------
    final spawnAngle = _rng.nextDouble() * math.pi * 2;
    final curveOffset = (_rng.nextDouble() - 0.5) * 0.8;
    final targetRadiusNorm =
        isBlockedAttack ? 1.10 : (0.25 + _rng.nextDouble() * 0.45);
    final targetAngle = isBlockedAttack
        ? spawnAngle + (_rng.nextDouble() - 0.5) * 0.35
        : _rng.nextDouble() * math.pi * 2;

    if (_meteors.length >= 30) {
      _meteors.removeAt(0);
    }

    _meteors.add(
      _ActiveMeteor(
        event: event,
        spawnAngle: spawnAngle,
        curveOffset: curveOffset,
        targetRadiusNorm: targetRadiusNorm,
        targetAngle: targetAngle,
        progress: 0.0,
        speed: 0.82 + _rng.nextDouble() * 0.25,
        interceptedByShield: isBlockedAttack,
        primaryColor: primaryMeteorColor,
        tailColor: tailMeteorColor,
      ),
    );
  }

  void _onTick(Duration elapsed) {
    if (!mounted) return;
    final dt = _lastElapsed == Duration.zero
        ? 0.016
        : ((elapsed - _lastElapsed).inMicroseconds / 1000000.0).clamp(
            0.0,
            0.05,
          );
    _lastElapsed = elapsed;

    // 1. Camera Fly-To or Smooth Orbital Rotation (auto-pauses when zoomed > 1.55x!)
    if (_targetTotalYaw != null &&
        _targetPitch != null &&
        _targetZoom != null) {
      final currentTotal = _autoYaw + _manualYaw;
      final diffYaw = math.atan2(
        math.sin(_targetTotalYaw! - currentTotal),
        math.cos(_targetTotalYaw! - currentTotal),
      );
      final lerpFactor = (dt * 5.2).clamp(0.0, 1.0);
      _manualYaw += diffYaw * lerpFactor;
      _pitch += (_targetPitch! - _pitch) * lerpFactor;
      _zoom += (_targetZoom! - _zoom) * lerpFactor;
      // Release smooth fly-to interpolation once arrived so slider/wheel feels instant
      if (diffYaw.abs() < 0.004 &&
          (_targetPitch! - _pitch).abs() < 0.004 &&
          (_targetZoom! - _zoom).abs() < 0.01) {
        _targetTotalYaw = null;
        _targetPitch = null;
        _targetZoom = null;
      }
    } else if (_autoRotateEnabled &&
        !_isDragging &&
        _zoom <= 1.55 &&
        _focusedNodeIndex == null &&
        _focusedUserUid == null) {
      final rotSpeed = widget.metrics.isUnderAttack ? 0.24 : 0.10;
      _autoYaw = (_autoYaw + dt * rotSpeed) % (math.pi * 2);
    }

    // 2. Smooth color transition between Aegis Cyan (0.0) and Breach Crimson (1.0)
    final targetThreat = widget.metrics.isUnderAttack ? 1.0 : 0.0;
    if ((_threatBlend - targetThreat).abs() > 0.002) {
      _threatBlend += (targetThreat - _threatBlend) * (dt * 3.2).clamp(0.0, 1.0);
    } else {
      _threatBlend = targetThreat;
    }

    // 3. Shield interception flash decay
    if (_shieldFlash > 0.001) {
      _shieldFlash = (_shieldFlash - dt * 1.4).clamp(0.0, 1.0);
    } else {
      _shieldFlash = 0.0;
    }

    // 4. Advance Great-Circle infrastructure heartbeat streams
    final totalRpm =
        widget.metrics.firebaseMessagesPerMin + widget.metrics.supabaseMessagesPerMin;
    final rpmBoost = 1.0 + (totalRpm / 60.0).clamp(0.0, 1.8);
    for (final arc in _arcs) {
      arc.progress = (arc.progress + dt * arc.baseSpeed * rpmBoost) % 1.0;
    }

    // 5. Advance 2-Hop Message Relay Flows (Sender -> DB -> Receiver IP)
    for (int i = _relayFlows.length - 1; i >= 0; i--) {
      _relayFlows[i].progress += dt * _relayFlows[i].speed;
      if (_relayFlows[i].progress >= 1.24) {
        _relayFlows.removeAt(i);
      }
    }

    // 6. Advance external attack meteors & trigger shield/surface ripples
    for (int i = _meteors.length - 1; i >= 0; i--) {
      final m = _meteors[i];
      m.progress += dt * m.speed;
      if (m.progress >= 1.0) {
        if (m.interceptedByShield) {
          _shieldFlash = 1.0;
        }
        _ripples.add(
          _ImpactRipple(
            radiusNorm: m.targetRadiusNorm,
            angle: m.targetAngle,
            progress: 0.0,
            isAttack: m.event.type == MeteorType.securityAttack,
            isShieldIntercept: m.interceptedByShield,
            color: m.interceptedByShield
                ? const Color(0xFFFFD60A)
                : m.primaryColor,
          ),
        );
        _meteors.removeAt(i);
      }
    }

    // 7. Advance impact/interception ripples
    for (int i = _ripples.length - 1; i >= 0; i--) {
      _ripples[i].progress += dt * (_ripples[i].isShieldIntercept ? 1.15 : 1.45);
      if (_ripples[i].progress >= 1.0) {
        _ripples.removeAt(i);
      }
    }

    setState(() {});
  }

  void _focusOnNode(int index) {
    setState(() {
      _focusedUserUid = null;
      if (_focusedNodeIndex == index) {
        _focusedNodeIndex = null;
        _targetTotalYaw = null;
        _targetPitch = null;
        _targetZoom = 1.06;
        return;
      }
      final node = _nodes[index];
      _focusedNodeIndex = index;
      _targetTotalYaw = -node.lonRad;
      _targetPitch = node.latRad.clamp(-1.05, 1.05);
      _targetZoom = node.isHub ? 3.2 : 2.3;
    });
  }

  void _focusOnUserPin(_ResolvedUserPin pin) {
    setState(() {
      _focusedNodeIndex = null;
      if (_focusedUserUid == pin.endpoint.uid) {
        _focusedUserUid = null;
        _targetTotalYaw = null;
        _targetPitch = null;
        _targetZoom = 1.06;
        return;
      }
      _focusedUserUid = pin.endpoint.uid;
      _targetTotalYaw = -pin.lonRad;
      _targetPitch = pin.latRad.clamp(-1.05, 1.05);
      _targetZoom = 3.4; // Deep tactical zoom directly onto the user's IP city!
    });
  }

  void _stepZoom(double multiplier) {
    setState(() {
      _targetZoom = null;
      _zoom = (_zoom * multiplier).clamp(0.65, 6.0);
    });
  }

  void _setZoomDirect(double value) {
    setState(() {
      _targetZoom = null;
      _zoom = value.clamp(0.65, 6.0);
    });
  }

  void _focusIraqRegionZoom() {
    setState(() {
      _focusedNodeIndex = 0;
      _focusedUserUid = null;
      _targetTotalYaw = -_nodes[0].lonRad; // Baghdad / Iraq 44.36°E
      _targetPitch = _nodes[0].latRad;     // 33.31°N
      _targetZoom = 3.4;
    });
  }

  void _reset3DView() {
    setState(() {
      _focusedNodeIndex = null;
      _focusedUserUid = null;
      _targetTotalYaw = null;
      _targetPitch = null;
      _targetZoom = null;
      _autoYaw = -0.774; // Centered on Baghdad / Middle East
      _manualYaw = 0.0;
      _pitch = 0.42;
      _zoom = 1.06;
    });
  }

  Future<void> _handlePanicToggle(BuildContext context) async {
    final currentlyPanic = widget.metrics.isPanicMode;
    if (!currentlyPanic) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF081426),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Color(0xFFFF1744), width: 1.5),
          ),
          title: const Row(
            children: [
              Icon(Icons.gpp_maybe_rounded, color: Color(0xFFFF5252)),
              SizedBox(width: 10),
              Text('تفعيل بروتوكول الإغلاق الأمني الشامل؟'),
            ],
          ),
          content: const Text(
            'سيؤدي هذا الإجراء فوراً إلى تحويل المنظومة لوضع التحصين القصوى (Panic Lockdown)، وإيقاف ترحيل الرسائل والتسجيل الجديد مؤقتاً لحين انتهاء المراجعة الأمنية.',
            style: TextStyle(color: Colors.white70, height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFF1744),
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.lock_rounded, size: 16),
              label: const Text('تفعيل الإغلاق الفوري'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    try {
      await AdminApiService.instance.togglePanicLockdown(enable: !currentlyPanic);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor:
                !currentlyPanic ? const Color(0xFFD50000) : const Color(0xFF00897B),
            content: Text(
              !currentlyPanic
                  ? '🚨 تم تفعيل بروتوكول الإغلاق الأمني الشامل بنجاح'
                  : '✅ تم إلغاء وضع الطوارئ وعودة المنظومة للتشغيل الطبيعي',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر تبديل وضع الطوارئ: $e')),
        );
      }
    }
  }

  int _calculateDefconLevel() {
    final m = widget.metrics;
    if (m.isUnderAttack || m.isPanicMode) return 1;
    if (m.unresolvedThreatsCount >= 3) return 2;
    if (m.unresolvedThreatsCount > 0 || m.supabaseLoadPercent > 65) return 3;
    if (m.onlineUsersCount > 0 || m.firebaseMessagesPerMin > 0) return 4;
    return 5;
  }

  String _nodeMetricSubtitle(int index, EngineMetricsSnapshot m) {
    switch (index) {
      case 0:
        return '${m.onlineUsersCount} متصل نشط • غرف نشطة: ${m.activeTypingRoomsCount}';
      case 1:
        return '${m.firebaseRtdbLatencyMs} ms • ضغط ${m.firebaseLoadPercent.toStringAsFixed(0)}%';
      case 2:
        return '${m.supabaseLatencyMs} ms • ${m.supabaseWsConnected ? 'WS مباشر' : 'REST'}';
      case 3:
        return '${m.firestoreLatencyMs} ms • قواعد الحماية نشطة';
      case 4:
      default:
        return 'FCM TLS 1.3 • بدون كشف محتوى';
    }
  }

  bool _isNodeHealthy(int index, EngineMetricsSnapshot m) {
    switch (index) {
      case 0:
        return !m.isUnderAttack;
      case 1:
        return m.firebaseRtdbOnline || m.firestoreOnline;
      case 2:
        return m.supabaseRestOnline || m.supabaseWsConnected;
      case 3:
        return m.firestoreOnline || m.firebaseRtdbOnline;
      case 4:
      default:
        return true;
    }
  }

  @override
  void dispose() {
    _meteorSub?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  _HoveredTarget? _hitTest3DScene({
    required Offset pos,
    required Size size,
    required bool isWideCockpit,
    required List<_ResolvedUserPin> userPins,
    required EngineMetricsSnapshot m,
  }) {
    if (size.width <= 0 || size.height <= 0) return null;
    if (isWideCockpit) {
      if (pos.dx < 286 ||
          pos.dx > size.width - 290 ||
          pos.dy < 58 ||
          pos.dy > size.height - 48) {
        return null;
      }
    }

    final center = Offset(size.width / 2, size.height / 2 + 6);
    final baseDim = math.min(size.width, size.height);
    final globeRadius = baseDim * 0.305 * _zoom;
    final totalYaw = _autoYaw + _manualYaw;
    final cosP = math.cos(_pitch);
    final sinP = math.sin(_pitch);

    _Vec3 projectVec3(double lat, double lon, double r) {
      final theta = lon + totalYaw;
      final cosLat = math.cos(lat);
      final sinLat = math.sin(lat);
      final x0 = r * cosLat * math.sin(theta);
      final y0 = r * sinLat;
      final z0 = r * cosLat * math.cos(theta);
      return _Vec3(x0, y0 * cosP - z0 * sinP, y0 * sinP + z0 * cosP);
    }

    Offset toScreen(_Vec3 v) => Offset(center.dx + v.x, center.dy - v.y);

    double bestDist = 19.0;
    _HoveredTarget? best;

    // 1. Check 5 Global Infrastructure Server Nodes
    for (int i = 0; i < _nodes.length; i++) {
      final node = _nodes[i];
      final v = projectVec3(node.latRad, node.lonRad, globeRadius);
      if (v.z < 0.05) continue;
      final pt = toScreen(v);
      final d = (pos - pt).distance;
      if (d < bestDist) {
        bestDist = d;
        best = _HoveredTarget(
          kind: _HoverKind.infraNode,
          title: node.titleAr,
          subtitle: '${node.regionLabel} • ${_nodeMetricSubtitle(i, m)}',
          badge: _isNodeHealthy(i, m) ? '${node.code} • متصل' : '${node.code} • إنذار',
          color: node.color,
          screenPos: pt,
          nodeIndex: i,
        );
      }
    }

    // 2. Check Live User IP Geolocation Pins
    for (final pin in userPins) {
      final v = projectVec3(pin.latRad, pin.lonRad, globeRadius);
      if (v.z < 0.04) continue;
      final pt = toScreen(v);
      final d = (pos - pt).distance;
      if (d < bestDist) {
        bestDist = d;
        final ep = pin.endpoint;
        best = _HoveredTarget(
          kind: _HoverKind.userPin,
          title: ep.displayName,
          subtitle: '${ep.city}, ${ep.country} • IP: ${ep.ip}',
          badge: ep.isOnline ? 'متصل الآن' : 'غير متصل',
          color: pin.color,
          screenPos: pt,
          userPin: pin,
        );
      }
    }

    // 3. Check 3D Orbiting Cyber Satellites (when orbital rings are visible)
    if (_zoom < 2.35) {
      final timeSec = _lastElapsed.inMilliseconds / 1000.0;
      const satDefs = [
        (
          code: 'SAT-E2EE',
          title: 'قمر التشفير الطرفي SAT-E2EE',
          desc: 'توزيع مفاتيح RSA-2048-OAEP وتأمين الجلسات العابرة',
          rFac: 1.29,
          inc: 0.42,
          asc: 0.35,
          spd: 0.0,
          col: Color(0xFFB388FF),
        ),
        (
          code: 'SAT-SYNC',
          title: 'قمر المزامنة المزدوجة SAT-SYNC',
          desc: 'موازنة الترحيل اللحظي بين Firebase و Supabase',
          rFac: 1.41,
          inc: -0.58,
          asc: 1.90,
          spd: 2.3,
          col: Color(0xFFFFC300),
        ),
        (
          code: 'SAT-AEGIS',
          title: 'قمر الرصد والدرع SAT-AEGIS',
          desc: 'مراقبة التهديدات السيبرانية وحماية جدار التوكنات WAF',
          rFac: 1.52,
          inc: 0.85,
          asc: 3.80,
          spd: 4.5,
          col: Color(0xFFFF5C8A),
        ),
      ];
      for (final s in satDefs) {
        final ringR = globeRadius * s.rFac;
        final angle = (timeSec * 0.42 + s.spd) % (math.pi * 2);
        final cosInc = math.cos(s.inc);
        final sinInc = math.sin(s.inc);
        final cosNode = math.cos(s.asc + totalYaw * 0.18);
        final sinNode = math.sin(s.asc + totalYaw * 0.18);
        final xo = ringR * math.cos(angle);
        final yo = ringR * math.sin(angle) * sinInc;
        final zo = ringR * math.sin(angle) * cosInc;
        final x1 = xo * cosNode + zo * sinNode;
        final z1 = -xo * sinNode + zo * cosNode;
        final y = yo * cosP - z1 * sinP;
        final z = yo * sinP + z1 * cosP;
        if (z < 0) continue;
        final pt = Offset(center.dx + x1, center.dy - y);
        final d = (pos - pt).distance;
        if (d < bestDist) {
          bestDist = d;
          best = _HoveredTarget(
            kind: _HoverKind.satellite,
            title: s.title,
            subtitle: s.desc,
            badge: '${s.code} • مدار نشط',
            color: s.col,
            screenPos: pt,
            satCode: s.code,
          );
        }
      }
    }

    return best;
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.metrics;
    final isRed = m.isUnderAttack;
    final defcon = _calculateDefconLevel();
    final primaryAccent = Color.lerp(
      const Color(0xFF00E5FF),
      const Color(0xFFFF1744),
      _threatBlend,
    )!;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWideCockpit = constraints.maxWidth >= 980;
        final containerHeight = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : (isWideCockpit ? 645.0 : 545.0);
        final viewportSize = Size(constraints.maxWidth, containerHeight);

        final totalYawDeg =
            (((_autoYaw + _manualYaw) * 180 / math.pi) % 360 + 360) % 360;
        final pitchDeg = _pitch * 180 / math.pi;
        final userPins = _buildResolvedUserPins();
        _ResolvedUserPin? focusedUserPin;
        if (_focusedUserUid != null) {
          for (final p in userPins) {
            if (p.endpoint.uid == _focusedUserUid) {
              focusedUserPin = p;
              break;
            }
          }
        }

        final hoveredTarget = (_hoverPos != null && !_isDragging)
            ? _hitTest3DScene(
                pos: _hoverPos!,
                size: viewportSize,
                isWideCockpit: isWideCockpit,
                userPins: userPins,
                m: m,
              )
            : null;

        return Container(
          height: containerHeight,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: RadialGradient(
              center: const Alignment(0.0, -0.05),
              radius: 1.22,
              colors: [
                Color.lerp(
                  const Color(0xFF082246),
                  const Color(0xFF330615),
                  _threatBlend,
                )!,
                const Color(0xFF030B18),
                const Color(0xFF01040A),
              ],
            ),
            border: Border.all(
              color: primaryAccent.withValues(alpha: 0.52),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: primaryAccent.withValues(alpha: 0.20),
                blurRadius: 40,
                spreadRadius: 2,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Stack(
              children: [
                // 1. Full-Bleed 3D Holographic Space & Earth Canvas with Direct 3D Hover & Click Picking
                Positioned.fill(
                  child: MouseRegion(
                    cursor: hoveredTarget != null
                        ? SystemMouseCursors.click
                        : (_isDragging
                              ? SystemMouseCursors.grabbing
                              : SystemMouseCursors.grab),
                    onHover: (ev) {
                      _hoverPos = ev.localPosition;
                    },
                    onExit: (_) {
                      _hoverPos = null;
                    },
                    child: Listener(
                      onPointerSignal: (event) {
                        if (event is PointerScrollEvent) {
                          GestureBinding.instance.pointerSignalResolver.register(
                            event,
                            (resolved) {
                              final scroll = resolved as PointerScrollEvent;
                              setState(() {
                                _targetZoom = null;
                                final factor = scroll.scrollDelta.dy > 0
                                    ? 0.86
                                    : 1.16;
                                _zoom = (_zoom * factor).clamp(0.65, 6.0);
                              });
                            },
                          );
                        }
                      },
                      child: GestureDetector(
                        onDoubleTap: () => _stepZoom(1.45),
                        onTapUp: (details) {
                          final hit = _hitTest3DScene(
                            pos: details.localPosition,
                            size: viewportSize,
                            isWideCockpit: isWideCockpit,
                            userPins: userPins,
                            m: m,
                          );
                          if (hit != null) {
                            if (hit.kind == _HoverKind.infraNode &&
                                hit.nodeIndex != null) {
                              _focusOnNode(hit.nodeIndex!);
                            } else if (hit.kind == _HoverKind.userPin &&
                                hit.userPin != null) {
                              _focusOnUserPin(hit.userPin!);
                            }
                          } else if (_focusedNodeIndex != null ||
                              _focusedUserUid != null) {
                            setState(() {
                              _focusedNodeIndex = null;
                              _focusedUserUid = null;
                              _targetTotalYaw = null;
                              _targetPitch = null;
                              _targetZoom = null;
                            });
                          }
                        },
                        onPanStart: (_) {
                          _isDragging = true;
                          _focusedNodeIndex = null;
                          _focusedUserUid = null;
                          _targetTotalYaw = null;
                          _targetPitch = null;
                          _targetZoom = null;
                        },
                        onPanEnd: (_) => _isDragging = false,
                        onPanCancel: () => _isDragging = false,
                        onPanUpdate: (details) {
                          final panScale = 0.0082 / _zoom.clamp(0.85, 5.5);
                          setState(() {
                            _manualYaw += details.delta.dx * panScale;
                            _pitch = (_pitch - details.delta.dy * panScale)
                                .clamp(-1.18, 1.18);
                          });
                        },
                        child: CustomPaint(
                          painter: _CyberGlobePainter(
                            totalYaw: _autoYaw + _manualYaw,
                            pitch: _pitch,
                            zoom: _zoom,
                            threatBlend: _threatBlend,
                            shieldFlash: _shieldFlash,
                            timeSeconds: _lastElapsed.inMilliseconds / 1000.0,
                            showHexShield: _showHexShield,
                            showSubmarineCables: _showSubmarineCables,
                            showDayNight: _showDayNight,
                            showScannerWave: _showScannerWave,
                            stars: _stars,
                            quantumMotes: _quantumMotes,
                            nodes: _nodes,
                            focusedNodeIndex: _focusedNodeIndex,
                            hoveredNodeIndex: hoveredTarget?.nodeIndex,
                            userPins: userPins,
                            focusedUserUid: _focusedUserUid,
                            hoveredUserUid: hoveredTarget?.userPin?.endpoint.uid,
                            hoveredSatCode: hoveredTarget?.satCode,
                            arcs: _arcs,
                            relayFlows: _relayFlows,
                            meteors: _meteors,
                            ripples: _ripples,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // 1B. Floating Holographic 3D Hover Inspection Card (Non-blocking)
                if (hoveredTarget != null)
                  Positioned(
                    left: (hoveredTarget.screenPos.dx + 16).clamp(
                      isWideCockpit ? 286.0 : 12.0,
                      (viewportSize.width - (isWideCockpit ? 535.0 : 255.0))
                          .clamp(12.0, viewportSize.width),
                    ),
                    top: (hoveredTarget.screenPos.dy - 32).clamp(
                      64.0,
                      (viewportSize.height - 135.0).clamp(64.0, viewportSize.height),
                    ),
                    child: IgnorePointer(
                      child: _HoverInspectionTooltip(target: hoveredTarget),
                    ),
                  ),

                // 2. Structured 3-Zone Tactical HUD Overlay (Zero Clutter Over Earth!)
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                    child: Column(
                      children: [
                        // --- TOP TACTICAL COMMAND BAR ---
                        _buildTopCommandBar(m, isRed, defcon, primaryAccent),

                        const SizedBox(height: 12),

                        // --- MIDDLE COCKPIT WORKSPACE ---
                        Expanded(
                          child: isWideCockpit
                              ? Row(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    // Right Wing (in RTL, first child is on the RIGHT): Security & Defense Matrix
                                    SizedBox(
                                      width: 272,
                                      child: _buildRightSecurityWing(
                                        context,
                                        m,
                                        isRed,
                                        defcon,
                                        primaryAccent,
                                      ),
                                    ),

                                    // Center 3D Globe Viewport + Floating Zoom Bar, Layer Strip & Callout
                                    Expanded(
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          // Top-Center Planetary Zoom Pod + Cyberspace Layer Controls
                                          Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              _buildPlanetaryZoomBar(
                                                primaryAccent,
                                              ),
                                              const SizedBox(height: 6),
                                              _buildCyberspaceLayerBar(
                                                primaryAccent,
                                              ),
                                            ],
                                          ),

                                          // Bottom-Center Focused Callout (Non-blocking)
                                          IgnorePointer(
                                            child: _focusedNodeIndex != null
                                                ? Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                          bottom: 6,
                                                        ),
                                                    child: _FocusedNodeCallout(
                                                      node: _nodes[
                                                          _focusedNodeIndex!],
                                                      subtitle:
                                                          _nodeMetricSubtitle(
                                                            _focusedNodeIndex!,
                                                            m,
                                                          ),
                                                    ),
                                                  )
                                                : focusedUserPin != null
                                                    ? Padding(
                                                        padding:
                                                            const EdgeInsets.only(
                                                              bottom: 6,
                                                            ),
                                                        child:
                                                            _FocusedUserCallout(
                                                              pin:
                                                                  focusedUserPin,
                                                            ),
                                                      )
                                                    : const SizedBox.shrink(),
                                          ),
                                        ],
                                      ),
                                    ),

                                    // Left Wing (in RTL, last child is on the LEFT): Global Nodes, User IPs & Sonar Radar
                                    SizedBox(
                                      width: 268,
                                      child: _buildLeftNodesAndSonarWing(
                                        m,
                                        isRed,
                                        primaryAccent,
                                        userPins,
                                      ),
                                    ),
                                  ],
                                )
                              : _buildCompactViewportOverlay(
                                  context,
                                  m,
                                  isRed,
                                  primaryAccent,
                                ),
                        ),

                        const SizedBox(height: 10),

                        // --- BOTTOM UNIFIED TELEMETRY & LEGEND BAR ---
                        _buildBottomTelemetryBar(
                          m,
                          primaryAccent,
                          totalYawDeg,
                          pitchDeg,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopCommandBar(
    EngineMetricsSnapshot m,
    bool isRed,
    int defcon,
    Color primaryAccent,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF040D1C).withValues(alpha: 0.84),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: primaryAccent.withValues(alpha: 0.35)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Pulsing Core Status Orb
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: primaryAccent,
                boxShadow: [
                  BoxShadow(
                    color: primaryAccent,
                    blurRadius: 10,
                    spreadRadius: 1.5,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 9),
            Text(
              isRed
                  ? 'حالة الكرة الأرضية: خطر / هجوم مرصود (${m.unresolvedThreatsCount} غير معالج)'
                  : 'حالة الكرة الأرضية: آمنة ومستقرة (الدرع الأزرق نشط)',
              style: TextStyle(
                color: isRed
                    ? const Color(0xFFFF8A80)
                    : const Color(0xFF90E0EF),
                fontWeight: FontWeight.bold,
                fontSize: 12.5,
              ),
            ),
            const SizedBox(width: 14),
            Container(
              width: 1,
              height: 18,
              color: Colors.white.withValues(alpha: 0.14),
            ),
            const SizedBox(width: 14),
            Icon(
              Icons.hub_outlined,
              size: 15,
              color: Colors.tealAccent.withValues(alpha: 0.85),
            ),
            const SizedBox(width: 6),
            Text(
              m.activeEngineMode,
              style: const TextStyle(color: Colors.white70, fontSize: 11.5),
            ),
            const SizedBox(width: 16),
            _DefconGaugePill(level: defcon),
            const SizedBox(width: 10),
            InkWell(
              onTap: _reset3DView,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.tealAccent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: Colors.tealAccent.withValues(alpha: 0.45),
                  ),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.center_focus_strong,
                      size: 14,
                      color: Colors.tealAccent,
                    ),
                    SizedBox(width: 5),
                    Text(
                      'إعادة ضبط 3D',
                      style: TextStyle(
                        color: Colors.tealAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRightSecurityWing(
    BuildContext context,
    EngineMetricsSnapshot m,
    bool isRed,
    int defcon,
    Color primaryAccent,
  ) {
    return _TacticalGlassPanel(
      accentColor: primaryAccent,
      title: 'منظومة الدرع والأمن السيبراني',
      headerIcon: Icons.shield_outlined,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. 4-Layer Security Matrix
            _SecurityLayerRow(
              icon: Icons.enhanced_encryption_rounded,
              title: 'تشفير E2EE المزدوج',
              subtitle: 'RSA-2048-OAEP + AES-256-GCM',
              badgeText: 'مؤمّن',
              color: const Color(0xFF00E676),
            ),
            const SizedBox(height: 7),
            _SecurityLayerRow(
              icon: Icons.gavel_rounded,
              title: 'الردع التلقائي (IPS Auto-Ban)',
              subtitle: m.isAutoBanActive
                  ? 'حظر تلقائي بعد 3 مخالفات حرجة'
                  : 'الحظر التلقائي متوقف',
              badgeText: 'حظر: ${m.autoBannedCount}',
              color: m.isAutoBanActive
                  ? const Color(0xFF00E5FF)
                  : Colors.orangeAccent,
            ),
            const SizedBox(height: 7),
            _SecurityLayerRow(
              icon: Icons.verified_user_outlined,
              title: 'جدار التوكنات (WAF Shield)',
              subtitle:
                  'مصدود بالجلسة: ${m.totalAttacksSessionCount} • اختراق: ${m.breachedThreatsCount}',
              badgeText: m.breachedThreatsCount == 0 ? '100% صد' : 'إنذار!',
              color: m.breachedThreatsCount == 0
                  ? const Color(0xFF00F5D4)
                  : const Color(0xFFFF1744),
            ),
            const SizedBox(height: 7),
            _SecurityLayerRow(
              icon: Icons.memory_rounded,
              title: 'العزل الصفري (Zero-Knowledge)',
              subtitle:
                  'طابور عابر مؤقت: ${m.firebaseQueueCount + m.supabaseQueueCount} حزمة',
              badgeText: '0MB نص',
              color: const Color(0xFF90E0EF),
            ),

            const SizedBox(height: 12),

            // 2. Active Threat Monitor Readout
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isRed
                    ? const Color(0xFFFF1744).withValues(alpha: 0.14)
                    : Colors.white.withValues(alpha: 0.03),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isRed
                      ? const Color(0xFFFF1744).withValues(alpha: 0.65)
                      : Colors.white.withValues(alpha: 0.10),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    isRed ? Icons.gpp_bad_rounded : Icons.radar_rounded,
                    color: isRed
                        ? const Color(0xFFFF5252)
                        : const Color(0xFF00E5FF),
                    size: 19,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isRed ? 'آخر تهديد نشط مرصود:' : 'حالة الرصد الجنائي:',
                          style: const TextStyle(
                            fontSize: 10,
                            color: Colors.white54,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isRed
                              ? (m.lastAttackTitle ?? 'هجوم نشط قيد الرصد')
                              : 'لا توجد اختراقات نشطة',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: isRed
                                ? const Color(0xFFFF8A80)
                                : const Color(0xFF90E0EF),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // 3. Tactical Command Buttons
            if (widget.onSendRealPing != null)
              _TacticalCommandButton(
                icon: Icons.bolt_rounded,
                label: 'إرسال نبضة فحص مشفرة حية',
                color: const Color(0xFF00E5FF),
                onTap: widget.onSendRealPing!,
              ),
            if (widget.onSendRealPing != null) const SizedBox(height: 7),

            if ((isRed || m.unresolvedThreatsCount > 0) &&
                widget.onClearThreats != null) ...[
              _TacticalCommandButton(
                icon: Icons.done_all_rounded,
                label: 'تأكيد زوال الخطر وتصفير الإنذار',
                color: const Color(0xFF00E676),
                filled: true,
                onTap: widget.onClearThreats!,
              ),
              const SizedBox(height: 7),
            ],

            _TacticalCommandButton(
              icon: m.isPanicMode
                  ? Icons.lock_open_rounded
                  : Icons.warning_amber_rounded,
              label: m.isPanicMode
                  ? 'إلغاء وضع الطوارئ (فك الإغلاق)'
                  : 'تفعيل الإغلاق الأمني الشامل',
              color: m.isPanicMode
                  ? const Color(0xFFFF1744)
                  : Colors.orangeAccent,
              filled: m.isPanicMode,
              onTap: () => _handlePanicToggle(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLeftNodesAndSonarWing(
    EngineMetricsSnapshot m,
    bool isRed,
    Color primaryAccent,
    List<_ResolvedUserPin> userPins,
  ) {
    return _TacticalGlassPanel(
      accentColor: primaryAccent,
      title: 'عُقد البيانات ومواقع IP المستخدمين',
      headerIcon: Icons.public_rounded,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'عُقد قواعد البيانات العالمية (اضغط للتوجيه 3D):',
              style: TextStyle(color: Colors.white54, fontSize: 10.2),
            ),
            const SizedBox(height: 6),
            for (int i = 0; i < _nodes.length; i++) ...[
              _InfraNodeTile(
                node: _nodes[i],
                subtitle: _nodeMetricSubtitle(i, m),
                isHealthy: _isNodeHealthy(i, m),
                isSelected: _focusedNodeIndex == i,
                onTap: () => _focusOnNode(i),
              ),
              if (i < _nodes.length - 1) const SizedBox(height: 5),
            ],

            if (userPins.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text(
                'المستخدمون ومواقع الـ IP الجغرافية:',
                style: TextStyle(color: Colors.white54, fontSize: 10.2),
              ),
              const SizedBox(height: 2),
              const Text(
                'تُعرض الدولة ومزود الإنترنت الفعلي للـ IP (وليس GPS دقيق)',
                style: TextStyle(color: Colors.white38, fontSize: 8.8),
              ),
              const SizedBox(height: 6),
              for (int u = 0; u < userPins.take(6).length; u++) ...[
                _UserGeoPinTile(
                  pin: userPins[u],
                  isSelected: _focusedUserUid == userPins[u].endpoint.uid,
                  onTap: () => _focusOnUserPin(userPins[u]),
                ),
                if (u < userPins.take(6).length - 1) const SizedBox(height: 5),
              ],
            ],

            const SizedBox(height: 10),

            // Live Sweeping Polar Sonar Radar
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF020814).withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: primaryAccent.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 66,
                    height: 66,
                    child: CustomPaint(
                      painter: _SonarRadarPainter(
                        timeSeconds: _lastElapsed.inMilliseconds / 1000.0,
                        accentColor: primaryAccent,
                        meteors: _meteors,
                        relayFlows: _relayFlows,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'رادار الرصد والمسار الثنائي',
                          style: TextStyle(
                            fontSize: 11.2,
                            fontWeight: FontWeight.bold,
                            color: primaryAccent,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'تدفق حي: ${m.firebaseMessagesPerMin + m.supabaseMessagesPerMin} رسالة/د',
                          style: const TextStyle(
                            fontSize: 10.2,
                            color: Colors.white70,
                          ),
                        ),
                        Text(
                          'رحلات ترحيل نشطة: ${_relayFlows.length}',
                          style: const TextStyle(
                            fontSize: 10.2,
                            color: Color(0xFF00FFA3),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPlanetaryZoomBar(Color primaryAccent) {
    final zoomPct = (_zoom * 100).round();
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 10),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFF040D1E).withValues(alpha: 0.86),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: primaryAccent.withValues(alpha: 0.36)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 12,
          ),
        ],
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ZoomIconBtn(
              icon: Icons.remove_rounded,
              tooltip: 'تبعيد الكوكب',
              onTap: () => _stepZoom(0.78),
            ),
            SizedBox(
              width: 115,
              height: 24,
              child: SliderTheme(
                data: SliderThemeData(
                  trackHeight: 2.5,
                  activeTrackColor: primaryAccent,
                  inactiveTrackColor: Colors.white24,
                  thumbColor: Colors.white,
                  overlayShape: SliderComponentShape.noOverlay,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 5.5,
                  ),
                ),
                child: Slider(
                  value: _zoom.clamp(0.65, 6.0),
                  min: 0.65,
                  max: 6.0,
                  onChanged: _setZoomDirect,
                ),
              ),
            ),
            _ZoomIconBtn(
              icon: Icons.add_rounded,
              tooltip: 'تقريب الكوكب',
              onTap: () => _stepZoom(1.28),
            ),
            const SizedBox(width: 6),
            Text(
              '$zoomPct%',
              style: TextStyle(
                color: primaryAccent,
                fontSize: 10.5,
                fontWeight: FontWeight.bold,
                fontFamily: 'Consolas',
              ),
            ),
            const SizedBox(width: 10),
            Container(
              width: 1,
              height: 14,
              color: Colors.white.withValues(alpha: 0.16),
            ),
            const SizedBox(width: 8),
            _ZoomPresetChip(
              label: '1x كوكبي',
              active: _zoom < 1.5,
              color: const Color(0xFF00B4FF),
              onTap: _reset3DView,
            ),
            const SizedBox(width: 5),
            _ZoomPresetChip(
              label: 'تقريب العراق 3.4x',
              active: _zoom >= 2.5 && _zoom < 4.3,
              color: const Color(0xFFFFD60A),
              onTap: _focusIraqRegionZoom,
            ),
            const SizedBox(width: 5),
            _ZoomPresetChip(
              label: 'تقريب دقيق 5x',
              active: _zoom >= 4.3,
              color: const Color(0xFF00FFA3),
              onTap: () => _setZoomDirect(5.0),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCyberspaceLayerBar(Color primaryAccent) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 10),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF030A18).withValues(alpha: 0.80),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _LayerToggleChip(
              icon: Icons.hexagon_outlined,
              label: 'الدرع السداسي',
              active: _showHexShield,
              color: const Color(0xFF00E5FF),
              onTap: () => setState(() => _showHexShield = !_showHexShield),
            ),
            const SizedBox(width: 5),
            _LayerToggleChip(
              icon: Icons.cable_rounded,
              label: 'الكابلات البحرية',
              active: _showSubmarineCables,
              color: const Color(0xFF38BDF8),
              onTap: () =>
                  setState(() => _showSubmarineCables = !_showSubmarineCables),
            ),
            const SizedBox(width: 5),
            _LayerToggleChip(
              icon: Icons.nights_stay_outlined,
              label: 'الليل وأضواء المدن',
              active: _showDayNight,
              color: const Color(0xFFFFD166),
              onTap: () => setState(() => _showDayNight = !_showDayNight),
            ),
            const SizedBox(width: 5),
            _LayerToggleChip(
              icon: Icons.radar_rounded,
              label: 'المسح المداري',
              active: _showScannerWave,
              color: const Color(0xFF00FFA3),
              onTap: () => setState(() => _showScannerWave = !_showScannerWave),
            ),
            const SizedBox(width: 5),
            _LayerToggleChip(
              icon: _autoRotateEnabled
                  ? Icons.sync_rounded
                  : Icons.pause_circle_outline_rounded,
              label: _autoRotateEnabled ? 'دوران نشط' : 'دوران متوقف',
              active: _autoRotateEnabled,
              color: primaryAccent,
              onTap: () =>
                  setState(() => _autoRotateEnabled = !_autoRotateEnabled),
            ),
          ],
        ),
      ),
    );
  }

  /// Compact clean overlay when screen width < 980px (e.g. narrow windows or tests).
  Widget _buildCompactViewportOverlay(
    BuildContext context,
    EngineMetricsSnapshot m,
    bool isRed,
    Color primaryAccent,
  ) {
    return Stack(
      children: [
        Positioned(
          top: 4,
          left: 0,
          right: 0,
          child: Center(child: _buildPlanetaryZoomBar(primaryAccent)),
        ),
        if (isRed)
          Positioned(
            top: 44,
            right: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF28050E).withValues(alpha: 0.88),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFF1744)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.gpp_bad_rounded,
                    size: 16,
                    color: Color(0xFFFF5252),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    m.lastAttackTitle ?? 'هجوم نشط قيد الرصد',
                    style: const TextStyle(
                      color: Color(0xFFFF8A80),
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ),
        Positioned(
          bottom: 4,
          left: 0,
          right: 0,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.onSendRealPing != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: _TacticalCommandButton(
                      icon: Icons.bolt_rounded,
                      label: 'فحص مشفر حي',
                      color: const Color(0xFF00E5FF),
                      compact: true,
                      onTap: widget.onSendRealPing!,
                    ),
                  ),
                if (isRed && widget.onClearThreats != null)
                  _TacticalCommandButton(
                    icon: Icons.verified_user,
                    label: 'تأكيد زوال الخطر',
                    color: const Color(0xFF00E676),
                    compact: true,
                    filled: true,
                    onTap: widget.onClearThreats!,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBottomTelemetryBar(
    EngineMetricsSnapshot m,
    Color primaryAccent,
    double yawDeg,
    double pitchDeg,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFF040C1A).withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const _LegendDot(
              color: Color(0xFFFFD60A),
              label: 'مركز بغداد HQ',
            ),
            const SizedBox(width: 12),
            const _LegendDot(
              color: Color(0xFF00B4FF),
              label: 'شهاب Firebase',
            ),
            const SizedBox(width: 12),
            const _LegendDot(
              color: Color(0xFF00F566),
              label: 'شهاب Supabase',
            ),
            const SizedBox(width: 12),
            const _LegendDot(
              color: Color(0xFFD946EF),
              label: 'فحص تشفيري / Firestore',
            ),
            const SizedBox(width: 12),
            const _LegendDot(
              color: Color(0xFFFF4D9D),
              label: 'بوابة Vercel',
            ),
            const SizedBox(width: 12),
            const _LegendDot(
              color: Color(0xFFFF9100),
              label: 'تهديد صدّه الدرع',
            ),
            const SizedBox(width: 12),
            const _LegendDot(
              color: Color(0xFFFF003C),
              label: 'اختراق حرج',
            ),
            const SizedBox(width: 16),
            Container(
              width: 1,
              height: 14,
              color: Colors.white.withValues(alpha: 0.14),
            ),
            const SizedBox(width: 16),
            Text(
              'AZIMUTH: ${yawDeg.toStringAsFixed(1)}°   •   ELEV: ${pitchDeg.toStringAsFixed(1)}°   •   ZOOM: ${_zoom.toStringAsFixed(2)}x   •   اسحب بالماوس للتدوير الحر 360°',
              style: TextStyle(
                color: primaryAccent.withValues(alpha: 0.85),
                fontSize: 10.8,
                fontFamily: 'Consolas',
                letterSpacing: 0.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// Tactical Sub-Widgets (Glass Panels, Matrix Rows, Node Tiles, Defcon Pill)
// =============================================================================

class _TacticalGlassPanel extends StatelessWidget {
  final Color accentColor;
  final String title;
  final IconData headerIcon;
  final Widget child;

  const _TacticalGlassPanel({
    required this.accentColor,
    required this.title,
    required this.headerIcon,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFF071529).withValues(alpha: 0.84),
            const Color(0xFF030A16).withValues(alpha: 0.88),
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accentColor.withValues(alpha: 0.30)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 16,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(headerIcon, size: 15, color: accentColor),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Divider(
              height: 1,
              color: accentColor.withValues(alpha: 0.18),
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _SecurityLayerRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String badgeText;
  final Color color;

  const _SecurityLayerRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.badgeText,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 11.2,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 9.8, color: Colors.white54),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: color.withValues(alpha: 0.40)),
            ),
            child: Text(
              badgeText,
              style: TextStyle(
                color: color,
                fontSize: 9.8,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TacticalCommandButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final bool filled;
  final bool compact;
  final VoidCallback onTap;

  const _TacticalCommandButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.filled = false,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 12 : 10,
            vertical: compact ? 7 : 8,
          ),
          decoration: BoxDecoration(
            color: filled
                ? color.withValues(alpha: 0.24)
                : color.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: color.withValues(alpha: filled ? 0.85 : 0.48),
            ),
          ),
          child: Row(
            mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.2,
                    fontWeight: FontWeight.bold,
                    color: filled ? Colors.white : color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfraNodeTile extends StatelessWidget {
  final _InfraNode node;
  final String subtitle;
  final bool isHealthy;
  final bool isSelected;
  final VoidCallback onTap;

  const _InfraNodeTile({
    required this.node,
    required this.subtitle,
    required this.isHealthy,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final statusColor =
        isHealthy ? const Color(0xFF00E676) : const Color(0xFFFF5252);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          decoration: BoxDecoration(
            color: isSelected
                ? node.color.withValues(alpha: 0.18)
                : Colors.white.withValues(alpha: 0.03),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected
                  ? node.color.withValues(alpha: 0.85)
                  : Colors.white.withValues(alpha: 0.08),
              width: isSelected ? 1.3 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: statusColor,
                  boxShadow: [BoxShadow(color: statusColor, blurRadius: 5)],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      node.titleAr,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.2,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 9.8,
                        color: Colors.white60,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Text(
                node.code,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Consolas',
                  color: node.color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FocusedNodeCallout extends StatelessWidget {
  final _InfraNode node;
  final String subtitle;

  const _FocusedNodeCallout({required this.node, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF041022).withValues(alpha: 0.90),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: node.color.withValues(alpha: 0.75)),
        boxShadow: [
          BoxShadow(
            color: node.color.withValues(alpha: 0.28),
            blurRadius: 16,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.my_location_rounded, size: 15, color: node.color),
          const SizedBox(width: 8),
          Text(
            '${node.titleAr}  •  ${node.regionLabel}  •  $subtitle',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _UserGeoPinTile extends StatelessWidget {
  final _ResolvedUserPin pin;
  final bool isSelected;
  final VoidCallback onTap;

  const _UserGeoPinTile({
    required this.pin,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ep = pin.endpoint;
    final onlineColor =
        ep.isOnline ? const Color(0xFF00E676) : Colors.blueGrey.shade300;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            color: isSelected
                ? pin.color.withValues(alpha: 0.18)
                : Colors.white.withValues(alpha: 0.03),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected
                  ? pin.color.withValues(alpha: 0.85)
                  : Colors.white.withValues(alpha: 0.08),
              width: isSelected ? 1.3 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.person_pin_circle_rounded, size: 15, color: pin.color),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ep.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.8,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      '${ep.city} • ${ep.ip}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 9.4,
                        fontFamily: 'Consolas',
                        color: Colors.white60,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: onlineColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FocusedUserCallout extends StatelessWidget {
  final _ResolvedUserPin pin;

  const _FocusedUserCallout({required this.pin});

  @override
  Widget build(BuildContext context) {
    final ep = pin.endpoint;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF041022).withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: pin.color.withValues(alpha: 0.85)),
        boxShadow: [
          BoxShadow(
            color: pin.color.withValues(alpha: 0.30),
            blurRadius: 16,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.person_pin_circle_rounded, size: 16, color: pin.color),
          const SizedBox(width: 8),
          Text(
            '${ep.displayName}  •  ${ep.city}, ${ep.country}  •  IP: ${ep.ip}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _DefconGaugePill extends StatelessWidget {
  final int level;
  const _DefconGaugePill({required this.level});

  Color _levelColor() {
    switch (level) {
      case 1:
        return const Color(0xFFFF1744);
      case 2:
        return const Color(0xFFFF5252);
      case 3:
        return const Color(0xFFFFB703);
      case 4:
        return const Color(0xFF00E5FF);
      case 5:
      default:
        return const Color(0xFF00E676);
    }
  }

  String _levelTitle() {
    switch (level) {
      case 1:
        return 'DEFCON 1 • أقصى استنفار';
      case 2:
        return 'DEFCON 2 • جاهزية عليا';
      case 3:
        return 'DEFCON 3 • مراقبة نشطة';
      case 4:
        return 'DEFCON 4 • تشغيل آمن';
      case 5:
      default:
        return 'DEFCON 5 • سلام واستقرار';
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _levelColor();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.shield_moon_rounded, size: 13, color: c),
          const SizedBox(width: 5),
          Text(
            _levelTitle(),
            style: TextStyle(
              color: c,
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            boxShadow: [BoxShadow(color: color, blurRadius: 5)],
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(color: Colors.white70, fontSize: 11),
        ),
      ],
    );
  }
}

class _ZoomIconBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _ZoomIconBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
          ),
          child: Icon(icon, size: 15, color: Colors.white),
        ),
      ),
    );
  }
}

class _ZoomPresetChip extends StatelessWidget {
  final String label;
  final bool active;
  final Color color;
  final VoidCallback onTap;

  const _ZoomPresetChip({
    required this.label,
    required this.active,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: active
              ? color.withValues(alpha: 0.22)
              : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active
                ? color.withValues(alpha: 0.85)
                : Colors.white.withValues(alpha: 0.12),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? color : Colors.white70,
            fontSize: 10.0,
            fontWeight: active ? FontWeight.bold : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _LayerToggleChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final Color color;
  final VoidCallback onTap;

  const _LayerToggleChip({
    required this.icon,
    required this.label,
    required this.active,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
        decoration: BoxDecoration(
          color: active
              ? color.withValues(alpha: 0.18)
              : Colors.white.withValues(alpha: 0.03),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active
                ? color.withValues(alpha: 0.72)
                : Colors.white.withValues(alpha: 0.10),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 12.5,
              color: active ? color : Colors.white54,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: active ? Colors.white : Colors.white54,
                fontSize: 9.8,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _HoverKind { infraNode, userPin, satellite }

class _HoveredTarget {
  final _HoverKind kind;
  final String title;
  final String subtitle;
  final String badge;
  final Color color;
  final Offset screenPos;
  final int? nodeIndex;
  final _ResolvedUserPin? userPin;
  final String? satCode;

  const _HoveredTarget({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.color,
    required this.screenPos,
    this.nodeIndex,
    this.userPin,
    this.satCode,
  });
}

class _HoverInspectionTooltip extends StatelessWidget {
  final _HoveredTarget target;

  const _HoverInspectionTooltip({required this.target});

  @override
  Widget build(BuildContext context) {
    final iconData = switch (target.kind) {
      _HoverKind.infraNode => Icons.dns_rounded,
      _HoverKind.userPin => Icons.person_pin_circle_rounded,
      _HoverKind.satellite => Icons.satellite_alt_rounded,
    };
    return Container(
      constraints: const BoxConstraints(maxWidth: 270),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFF041024).withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: target.color.withValues(alpha: 0.85), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: target.color.withValues(alpha: 0.30),
            blurRadius: 18,
            spreadRadius: 1,
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.55),
            blurRadius: 12,
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(iconData, size: 15, color: target.color),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  target.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(
                  color: target.color.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: target.color.withValues(alpha: 0.5)),
                ),
                child: Text(
                  target.badge,
                  style: TextStyle(
                    color: target.color,
                    fontSize: 9.2,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Consolas',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            target.subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 10.2,
              height: 1.35,
            ),
          ),
          if (target.kind != _HoverKind.satellite) ...[
            const SizedBox(height: 4),
            Text(
              'انقر للتوجيه والتقريب التكتيكي 3D ⌖',
              style: TextStyle(
                color: target.color.withValues(alpha: 0.90),
                fontSize: 9.2,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _QuantumMote {
  final double latRad;
  final double lonRad;
  final double shellFactor;
  final double orbitSpeed;
  final double size;
  final double phase;
  final int colorIndex;

  const _QuantumMote({
    required this.latRad,
    required this.lonRad,
    required this.shellFactor,
    required this.orbitSpeed,
    required this.size,
    required this.phase,
    required this.colorIndex,
  });
}

// =============================================================================
// Sweeping Polar Sonar Threat Radar Painter
// =============================================================================

class _SonarRadarPainter extends CustomPainter {
  final double timeSeconds;
  final Color accentColor;
  final List<_ActiveMeteor> meteors;
  final List<_ActiveMessageRelayFlow> relayFlows;

  _SonarRadarPainter({
    required this.timeSeconds,
    required this.accentColor,
    required this.meteors,
    required this.relayFlows,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) / 2 - 2;

    final bgPaint = Paint()
      ..color = const Color(0xFF020B18)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(c, r, bgPaint);

    final gridPaint = Paint()
      ..color = accentColor.withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;

    canvas.drawCircle(c, r, gridPaint);
    canvas.drawCircle(c, r * 0.65, gridPaint);
    canvas.drawCircle(c, r * 0.32, gridPaint);
    canvas.drawLine(Offset(c.dx - r, c.dy), Offset(c.dx + r, c.dy), gridPaint);
    canvas.drawLine(Offset(c.dx, c.dy - r), Offset(c.dx, c.dy + r), gridPaint);

    // Rotating phosphor sweep beam
    final sweepAngle = (timeSeconds * 2.1) % (math.pi * 2);
    final sweepRect = Rect.fromCircle(center: c, radius: r);
    final sweepPaint = Paint()
      ..shader = SweepGradient(
        startAngle: 0.0,
        endAngle: math.pi * 2,
        colors: [
          Colors.transparent,
          accentColor.withValues(alpha: 0.04),
          accentColor.withValues(alpha: 0.42),
        ],
        stops: const [0.0, 0.78, 1.0],
        transform: GradientRotation(sweepAngle),
      ).createShader(sweepRect);
    canvas.drawCircle(c, r, sweepPaint);

    final needleEnd = Offset(
      c.dx + math.cos(sweepAngle) * r,
      c.dy + math.sin(sweepAngle) * r,
    );
    canvas.drawLine(
      c,
      needleEnd,
      Paint()
        ..color = accentColor.withValues(alpha: 0.9)
        ..strokeWidth = 1.3,
    );

    // Plot active 2-hop message relays as moving inner radar blips
    for (final f in relayFlows) {
      if (f.progress > 1.0) continue;
      final a = f.senderLon + f.progress * (f.receiverLon - f.senderLon) * 2.5;
      final dist = (0.25 + 0.55 * math.sin(f.progress * math.pi)) * r;
      final pt = Offset(c.dx + math.cos(a) * dist, c.dy + math.sin(a) * dist);
      canvas.drawCircle(
        pt,
        3.6,
        Paint()..color = f.primaryColor.withValues(alpha: 0.38),
      );
      canvas.drawCircle(pt, 2.1, Paint()..color = f.primaryColor);
    }

    // Plot active incoming attack vectors as outer radar blips
    for (final m in meteors) {
      final dist = (1.0 - m.progress * 0.75) * r * 0.9;
      final pt = Offset(
        c.dx + math.cos(m.spawnAngle) * dist,
        c.dy + math.sin(m.spawnAngle) * dist,
      );
      canvas.drawCircle(
        pt,
        3.6,
        Paint()..color = m.primaryColor.withValues(alpha: 0.35),
      );
      canvas.drawCircle(pt, 2.2, Paint()..color = m.primaryColor);
    }
  }

  @override
  bool shouldRepaint(covariant _SonarRadarPainter oldDelegate) => true;
}

// =============================================================================
// 3D Geometry Models & True Z-Sorted Holographic Globe Painter
// =============================================================================

class _ResolvedUserPin {
  final UserGeoEndpoint endpoint;
  final double latRad;
  final double lonRad;
  final Color color;

  const _ResolvedUserPin({
    required this.endpoint,
    required this.latRad,
    required this.lonRad,
    required this.color,
  });
}

class _ActiveMessageRelayFlow {
  final CyberMeteorEvent event;
  final double senderLat;
  final double senderLon;
  final double dbLat;
  final double dbLon;
  final double receiverLat;
  final double receiverLon;
  final String senderTag;
  final String dbCode;
  final String receiverTag;
  final Color primaryColor;
  final Color tailColor;
  final Color dbColor;
  double progress;
  final double speed;

  _ActiveMessageRelayFlow({
    required this.event,
    required this.senderLat,
    required this.senderLon,
    required this.dbLat,
    required this.dbLon,
    required this.receiverLat,
    required this.receiverLon,
    required this.senderTag,
    required this.dbCode,
    required this.receiverTag,
    required this.primaryColor,
    required this.tailColor,
    required this.dbColor,
    required this.progress,
    required this.speed,
  });
}

class _StarPoint {
  final double nx;
  final double ny;
  final double radius;
  final double twinkleSpeed;
  final double phase;
  final int colorType;
  final double depth;

  const _StarPoint({
    required this.nx,
    required this.ny,
    required this.radius,
    required this.twinkleSpeed,
    required this.phase,
    required this.colorType,
    required this.depth,
  });
}

class _GreatCircleArc {
  final double startLat;
  final double startLon;
  final double endLat;
  final double endLon;
  final double heightFactor;
  final double baseSpeed;
  final double phase;
  final Color color;
  double progress = 0.0;

  _GreatCircleArc({
    required this.startLat,
    required this.startLon,
    required this.endLat,
    required this.endLon,
    required this.heightFactor,
    required this.baseSpeed,
    required this.phase,
    required this.color,
  }) : progress = phase % 1.0;
}

class _ActiveMeteor {
  final CyberMeteorEvent event;
  final double spawnAngle;
  final double curveOffset;
  final double targetRadiusNorm;
  final double targetAngle;
  double progress;
  final double speed;
  final bool interceptedByShield;
  final Color primaryColor;
  final Color tailColor;

  _ActiveMeteor({
    required this.event,
    required this.spawnAngle,
    required this.curveOffset,
    required this.targetRadiusNorm,
    required this.targetAngle,
    required this.progress,
    required this.speed,
    required this.interceptedByShield,
    required this.primaryColor,
    required this.tailColor,
  });
}

class _ImpactRipple {
  final double radiusNorm;
  final double angle;
  double progress;
  final bool isAttack;
  final bool isShieldIntercept;
  final Color color;

  _ImpactRipple({
    required this.radiusNorm,
    required this.angle,
    required this.progress,
    required this.isAttack,
    required this.isShieldIntercept,
    required this.color,
  });
}

class _Vec3 {
  final double x;
  final double y;
  final double z;
  const _Vec3(this.x, this.y, this.z);
}

class _CyberGlobePainter extends CustomPainter {
  final double totalYaw;
  final double pitch;
  final double zoom;
  final double threatBlend;
  final double shieldFlash;
  final double timeSeconds;
  final bool showHexShield;
  final bool showSubmarineCables;
  final bool showDayNight;
  final bool showScannerWave;
  final List<_StarPoint> stars;
  final List<_QuantumMote> quantumMotes;
  final List<_InfraNode> nodes;
  final int? focusedNodeIndex;
  final int? hoveredNodeIndex;
  final List<_ResolvedUserPin> userPins;
  final String? focusedUserUid;
  final String? hoveredUserUid;
  final String? hoveredSatCode;
  final List<_GreatCircleArc> arcs;
  final List<_ActiveMessageRelayFlow> relayFlows;
  final List<_ActiveMeteor> meteors;
  final List<_ImpactRipple> ripples;

  _CyberGlobePainter({
    required this.totalYaw,
    required this.pitch,
    required this.zoom,
    required this.threatBlend,
    required this.shieldFlash,
    required this.timeSeconds,
    required this.showHexShield,
    required this.showSubmarineCables,
    required this.showDayNight,
    required this.showScannerWave,
    required this.stars,
    required this.quantumMotes,
    required this.nodes,
    required this.focusedNodeIndex,
    required this.hoveredNodeIndex,
    required this.userPins,
    required this.focusedUserUid,
    required this.hoveredUserUid,
    required this.hoveredSatCode,
    required this.arcs,
    required this.relayFlows,
    required this.meteors,
    required this.ripples,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);

    final center = Offset(size.width / 2, size.height / 2 + 6);
    final baseDim = math.min(size.width, size.height);
    final globeRadius = baseDim * 0.305 * zoom;
    final showSpaceRings = zoom < 2.35;

    // Anti-overlap label bounding-box registry so labels never collide!
    final drawnLabelRects = <Rect>[];
    void paintLabelAntiOverlap(
      TextPainter tp,
      Offset preferredPos, {
      bool allowNudge = false,
    }) {
      Offset candidate = preferredPos;
      Rect rect = (candidate & tp.size).inflate(3.5);
      if (drawnLabelRects.any((r) => r.overlaps(rect))) {
        if (!allowNudge) return;
        final altAbove = Offset(preferredPos.dx, preferredPos.dy - 17);
        final altBelow = Offset(preferredPos.dx, preferredPos.dy + 20);
        final rectAbove = (altAbove & tp.size).inflate(3.5);
        final rectBelow = (altBelow & tp.size).inflate(3.5);
        if (!drawnLabelRects.any((r) => r.overlaps(rectAbove))) {
          candidate = altAbove;
          rect = rectAbove;
        } else if (!drawnLabelRects.any((r) => r.overlaps(rectBelow))) {
          candidate = altBelow;
          rect = rectBelow;
        } else {
          return;
        }
      }
      drawnLabelRects.add(rect);
      tp.paint(canvas, candidate);
    }

    final primaryColor = Color.lerp(
      const Color(0xFF00D4FF),
      const Color(0xFFFF1744),
      threatBlend,
    )!;
    final brightColor = Color.lerp(
      const Color(0xFF90E0EF),
      const Color(0xFFFF8A80),
      threatBlend,
    )!;
    final coastNeonColor = Color.lerp(
      const Color(0xFF00F5D4),
      const Color(0xFFFF5252),
      threatBlend,
    )!;
    final deepColor = Color.lerp(
      const Color(0xFF0066A2),
      const Color(0xFFB71C1C),
      threatBlend,
    )!;

    final cosP = math.cos(pitch);
    final sinP = math.sin(pitch);

    // Exact 3D camera transform of (lat, lon, radius)
    _Vec3 projectVec3(double lat, double lon, double r) {
      final theta = lon + totalYaw;
      final cosLat = math.cos(lat);
      final sinLat = math.sin(lat);
      final x0 = r * cosLat * math.sin(theta);
      final y0 = r * sinLat;
      final z0 = r * cosLat * math.cos(theta);

      final y = y0 * cosP - z0 * sinP;
      final z = y0 * sinP + z0 * cosP;
      return _Vec3(x0, y, z);
    }

    // Rotate an arbitrary 3D Cartesian vector (ux, uy, uz) by totalYaw & pitch
    _Vec3 rotateCartesian(double ux, double uy, double uz, double r) {
      final cosY = math.cos(totalYaw);
      final sinY = math.sin(totalYaw);
      final x0 = (ux * cosY + uz * sinY) * r;
      final y0 = uy * r;
      final z0 = (-ux * sinY + uz * cosY) * r;

      final y = y0 * cosP - z0 * sinP;
      final z = y0 * sinP + z0 * cosP;
      return _Vec3(x0, y, z);
    }

    Offset toScreen(_Vec3 v) => Offset(center.dx + v.x, center.dy - v.y);

    bool isOccludedBySphere(_Vec3 v) {
      return v.z < 0 && (v.x * v.x + v.y * v.y) < (globeRadius * globeRadius);
    }

    // =========================================================================
    // LAYER 1: Volumetric Galactic Band & Deep-Space Nebula Clouds
    // =========================================================================
    canvas.save();
    canvas.translate(
      center.dx + math.sin(totalYaw * 0.35) * 18.0,
      center.dy - pitch * 14.0,
    );
    canvas.rotate(-0.42);
    final galacticRect = Rect.fromCenter(
      center: Offset.zero,
      width: size.width * 1.45,
      height: baseDim * 0.62,
    );
    canvas.drawRect(
      galacticRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            const Color(0xFF3A0CA3).withValues(alpha: 0.055),
            primaryColor.withValues(alpha: 0.065),
            const Color(0xFF4361EE).withValues(alpha: 0.050),
            Colors.transparent,
          ],
          stops: const [0.0, 0.28, 0.50, 0.72, 1.0],
        ).createShader(galacticRect),
    );
    canvas.restore();

    final nebulaPaint = Paint()
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 54);
    nebulaPaint.color = primaryColor.withValues(alpha: 0.065);
    canvas.drawCircle(
      Offset(
        center.dx - globeRadius * 0.92 + math.sin(totalYaw * 0.4) * 14,
        center.dy - globeRadius * 0.44,
      ),
      globeRadius * 1.22,
      nebulaPaint,
    );
    nebulaPaint.color = const Color(0xFF6930C3).withValues(alpha: 0.055);
    canvas.drawCircle(
      Offset(
        center.dx + globeRadius * 0.96 - math.cos(totalYaw * 0.4) * 14,
        center.dy + globeRadius * 0.42,
      ),
      globeRadius * 1.28,
      nebulaPaint,
    );
    nebulaPaint.color = const Color(0xFF00F5D4).withValues(alpha: 0.032);
    canvas.drawCircle(
      Offset(center.dx, center.dy - globeRadius * 0.85),
      globeRadius * 0.95,
      nebulaPaint,
    );

    // =========================================================================
    // LAYER 2: Multi-Spectral Parallax Starfield + Hero Diffraction Spikes (✦)
    // =========================================================================
    final starPaint = Paint()..style = PaintingStyle.fill;
    final spikePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..strokeCap = StrokeCap.round;

    for (final s in stars) {
      final twinkle =
          0.28 +
          0.72 * (0.5 + 0.5 * math.sin(timeSeconds * s.twinkleSpeed + s.phase));
      Color c = Colors.white;
      if (s.colorType == 1) c = const Color(0xFF80DEEA);
      if (s.colorType == 2) c = const Color(0xFFFFE082);
      if (s.colorType == 3) c = const Color(0xFF90CAF9);
      if (s.colorType == 4) c = const Color(0xFFE0AAFF);

      final rawX = ((s.nx * size.width) + totalYaw * 22.0 * s.depth) % size.width;
      final rawY = ((s.ny * size.height) - pitch * 16.0 * s.depth) % size.height;
      final pt = Offset(
        rawX < 0 ? rawX + size.width : rawX,
        rawY < 0 ? rawY + size.height : rawY,
      );

      if (s.radius >= 1.72) {
        // Soft hero star halo + 4-point astronomical diffraction spikes
        starPaint.color = c.withValues(alpha: twinkle * 0.20);
        canvas.drawCircle(pt, s.radius * 2.8, starPaint);
        final spikeLen = s.radius * (2.6 + twinkle * 1.9);
        spikePaint.color = c.withValues(alpha: twinkle * 0.62);
        canvas.drawLine(
          Offset(pt.dx - spikeLen, pt.dy),
          Offset(pt.dx + spikeLen, pt.dy),
          spikePaint,
        );
        canvas.drawLine(
          Offset(pt.dx, pt.dy - spikeLen),
          Offset(pt.dx, pt.dy + spikeLen),
          spikePaint,
        );
      }

      starPaint.color = c.withValues(alpha: twinkle * 0.78);
      canvas.drawCircle(pt, s.radius, starPaint);
    }

    // Back-space drifting 3D Quantum Cyber Motes (z < 0)
    const motePalette = [
      Color(0xFF00F5D4),
      Color(0xFF00B4FF),
      Color(0xFFB388FF),
      Color(0xFFFFD166),
    ];
    for (final qm in quantumMotes) {
      final dynLon = qm.lonRad + timeSeconds * qm.orbitSpeed;
      final mv = projectVec3(
        qm.latRad,
        dynLon,
        globeRadius * qm.shellFactor,
      );
      if (mv.z < 0 && !isOccludedBySphere(mv)) {
        final pulse = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(timeSeconds * 2.2 + qm.phase));
        final mc = motePalette[qm.colorIndex];
        starPaint.color = mc.withValues(alpha: pulse * 0.36);
        canvas.drawCircle(toScreen(mv), qm.size, starPaint);
      }
    }

    // =========================================================================
    // LAYER 3 & 4: 3D Ecliptic Space Grid, Compass Gimbal & Back Orbital Rings
    // =========================================================================
    if (showSpaceRings) {
      _draw3DEclipticSpaceGrid(
        canvas: canvas,
        center: center,
        globeRadius: globeRadius,
        primaryColor: primaryColor,
        drawFrontHalf: false,
      );

      _drawTacticalCompassGimbal(canvas, center, globeRadius, primaryColor);

      _draw3DOrbitalSystem(
        canvas: canvas,
        center: center,
        globeRadius: globeRadius,
        ringRadius: globeRadius * 1.29,
        inclination: 0.42,
        ascNode: 0.35,
        speedOffset: 0.0,
        satLabel: 'SAT-E2EE',
        satColor: const Color(0xFFB388FF),
        groundNode: nodes[0], // Baghdad HQ
        projectVec3: projectVec3,
        drawFrontHalf: false,
      );
      _draw3DOrbitalSystem(
        canvas: canvas,
        center: center,
        globeRadius: globeRadius,
        ringRadius: globeRadius * 1.41,
        inclination: -0.58,
        ascNode: 1.90,
        speedOffset: 2.3,
        satLabel: 'SAT-SYNC',
        satColor: const Color(0xFFFFC300),
        groundNode: nodes[1], // Firebase Singapore
        projectVec3: projectVec3,
        drawFrontHalf: false,
      );
      _draw3DOrbitalSystem(
        canvas: canvas,
        center: center,
        globeRadius: globeRadius,
        ringRadius: globeRadius * 1.52,
        inclination: 0.85,
        ascNode: 3.80,
        speedOffset: 4.5,
        satLabel: 'SAT-AEGIS',
        satColor: const Color(0xFFFF5C8A),
        groundNode: nodes[2], // Supabase Frankfurt
        projectVec3: projectVec3,
        drawFrontHalf: false,
      );
    }

    // =========================================================================
    // LAYER 5: Multi-Band Atmospheric Rayleigh Scattering Corona
    // =========================================================================
    final haloRadius = globeRadius * 1.38;
    final haloPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          primaryColor.withValues(alpha: 0.38 + shieldFlash * 0.22),
          const Color(0xFF0077B6).withValues(alpha: 0.18 * (1.0 - threatBlend) + 0.04),
          deepColor.withValues(alpha: 0.11),
          Colors.transparent,
        ],
        stops: const [0.60, 0.76, 0.88, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: haloRadius));
    canvas.drawCircle(center, haloRadius, haloPaint);

    if (threatBlend > 0.05) {
      final waveFrac = (timeSeconds * 0.85) % 1.0;
      final waveRadius = globeRadius * (1.02 + waveFrac * 0.55);
      canvas.drawCircle(
        center,
        waveRadius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..color = const Color(
            0xFFFF1744,
          ).withValues(alpha: (1.0 - waveFrac) * 0.60 * threatBlend),
      );
    }

    // =========================================================================
    // LAYER 6: 3D Dark-Sapphire Ocean Sphere Core + Astronomical Sun Vector
    // =========================================================================
    // World-space solar vector slowly progressing so continents transition Day <-> Night
    final sunLon = (28.0 * math.pi / 180.0) - timeSeconds * 0.032;
    const sunLat = 0.32; // ~18.3° North solar declination
    final sunView = projectVec3(sunLat, sunLon, 1.0);
    final sunUnitWorld = _latLonToUnit(sunLat, sunLon);

    final specAlignX = showDayNight
        ? (sunView.x * 0.46).clamp(-0.65, 0.65)
        : -0.34;
    final specAlignY = showDayNight
        ? (-sunView.y * 0.46).clamp(-0.65, 0.65)
        : -0.36;

    final spherePaint = Paint()
      ..shader = RadialGradient(
        center: Alignment(specAlignX, specAlignY),
        radius: 1.12,
        colors: [
          Color.lerp(
            const Color(0xFF114B82),
            const Color(0xFF540D1E),
            threatBlend,
          )!,
          Color.lerp(
            const Color(0xFF061E3E),
            const Color(0xFF26050D),
            threatBlend,
          )!,
          const Color(0xFF01060F),
        ],
        stops: const [0.0, 0.54, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: globeRadius));
    canvas.drawCircle(center, globeRadius, spherePaint);

    // Clip inner planetary surface details cleanly to the sphere disc
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: center, radius: globeRadius)),
    );

    // Ocean specular solar glint when sun illuminates front hemisphere
    if (showDayNight && sunView.z > -0.15) {
      final glintIntensity = ((sunView.z + 0.15) / 1.15).clamp(0.0, 1.0);
      final glintCenter = Offset(
        center.dx + sunView.x * globeRadius * 0.48,
        center.dy - sunView.y * globeRadius * 0.48,
      );
      final glintR = globeRadius * 0.55;
      canvas.drawCircle(
        glintCenter,
        glintR,
        Paint()
          ..shader = RadialGradient(
            colors: [
              brightColor.withValues(alpha: 0.16 * glintIntensity),
              primaryColor.withValues(alpha: 0.05 * glintIntensity),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: glintCenter, radius: glintR)),
      );
    }

    // =========================================================================
    // LAYER 7: Back-Hemisphere Translucent Wireframe & Coastlines (z < 0)
    // =========================================================================
    final backGridPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.55
      ..color = primaryColor.withValues(alpha: 0.055);

    for (int m = 0; m < 12; m++) {
      final lon = m * math.pi / 6;
      Offset? prev;
      for (int s = 0; s <= 28; s++) {
        final lat = -math.pi / 2 + (s / 28) * math.pi;
        final v = projectVec3(lat, lon, globeRadius);
        final pt = toScreen(v);
        if (v.z < 0 && prev != null) {
          canvas.drawLine(prev, pt, backGridPaint);
        }
        prev = v.z < 0 ? pt : null;
      }
    }

    final backCoastPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7
      ..color = coastNeonColor.withValues(alpha: 0.08);

    for (final poly in WorldLandmassData.coastlinePolygons) {
      Offset? prev;
      for (final gp in poly) {
        final v = projectVec3(gp.lat, gp.lon, globeRadius);
        if (v.z < 0) {
          final pt = toScreen(v);
          if (prev != null && (pt - prev).distance < globeRadius * 0.45) {
            canvas.drawLine(prev, pt, backCoastPaint);
          }
          prev = pt;
        } else {
          prev = null;
        }
      }
    }

    // =========================================================================
    // LAYER 8: Front Graticule + Zoom-Adaptive 10° Tactical Sub-Grid
    // =========================================================================
    final frontGridPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75
      ..color = primaryColor.withValues(alpha: 0.15);
    final equatorPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..color = primaryColor.withValues(alpha: 0.32);

    for (int m = 0; m < 12; m++) {
      final lon = m * math.pi / 6;
      Offset? prev;
      for (int s = 0; s <= 32; s++) {
        final lat = -math.pi / 2 + (s / 32) * math.pi;
        final v = projectVec3(lat, lon, globeRadius);
        if (v.z >= 0) {
          final pt = toScreen(v);
          if (prev != null) canvas.drawLine(prev, pt, frontGridPaint);
          prev = pt;
        } else {
          prev = null;
        }
      }
    }

    for (int p = -2; p <= 2; p++) {
      final lat = p * (math.pi / 6.0);
      final paintToUse = p == 0 ? equatorPaint : frontGridPaint;
      Offset? prev;
      for (int s = 0; s <= 44; s++) {
        final lon = (s / 44) * math.pi * 2;
        final v = projectVec3(lat, lon, globeRadius);
        if (v.z >= 0) {
          final pt = toScreen(v);
          if (prev != null) canvas.drawLine(prev, pt, paintToUse);
          prev = pt;
        } else {
          prev = null;
        }
      }
    }

    // Fine 10° precision tactical sub-graticule when zooming in (>= 1.85x)
    if (zoom >= 1.85) {
      final subAlpha = ((zoom - 1.85) / 1.5).clamp(0.0, 1.0) * 0.10;
      final subGridPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.55
        ..color = primaryColor.withValues(alpha: subAlpha);
      for (int m = 0; m < 36; m++) {
        if (m % 3 == 0) continue; // Already drawn by 30° major grid
        final lon = m * (math.pi / 18.0);
        Offset? prev;
        for (int s = 0; s <= 36; s++) {
          final lat = -math.pi / 2 + (s / 36) * math.pi;
          final v = projectVec3(lat, lon, globeRadius);
          if (v.z > globeRadius * 0.15) {
            final pt = toScreen(v);
            if (prev != null) canvas.drawLine(prev, pt, subGridPaint);
            prev = pt;
          } else {
            prev = null;
          }
        }
      }
    }

    // =========================================================================
    // LAYER 8B: International Submarine Fiber-Optic Corridors + Optical Pulses
    // =========================================================================
    if (showSubmarineCables) {
      final cableTrackPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = zoom >= 2.0 ? 1.25 : 0.95
        ..color = const Color(0xFF00B4D8).withValues(alpha: 0.28);
      final cableGlowPaint = Paint()
        ..style = PaintingStyle.fill;

      for (int cIdx = 0; cIdx < WorldLandmassData.submarineCables.length; cIdx++) {
        final cable = WorldLandmassData.submarineCables[cIdx];
        if (cable.isEmpty) continue;
        Offset? prev;
        for (int k = 0; k < cable.length; k++) {
          final gp = cable[k];
          final v = projectVec3(gp.lat, gp.lon, globeRadius);
          if (v.z > 0.01) {
            final pt = toScreen(v);
            if (prev != null && k.isEven && (pt - prev).distance < globeRadius * 0.3) {
              canvas.drawLine(prev, pt, cableTrackPaint);
            }
            prev = pt;
          } else {
            prev = null;
          }
        }

        // Animated bioluminescent optical fiber packets racing along the seabed
        for (int p = 0; p < 2; p++) {
          final rawPos =
              ((timeSeconds * (0.22 + cIdx * 0.04) + p * 0.5 + cIdx * 0.31) % 1.0) *
              (cable.length - 1);
          final idx = rawPos.floor().clamp(0, cable.length - 2);
          final frac = rawPos - idx;
          final a = cable[idx];
          final b = cable[idx + 1];
          final pLat = a.lat + (b.lat - a.lat) * frac;
          final pLon = a.lon + (b.lon - a.lon) * frac;
          final pv = projectVec3(pLat, pLon, globeRadius);
          if (pv.z > 0.02) {
            final scr = toScreen(pv);
            cableGlowPaint.color = const Color(0xFF48CAE4).withValues(alpha: 0.35);
            canvas.drawCircle(scr, 4.2, cableGlowPaint);
            cableGlowPaint.color = const Color(0xFFCAF0F8);
            canvas.drawCircle(scr, 1.7, cableGlowPaint);
          }
        }
      }
    }

    // =========================================================================
    // LAYER 9: Real World Continents (Tinted Fill + Solar Dots + Coastlines)
    // =========================================================================
    final landFillPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = coastNeonColor.withValues(alpha: 0.055);
    final coastGlowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8
      ..color = coastNeonColor.withValues(alpha: 0.22);
    final coastCorePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 1.25
      ..color = coastNeonColor.withValues(alpha: 0.88);

    // Draw subtle continental polygon fill + glowing neon coastlines
    for (final poly in WorldLandmassData.coastlinePolygons) {
      final frontStrokePath = Path();
      final frontFillPath = Path();
      bool penDown = false;
      bool allVisible = true;
      Offset? lastPt;
      for (final gp in poly) {
        final v = projectVec3(gp.lat, gp.lon, globeRadius);
        if (v.z >= -0.02) {
          final pt = toScreen(v);
          if (!penDown ||
              (lastPt != null && (pt - lastPt).distance > globeRadius * 0.35)) {
            frontStrokePath.moveTo(pt.dx, pt.dy);
            if (!penDown) frontFillPath.moveTo(pt.dx, pt.dy);
            penDown = true;
          } else {
            frontStrokePath.lineTo(pt.dx, pt.dy);
            frontFillPath.lineTo(pt.dx, pt.dy);
          }
          lastPt = pt;
        } else {
          allVisible = false;
          penDown = false;
          lastPt = null;
        }
      }
      if (allVisible && poly.length > 4) {
        frontFillPath.close();
        canvas.drawPath(frontFillPath, landFillPaint);
      }
      canvas.drawPath(frontStrokePath, coastGlowPaint);
      canvas.drawPath(frontStrokePath, coastCorePaint);
    }

    // High-resolution Fibonacci landmass dot-matrix modulated by Solar Day/Night
    final dotPaint = Paint()..style = PaintingStyle.fill;
    final dotScale = zoom.clamp(0.85, 1.38);
    for (final dp in WorldLandmassData.landmassDots) {
      final v = projectVec3(dp.lat, dp.lon, globeRadius);
      if (v.z > 0.02) {
        final normZ = (v.z / globeRadius).clamp(0.0, 1.0);
        double solarBoost = 1.0;
        if (showDayNight) {
          final u = _latLonToUnit(dp.lat, dp.lon);
          final sunDot =
              u.x * sunUnitWorld.x + u.y * sunUnitWorld.y + u.z * sunUnitWorld.z;
          solarBoost = (0.48 + 0.65 * sunDot.clamp(-0.4, 1.0)).clamp(0.32, 1.15);
        }
        dotPaint.color = primaryColor.withValues(
          alpha: ((0.16 + normZ * 0.56) * solarBoost).clamp(0.06, 0.92),
        );
        canvas.drawCircle(
          toScreen(v),
          (0.92 + normZ * 0.65) * dotScale,
          dotPaint,
        );
      }
    }

    // =========================================================================
    // LAYER 9B: Sovereign Iraq Tactical Border, Tigris & Euphrates, & Cities
    // =========================================================================
    // 1. Tigris & Euphrates Rivers (نهرا دجلة والفرات)
    final riverPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = zoom >= 2.2 ? 1.55 : 1.05
      ..color = const Color(0xFF38BDF8).withValues(
        alpha: zoom >= 1.6 ? 0.78 : 0.45,
      );
    for (final river in [
      WorldLandmassData.tigrisRiver,
      WorldLandmassData.euphratesRiver,
    ]) {
      final rPath = Path();
      bool pen = false;
      for (final gp in river) {
        final v = projectVec3(gp.lat, gp.lon, globeRadius);
        if (v.z > 0.02) {
          final pt = toScreen(v);
          if (!pen) {
            rPath.moveTo(pt.dx, pt.dy);
            pen = true;
          } else {
            rPath.lineTo(pt.dx, pt.dy);
          }
        } else {
          pen = false;
        }
      }
      canvas.drawPath(rPath, riverPaint);
    }

    // 2. Sovereign Border of the Republic of Iraq (Royal Cyber Gold Highlight)
    final iraqPath = Path();
    bool iraqAllFront = true;
    bool iraqPen = false;
    for (final gp in WorldLandmassData.iraqBorder) {
      final v = projectVec3(gp.lat, gp.lon, globeRadius);
      if (v.z > 0.02) {
        final pt = toScreen(v);
        if (!iraqPen) {
          iraqPath.moveTo(pt.dx, pt.dy);
          iraqPen = true;
        } else {
          iraqPath.lineTo(pt.dx, pt.dy);
        }
      } else {
        iraqAllFront = false;
        iraqPen = false;
      }
    }
    if (iraqAllFront) {
      canvas.drawPath(
        iraqPath,
        Paint()
          ..style = PaintingStyle.fill
          ..color = const Color(0xFFFFD60A).withValues(alpha: 0.08),
      );
    }
    canvas.drawPath(
      iraqPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = zoom >= 2.2 ? 3.2 : 2.2
        ..color = const Color(0xFFFFD60A).withValues(alpha: 0.25),
    );
    canvas.drawPath(
      iraqPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = zoom >= 2.2 ? 1.45 : 1.05
        ..color = const Color(0xFFFFD60A).withValues(alpha: 0.90),
    );

    // 3. Night-Side Golden Metropolitan City Lights + High-Zoom Iraqi Governorates
    final cityPaint = Paint()..style = PaintingStyle.fill;
    for (final city in WorldLandmassData.worldCities) {
      final v = projectVec3(city.lat, city.lon, globeRadius);
      if (v.z <= 0.04) continue;
      final pt = toScreen(v);

      final u = _latLonToUnit(city.lat, city.lon);
      final sunDot =
          u.x * sunUnitWorld.x + u.y * sunUnitWorld.y + u.z * sunUnitWorld.z;
      final nightFactor = showDayNight
          ? ((0.22 - sunDot) / 0.55).clamp(0.0, 1.0)
          : 0.0;

      if (nightFactor > 0.04) {
        final lum = nightFactor * city.intensity;
        cityPaint.color = const Color(0xFFFFB703).withValues(alpha: lum * 0.34);
        canvas.drawCircle(pt, 3.6 * city.intensity, cityPaint);
        cityPaint.color = const Color(0xFFFFEA8A).withValues(alpha: lum * 0.92);
        canvas.drawCircle(pt, 1.35 * city.intensity, cityPaint);
      }

      // Iraqi Governorate High-Resolution LOD Markers & Names when zoomed in
      if (city.isIraqiCity && zoom >= 1.95 && city.nameAr != 'بغداد') {
        cityPaint.color = const Color(0xFFFFD166).withValues(alpha: 0.88);
        canvas.drawCircle(pt, zoom >= 3.0 ? 2.4 : 1.8, cityPaint);
        if (zoom >= 2.55 && v.z > globeRadius * 0.25) {
          final tp = TextPainter(
            text: TextSpan(
              text: city.nameAr,
              style: TextStyle(
                color: const Color(0xFFFFE599).withValues(alpha: 0.92),
                fontSize: zoom >= 3.6 ? 9.4 : 8.4,
                fontWeight: FontWeight.w600,
                shadows: const [Shadow(color: Colors.black, blurRadius: 4)],
              ),
            ),
            textDirection: TextDirection.rtl,
          )..layout();
          paintLabelAntiOverlap(
            tp,
            Offset(pt.dx - tp.width / 2, pt.dy - tp.height - 3),
          );
        }
      }
    }

    // 4. Astronomical Night-Hemisphere Terminator Shading (subtle midnight tint)
    if (showDayNight) {
      final shadowCenter = Offset(
        center.dx - sunView.x * globeRadius * 0.82,
        center.dy + sunView.y * globeRadius * 0.82,
      );
      final shadowR = globeRadius * 1.55;
      canvas.drawCircle(
        center,
        globeRadius,
        Paint()
          ..shader = RadialGradient(
            center: Alignment(
              ((shadowCenter.dx - center.dx) / globeRadius).clamp(-1.4, 1.4),
              ((shadowCenter.dy - center.dy) / globeRadius).clamp(-1.4, 1.4),
            ),
            radius: shadowR / globeRadius,
            colors: [
              const Color(0xFF01040D).withValues(alpha: 0.44),
              const Color(0xFF030B1E).withValues(alpha: 0.18),
              Colors.transparent,
            ],
            stops: const [0.0, 0.52, 0.88],
          ).createShader(Rect.fromCircle(center: center, radius: globeRadius)),
      );
    }

    // 5. Planetary Orbital Latitude Telemetry Scanner Wave
    if (showScannerWave) {
      final scanLat = math.sin(timeSeconds * 0.52) * 1.18;
      final scanGlowPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.2
        ..color = coastNeonColor.withValues(alpha: 0.12);
      final scanCorePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15
        ..color = Colors.white.withValues(alpha: 0.48);

      final scanPath = Path();
      bool sPen = false;
      for (int s = 0; s <= 48; s++) {
        final lon = (s / 48) * math.pi * 2;
        final v = projectVec3(scanLat, lon, globeRadius);
        if (v.z >= 0) {
          final pt = toScreen(v);
          if (!sPen) {
            scanPath.moveTo(pt.dx, pt.dy);
            sPen = true;
          } else {
            scanPath.lineTo(pt.dx, pt.dy);
          }
        } else {
          sPen = false;
        }
      }
      canvas.drawPath(scanPath, scanGlowPaint);
      canvas.drawPath(scanPath, scanCorePaint);
    }

    canvas.restore(); // End sphere clip

    // =========================================================================
    // LAYER 10: Inner Fresnel Atmospheric Rim & 3D Geodesic Aegis Hex-Dome
    // =========================================================================
    final fresnelPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          Colors.transparent,
          primaryColor.withValues(alpha: 0.13),
          brightColor.withValues(alpha: 0.72),
        ],
        stops: const [0.75, 0.93, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: globeRadius));
    canvas.drawCircle(center, globeRadius, fresnelPaint);

    canvas.drawCircle(
      center,
      globeRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.85
        ..color = brightColor.withValues(alpha: 0.88),
    );

    // 3D Geodesic Hex/Triad Energy Lattice Dome (Fresnel Rim-Weighted!)
    final shieldRadius = globeRadius * 1.095;
    if (showHexShield && zoom < 2.85) {
      final shieldBaseCol = Color.lerp(
        const Color(0xFF00E5FF),
        const Color(0xFFFFB703),
        shieldFlash,
      )!;
      final edgePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85 + shieldFlash * 0.9;

      final shimmerPhase = timeSeconds * 1.8;
      for (final edge in WorldLandmassData.shieldGeodesicEdges) {
        final v1 = projectVec3(edge.lat1, edge.lon1 + timeSeconds * 0.03, shieldRadius);
        final v2 = projectVec3(edge.lat2, edge.lon2 + timeSeconds * 0.03, shieldRadius);
        if (v1.z < -0.05 || v2.z < -0.05) continue;

        final midZ = ((v1.z + v2.z) * 0.5 / shieldRadius).clamp(0.0, 1.0);
        // Edge-weighted Fresnel: strongest near curved horizon, subtle in center so map is crystal clear!
        final rimFactor = math.pow(1.0 - midZ, 1.55).toDouble();
        final wave = 0.5 + 0.5 * math.sin(shimmerPhase + edge.lat1 * 3.0 + edge.lon1 * 2.0);
        final alpha = ((0.025 + rimFactor * 0.24) * (0.65 + 0.35 * wave) +
                shieldFlash * 0.45)
            .clamp(0.0, 0.85);

        edgePaint.color = shieldBaseCol.withValues(alpha: alpha);
        canvas.drawLine(toScreen(v1), toScreen(v2), edgePaint);
      }
    }

    // Outer Aegis Shield Horizon Ring
    final shieldAlpha = (0.16 + shieldFlash * 0.65).clamp(0.0, 1.0);
    canvas.drawCircle(
      center,
      shieldRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.05 + shieldFlash * 1.8
        ..color = Color.lerp(
          const Color(0xFF00E5FF),
          const Color(0xFFFFB703),
          shieldFlash,
        )!.withValues(alpha: shieldAlpha),
    );

    // =========================================================================
    // LAYER 11: Strategic Global Infrastructure Nodes & Baghdad HQ Beacon
    // =========================================================================
    for (int i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      final v = projectVec3(node.latRad, node.lonRad, globeRadius);
      if (v.z < 0.05) continue;

      final pt = toScreen(v);
      final isFocused = focusedNodeIndex == i;
      final isHovered = hoveredNodeIndex == i;
      final pulse = 0.5 + 0.5 * math.sin(timeSeconds * 3.8 + i * 1.1);

      // Signature pulsing radar ring per global hub
      final ringR =
          (node.isHub ? 14.5 : ((isFocused || isHovered) ? 12.5 : 8.5)) +
          pulse * 6.0;
      canvas.drawCircle(
        pt,
        ringR,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (node.isHub || isFocused || isHovered) ? 1.55 : 1.0
          ..color = node.color.withValues(
            alpha:
                (1.0 - pulse) *
                ((node.isHub || isFocused || isHovered) ? 0.88 : 0.55),
          ),
      );

      if (isFocused || isHovered) {
        _drawTargetReticle(
          canvas,
          pt,
          isFocused ? 18.0 : 15.5,
          node.color,
        );
      }

      // Holographic vertical spire rising from node into low orbit
      final spireHeight = node.isHub
          ? 1.15
          : ((isFocused || isHovered) ? 1.13 : 1.075);
      final spireTop = toScreen(
        projectVec3(node.latRad, node.lonRad, globeRadius * spireHeight),
      );
      canvas.drawLine(
        pt,
        spireTop,
        Paint()
          ..color = node.color.withValues(
            alpha: (node.isHub || isFocused || isHovered) ? 0.88 : 0.58,
          )
          ..strokeWidth = (node.isHub || isFocused || isHovered) ? 1.6 : 1.1,
      );
      canvas.drawCircle(
        spireTop,
        node.isHub ? 3.0 : 2.2,
        Paint()..color = node.color,
      );

      // Glowing colored node halo + core
      canvas.drawCircle(
        pt,
        node.isHub ? 8.5 : 6.2,
        Paint()
          ..color = node.color.withValues(alpha: 0.55)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      canvas.drawCircle(
        pt,
        node.isHub ? 4.4 : 3.3,
        Paint()..color = node.color,
      );
      canvas.drawCircle(
        pt,
        node.isHub ? 2.1 : 1.5,
        Paint()..color = Colors.white,
      );

      // Sleek color-matched callout pill when in front hemisphere (anti-overlap)
      if (v.z > globeRadius * 0.22) {
        final tp = TextPainter(
          text: TextSpan(
            text: zoom >= 2.2 ? '${node.code} • ${node.titleAr}' : node.code,
            style: TextStyle(
              color: node.color,
              fontSize: node.isHub ? 10.2 : 9.2,
              fontWeight: FontWeight.bold,
              fontFamily: 'Consolas',
              shadows: const [Shadow(color: Colors.black, blurRadius: 5)],
            ),
          ),
          textDirection: TextDirection.rtl,
        )..layout();
        paintLabelAntiOverlap(
          tp,
          Offset(pt.dx + 8, pt.dy - tp.height - 4),
          allowNudge: isFocused || isHovered || node.isHub,
        );
      }
    }

    // =========================================================================
    // LAYER 11B: Live User IP Geolocation Pins on Planet Surface (Zoom-Aware LOD)
    // =========================================================================
    for (int u = 0; u < userPins.length; u++) {
      final up = userPins[u];
      final v = projectVec3(up.latRad, up.lonRad, globeRadius);
      if (v.z < 0.04) continue;

      final pt = toScreen(v);
      final isUserFocused = focusedUserUid == up.endpoint.uid;
      final isUserHovered = hoveredUserUid == up.endpoint.uid;
      final pulse = 0.5 + 0.5 * math.sin(timeSeconds * 4.2 + u * 1.7);

      if (up.endpoint.isOnline || isUserFocused || isUserHovered) {
        canvas.drawCircle(
          pt,
          ((isUserFocused || isUserHovered) ? 12.0 : 7.5) + pulse * 5.0,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (isUserFocused || isUserHovered) ? 1.6 : 1.0
            ..color = up.color.withValues(alpha: (1.0 - pulse) * 0.75),
        );
      }

      if (isUserFocused || isUserHovered) {
        _drawTargetReticle(
          canvas,
          pt,
          isUserFocused ? 16.5 : 14.0,
          up.color,
        );
      }

      // Vertical micro-beacon + Diamond marker for User IP Endpoint
      if (up.endpoint.isOnline) {
        final topPin = toScreen(
          projectVec3(up.latRad, up.lonRad, globeRadius * 1.045),
        );
        canvas.drawLine(
          pt,
          topPin,
          Paint()
            ..color = up.color.withValues(alpha: 0.55)
            ..strokeWidth = 1.0,
        );
      }

      final dSize = zoom >= 2.0 ? 5.8 : 4.7;
      final diamond = Path()
        ..moveTo(pt.dx, pt.dy - dSize)
        ..lineTo(pt.dx + dSize, pt.dy)
        ..lineTo(pt.dx, pt.dy + dSize)
        ..lineTo(pt.dx - dSize, pt.dy)
        ..close();
      canvas.drawPath(
        diamond,
        Paint()..color = up.color.withValues(alpha: 0.95),
      );
      canvas.drawCircle(pt, 1.7, Paint()..color = Colors.white);

      // Show clean user labels when zoomed in (>=1.35x) or focused/hovered
      if (v.z > globeRadius * 0.20 &&
          (zoom >= 1.35 || isUserFocused || isUserHovered)) {
        final shortName = up.endpoint.displayName.length > 14
            ? up.endpoint.displayName.substring(0, 14)
            : up.endpoint.displayName;
        final labelText = zoom >= 2.4
            ? '$shortName • ${up.endpoint.city} (${up.endpoint.ip})'
            : '$shortName • ${up.endpoint.city}';
        final tp = TextPainter(
          text: TextSpan(
            text: labelText,
            style: TextStyle(
              color: up.color,
              fontSize: zoom >= 2.4 ? 9.8 : 8.8,
              fontWeight: FontWeight.w700,
              shadows: const [Shadow(color: Colors.black, blurRadius: 5)],
            ),
          ),
          textDirection: TextDirection.rtl,
        )..layout();
        paintLabelAntiOverlap(
          tp,
          Offset(pt.dx - tp.width / 2, pt.dy + 7),
          allowNudge: isUserFocused || isUserHovered,
        );
      }
    }

    // =========================================================================
    // LAYER 12: Subtle Infrastructure Heartbeat Links
    // =========================================================================
    final bgArcElevScale = 1.0 / zoom.clamp(1.0, 2.8);
    final linkPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;

    for (final arc in arcs) {
      final v1 = _latLonToUnit(arc.startLat, arc.startLon);
      final v2 = _latLonToUnit(arc.endLat, arc.endLon);
      final dot = (v1.x * v2.x + v1.y * v2.y + v1.z * v2.z).clamp(-1.0, 1.0);
      final omega = math.acos(dot);
      final sinOmega = math.sin(omega);
      if (sinOmega.abs() < 1e-5) continue;

      const segments = 32;
      Offset? prevScreen;
      for (int s = 0; s <= segments; s++) {
        final t = s / segments;
        final w1 = math.sin((1.0 - t) * omega) / sinOmega;
        final w2 = math.sin(t * omega) / sinOmega;
        final ux = v1.x * w1 + v2.x * w2;
        final uy = v1.y * w1 + v2.y * w2;
        final uz = v1.z * w1 + v2.z * w2;

        final elevR =
            globeRadius *
            (1.0 + arc.heightFactor * bgArcElevScale * math.sin(t * math.pi));
        final p3 = rotateCartesian(ux, uy, uz, elevR);
        if (!isOccludedBySphere(p3)) {
          final scr = toScreen(p3);
          if (prevScreen != null && s.isEven) {
            linkPaint.color = arc.color.withValues(
              alpha: 0.08 + 0.14 * math.sin(t * math.pi),
            );
            canvas.drawLine(prevScreen, scr, linkPaint);
          }
          prevScreen = scr;
        } else {
          prevScreen = null;
        }
      }

      // Dual counter-phase heartbeat micro-pulses along infrastructure link
      for (int b = 0; b < 2; b++) {
        final headT = (arc.progress + b * 0.5) % 1.0;
        final w1 = math.sin((1.0 - headT) * omega) / sinOmega;
        final w2 = math.sin(headT * omega) / sinOmega;
        final elevR =
            globeRadius *
            (1.0 + arc.heightFactor * bgArcElevScale * math.sin(headT * math.pi));
        final p3 = rotateCartesian(
          v1.x * w1 + v2.x * w2,
          v1.y * w1 + v2.y * w2,
          v1.z * w1 + v2.z * w2,
          elevR,
        );
        if (!isOccludedBySphere(p3)) {
          canvas.drawCircle(
            toScreen(p3),
            b == 0 ? 1.6 : 1.2,
            Paint()..color = arc.color.withValues(alpha: b == 0 ? 0.65 : 0.40),
          );
        }
      }
    }

    // =========================================================================
    // LAYER 12B: 2-Hop Live Message Relay (Sender IP ──► DB ──► Receiver IP)
    // =========================================================================
    void drawUplinkPillar(double lat, double lon, Color col, double alpha) {
      if (alpha <= 0.02) return;
      final baseV = projectVec3(lat, lon, globeRadius);
      if (baseV.z <= 0) return;
      final topV = projectVec3(lat, lon, globeRadius * (1.13 / zoom.clamp(1.0, 2.2)));
      final pBase = toScreen(baseV);
      final pTop = toScreen(topV);
      canvas.drawLine(
        pBase,
        pTop,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [
              col.withValues(alpha: alpha * 0.85),
              col.withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromPoints(pBase, pTop).inflate(4))
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round,
      );
    }

    void drawSlerpGuideTrack(
      double latA,
      double lonA,
      double latB,
      double lonB,
      double heightFac,
      Color col,
      double alpha, {
      bool dashed = false,
    }) {
      if (alpha <= 0.01) return;
      final u1 = _latLonToUnit(latA, lonA);
      final u2 = _latLonToUnit(latB, lonB);
      final dot = (u1.x * u2.x + u1.y * u2.y + u1.z * u2.z).clamp(-1.0, 1.0);
      final omega = math.acos(dot);
      final sinOmega = math.sin(omega);
      if (sinOmega.abs() < 1e-5) return;

      const steps = 36;
      Offset? prev;
      final trkPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = dashed ? 1.2 : 1.85
        ..color = col.withValues(alpha: alpha);

      for (int s = 0; s <= steps; s++) {
        final t = s / steps;
        final w1 = math.sin((1.0 - t) * omega) / sinOmega;
        final w2 = math.sin(t * omega) / sinOmega;
        final elevR = globeRadius * (1.0 + heightFac * math.sin(t * math.pi));
        final p3 = rotateCartesian(
          u1.x * w1 + u2.x * w2,
          u1.y * w1 + u2.y * w2,
          u1.z * w1 + u2.z * w2,
          elevR,
        );
        if (!isOccludedBySphere(p3)) {
          final scr = toScreen(p3);
          if (prev != null && (!dashed || s.isEven)) {
            canvas.drawLine(prev, scr, trkPaint);
          }
          prev = scr;
        } else {
          prev = null;
        }
      }
    }

    Offset? drawPacketAlongSlerp(
      double latA,
      double lonA,
      double latB,
      double lonB,
      double heightFac,
      double rawT,
      Color coreCol,
      Color tailCol,
    ) {
      final u1 = _latLonToUnit(latA, lonA);
      final u2 = _latLonToUnit(latB, lonB);
      final dot = (u1.x * u2.x + u1.y * u2.y + u1.z * u2.z).clamp(-1.0, 1.0);
      final omega = math.acos(dot);
      final sinOmega = math.sin(omega);
      if (sinOmega.abs() < 1e-5) return null;

      final tClamped = rawT.clamp(0.0, 1.0);
      final headT = tClamped < 0.5
          ? 2 * tClamped * tClamped
          : 1 - math.pow(-2 * tClamped + 2, 2) / 2;

      Offset? headScreen;
      Offset? prevTailPt;
      for (int seg = 0; seg <= 12; seg++) {
        final tailFrac = seg / 12.0;
        final segT = (headT - tailFrac * 0.18).clamp(0.0, 1.0);
        final w1 = math.sin((1.0 - segT) * omega) / sinOmega;
        final w2 = math.sin(segT * omega) / sinOmega;
        final elevR =
            globeRadius * (1.0 + heightFac * math.sin(segT * math.pi));
        final p3 = rotateCartesian(
          u1.x * w1 + u2.x * w2,
          u1.y * w1 + u2.y * w2,
          u1.z * w1 + u2.z * w2,
          elevR,
        );
        if (isOccludedBySphere(p3)) break;
        final pt = toScreen(p3);

        if (seg == 0) {
          headScreen = pt;
          // Glowing Hexagonal Encrypted Ciphertext Capsule
          canvas.drawCircle(
            pt,
            9.0,
            Paint()
              ..color = coreCol.withValues(alpha: 0.65)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
          );
          final hex = Path();
          for (int k = 0; k <= 6; k++) {
            final ha = k * math.pi / 3 + timeSeconds * 3.0;
            final hx = pt.dx + math.cos(ha) * 5.2;
            final hy = pt.dy + math.sin(ha) * 5.2;
            if (k == 0) {
              hex.moveTo(hx, hy);
            } else {
              hex.lineTo(hx, hy);
            }
          }
          canvas.drawPath(
            hex,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.3
              ..color = Colors.white.withValues(alpha: 0.85),
          );
          canvas.drawCircle(pt, 3.6, Paint()..color = coreCol);
          canvas.drawCircle(pt, 1.8, Paint()..color = Colors.white);
        } else if (prevTailPt != null) {
          final inv = 1.0 - tailFrac;
          final c = Color.lerp(coreCol, tailCol, tailFrac)!;
          canvas.drawLine(
            prevTailPt,
            pt,
            Paint()
              ..color = c.withValues(alpha: inv * 0.94)
              ..strokeWidth = 3.4 * inv
              ..strokeCap = StrokeCap.round,
          );
        }
        prevTailPt = pt;
      }
      return headScreen;
    }

    final relayHeight = 0.25 / zoom.clamp(1.0, 3.0);
    for (final flow in relayFlows) {
      final fade = flow.progress <= 1.0
          ? 1.0
          : (1.0 - (flow.progress - 1.0) / 0.24).clamp(0.0, 1.0);

      // Vertical holographic uplink/downlink light pillars
      if (flow.progress <= 0.55) {
        drawUplinkPillar(flow.senderLat, flow.senderLon, flow.primaryColor, fade);
      }
      if (flow.progress >= 0.35 && flow.progress <= 0.72) {
        drawUplinkPillar(flow.dbLat, flow.dbLon, flow.dbColor, fade);
      }
      if (flow.progress >= 0.52) {
        drawUplinkPillar(
          flow.receiverLat,
          flow.receiverLon,
          const Color(0xFF00FFA3),
          fade,
        );
      }

      // 1. Subtle direct surface chord showing the pair of conversing users
      drawSlerpGuideTrack(
        flow.senderLat,
        flow.senderLon,
        flow.receiverLat,
        flow.receiverLon,
        0.025 / zoom.clamp(1.0, 3.0),
        Colors.white,
        0.26 * fade,
        dashed: true,
      );

      // 2. Drawn Track Hop 1 (Sender IP ──► Database Server)
      drawSlerpGuideTrack(
        flow.senderLat,
        flow.senderLon,
        flow.dbLat,
        flow.dbLon,
        relayHeight,
        flow.primaryColor,
        (flow.progress <= 0.50 ? 0.68 : 0.32) * fade,
      );

      // 3. Drawn Track Hop 2 (Database Server ──► Receiver IP)
      drawSlerpGuideTrack(
        flow.dbLat,
        flow.dbLon,
        flow.receiverLat,
        flow.receiverLon,
        relayHeight,
        flow.primaryColor,
        (flow.progress >= 0.48 ? 0.72 : 0.28) * fade,
        dashed: flow.progress < 0.48,
      );

      // 4. Hop 1 Packet Animation (0.00 -> 0.48): Sender IP -> Database
      if (flow.progress <= 0.48) {
        final hop1T = (flow.progress / 0.48).clamp(0.0, 1.0);
        final headPt = drawPacketAlongSlerp(
          flow.senderLat,
          flow.senderLon,
          flow.dbLat,
          flow.dbLon,
          relayHeight,
          hop1T,
          flow.primaryColor,
          flow.tailColor,
        );

        if (headPt != null && hop1T > 0.16 && hop1T < 0.86) {
          final capTp = TextPainter(
            text: TextSpan(
              text: '🔒 AES-256-GCM',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.90),
                fontSize: 8.2,
                fontWeight: FontWeight.bold,
                fontFamily: 'Consolas',
                shadows: const [Shadow(color: Colors.black, blurRadius: 4)],
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          paintLabelAntiOverlap(
            capTp,
            Offset(headPt.dx + 8, headPt.dy - capTp.height - 4),
          );
        }

        final sv = projectVec3(flow.senderLat, flow.senderLon, globeRadius);
        if (sv.z > 0) {
          final sPt = toScreen(sv);
          canvas.drawCircle(
            sPt,
            5.0 + hop1T * 14.0,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.6
              ..color = flow.primaryColor.withValues(alpha: (1.0 - hop1T) * 0.9),
          );
          final tp = TextPainter(
            text: TextSpan(
              text: '📤 ${flow.senderTag}',
              style: TextStyle(
                color: flow.primaryColor,
                fontSize: 9.8,
                fontWeight: FontWeight.bold,
                shadows: const [Shadow(color: Colors.black, blurRadius: 5)],
              ),
            ),
            textDirection: TextDirection.rtl,
          )..layout();
          paintLabelAntiOverlap(
            tp,
            Offset(sPt.dx - tp.width / 2, sPt.dy - 24),
            allowNudge: true,
          );
        }
      }

      // 5. Database Relay Processing Flash (0.42 -> 0.58)
      if (flow.progress >= 0.42 && flow.progress <= 0.58) {
        final dbFrac = ((flow.progress - 0.42) / 0.16).clamp(0.0, 1.0);
        final dbv = projectVec3(flow.dbLat, flow.dbLon, globeRadius);
        if (dbv.z > -0.1) {
          final dbPt = toScreen(dbv);
          canvas.drawCircle(
            dbPt,
            6.0 + dbFrac * 24.0,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.3
              ..color = flow.dbColor.withValues(alpha: (1.0 - dbFrac) * 0.95),
          );
        }
      }

      // 6. Hop 2 Packet Animation (0.50 -> 1.00): Database -> Receiver IP
      if (flow.progress >= 0.50 && flow.progress <= 1.00) {
        final hop2T = ((flow.progress - 0.50) / 0.50).clamp(0.0, 1.0);
        drawPacketAlongSlerp(
          flow.dbLat,
          flow.dbLon,
          flow.receiverLat,
          flow.receiverLon,
          relayHeight,
          hop2T,
          flow.primaryColor,
          flow.tailColor,
        );
      }

      // 7. Arrival Delivery Ring at Receiver's IP Location (0.94 -> 1.24)
      if (flow.progress >= 0.94) {
        final arrFrac = ((flow.progress - 0.94) / 0.30).clamp(0.0, 1.0);
        final rv = projectVec3(flow.receiverLat, flow.receiverLon, globeRadius);
        if (rv.z > 0) {
          final rPt = toScreen(rv);
          canvas.drawCircle(
            rPt,
            4.0 + arrFrac * 22.0,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.0
              ..color = const Color(
                0xFF00FFA3,
              ).withValues(alpha: (1.0 - arrFrac) * 0.95),
          );
          final tp = TextPainter(
            text: TextSpan(
              text: '📥 ${flow.receiverTag} ✓',
              style: TextStyle(
                color: const Color(0xFF00FFA3).withValues(alpha: 1.0 - arrFrac * 0.5),
                fontSize: 9.8,
                fontWeight: FontWeight.bold,
                shadows: const [Shadow(color: Colors.black, blurRadius: 5)],
              ),
            ),
            textDirection: TextDirection.rtl,
          )..layout();
          paintLabelAntiOverlap(
            tp,
            Offset(rPt.dx - tp.width / 2, rPt.dy - 24),
            allowNudge: true,
          );
        }
      }
    }

    // =========================================================================
    // LAYER 13: FRONT Ecliptic Space Grid, Quantum Motes & 3D Cyber Satellites
    // =========================================================================
    if (showSpaceRings) {
      _draw3DEclipticSpaceGrid(
        canvas: canvas,
        center: center,
        globeRadius: globeRadius,
        primaryColor: primaryColor,
        drawFrontHalf: true,
      );

      _draw3DOrbitalSystem(
        canvas: canvas,
        center: center,
        globeRadius: globeRadius,
        ringRadius: globeRadius * 1.29,
        inclination: 0.42,
        ascNode: 0.35,
        speedOffset: 0.0,
        satLabel: 'SAT-E2EE',
        satColor: const Color(0xFFB388FF),
        groundNode: nodes[0], // Baghdad HQ
        projectVec3: projectVec3,
        drawFrontHalf: true,
      );
      _draw3DOrbitalSystem(
        canvas: canvas,
        center: center,
        globeRadius: globeRadius,
        ringRadius: globeRadius * 1.41,
        inclination: -0.58,
        ascNode: 1.90,
        speedOffset: 2.3,
        satLabel: 'SAT-SYNC',
        satColor: const Color(0xFFFFC300),
        groundNode: nodes[1], // Firebase Singapore
        projectVec3: projectVec3,
        drawFrontHalf: true,
      );
      _draw3DOrbitalSystem(
        canvas: canvas,
        center: center,
        globeRadius: globeRadius,
        ringRadius: globeRadius * 1.52,
        inclination: 0.85,
        ascNode: 3.80,
        speedOffset: 4.5,
        satLabel: 'SAT-AEGIS',
        satColor: const Color(0xFFFF5C8A),
        groundNode: nodes[2], // Supabase Frankfurt
        projectVec3: projectVec3,
        drawFrontHalf: true,
      );
    }

    // Front-space drifting 3D Quantum Cyber Motes (z >= 0)
    for (final qm in quantumMotes) {
      final dynLon = qm.lonRad + timeSeconds * qm.orbitSpeed;
      final mv = projectVec3(
        qm.latRad,
        dynLon,
        globeRadius * qm.shellFactor,
      );
      if (mv.z >= 0) {
        final pulse =
            0.35 + 0.65 * (0.5 + 0.5 * math.sin(timeSeconds * 2.2 + qm.phase));
        final mc = motePalette[qm.colorIndex];
        final scr = toScreen(mv);
        starPaint.color = mc.withValues(alpha: pulse * 0.22);
        canvas.drawCircle(scr, qm.size * 2.3, starPaint);
        starPaint.color = mc.withValues(alpha: pulse * 0.72);
        canvas.drawCircle(scr, qm.size, starPaint);
      }
    }

    // =========================================================================
    // LAYER 14: Shield Interceptions, Impact Ripples & Incoming Meteors
    // =========================================================================
    for (final rp in ripples) {
      final impactPos = Offset(
        center.dx + math.cos(rp.angle) * (globeRadius * rp.radiusNorm),
        center.dy + math.sin(rp.angle) * (globeRadius * rp.radiusNorm),
      );
      final rippleColor = rp.color;

      final maxR = rp.isShieldIntercept ? 32.0 : (rp.isAttack ? 26.0 : 15.0);
      final currR = 3.0 + rp.progress * maxR;
      final alpha = (1.0 - rp.progress).clamp(0.0, 1.0);

      if (rp.isShieldIntercept) {
        final hexPath = Path();
        for (int k = 0; k <= 6; k++) {
          final ha = (k * math.pi / 3) + rp.progress * 0.8;
          final hx = impactPos.dx + math.cos(ha) * currR;
          final hy = impactPos.dy + math.sin(ha) * currR;
          if (k == 0) {
            hexPath.moveTo(hx, hy);
          } else {
            hexPath.lineTo(hx, hy);
          }
        }
        canvas.drawPath(
          hexPath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2
            ..color = rippleColor.withValues(alpha: alpha * 0.95),
        );
      } else {
        canvas.drawCircle(
          impactPos,
          currR,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = rp.isAttack ? 2.2 : 1.5
            ..color = rippleColor.withValues(alpha: alpha * 0.88),
        );
      }
    }

    final maxSpawnDist = math.max(size.width, size.height) * 0.62;
    Offset meteorPositionAt(_ActiveMeteor m, double t) {
      final clampedT = t.clamp(0.0, 1.0);
      final eased = clampedT * clampedT * (0.4 + 0.6 * clampedT);
      final startPt = Offset(
        center.dx + math.cos(m.spawnAngle) * maxSpawnDist,
        center.dy + math.sin(m.spawnAngle) * maxSpawnDist,
      );
      final endPt = Offset(
        center.dx +
            math.cos(m.targetAngle) * (globeRadius * m.targetRadiusNorm),
        center.dy +
            math.sin(m.targetAngle) * (globeRadius * m.targetRadiusNorm),
      );
      final midAngle = m.spawnAngle + m.curveOffset;
      final controlPt = Offset(
        center.dx + math.cos(midAngle) * (maxSpawnDist * 0.48),
        center.dy + math.sin(midAngle) * (maxSpawnDist * 0.48),
      );

      final u = 1.0 - eased;
      return Offset(
        u * u * startPt.dx +
            2 * u * eased * controlPt.dx +
            eased * eased * endPt.dx,
        u * u * startPt.dy +
            2 * u * eased * controlPt.dy +
            eased * eased * endPt.dy,
      );
    }

    for (final m in meteors) {
      final isAttack = m.event.type == MeteorType.securityAttack;
      final coreColor = m.primaryColor;
      final headRadius = isAttack ? 3.2 : 2.5;

      Offset prevPt = meteorPositionAt(m, m.progress);
      for (int seg = 1; seg <= 14; seg++) {
        final tailFrac = seg / 14;
        final tailT = (m.progress - tailFrac * 0.16).clamp(0.0, 1.0);
        final nextPt = meteorPositionAt(m, tailT);
        final frac = 1.0 - tailFrac;
        final segColor = Color.lerp(coreColor, m.tailColor, tailFrac)!;
        canvas.drawLine(
          prevPt,
          nextPt,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = headRadius * 1.8 * frac
            ..color = segColor.withValues(alpha: frac * 0.88),
        );
        prevPt = nextPt;
      }

      final headPt = meteorPositionAt(m, m.progress);
      canvas.drawCircle(
        headPt,
        headRadius * 2.8,
        Paint()
          ..color = coreColor.withValues(alpha: 0.62)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      canvas.drawCircle(
        headPt,
        headRadius * 1.35,
        Paint()..color = coreColor,
      );
      canvas.drawCircle(headPt, headRadius * 0.65, Paint()..color = Colors.white);
    }

    canvas.restore();
  }

  _Vec3 _latLonToUnit(double lat, double lon) {
    final cl = math.cos(lat);
    return _Vec3(cl * math.sin(lon), math.sin(lat), cl * math.cos(lon));
  }

  /// Draws a rotating sci-fi target lock reticle `[ ⌖ ]` around a hovered/focused 3D point.
  void _drawTargetReticle(
    Canvas canvas,
    Offset pt,
    double radius,
    Color color,
  ) {
    final rot = timeSeconds * 1.65;
    final bracketPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: 0.92);

    final rect = Rect.fromCircle(center: pt, radius: radius);
    for (int q = 0; q < 4; q++) {
      canvas.drawArc(
        rect,
        rot + q * (math.pi / 2) - 0.22,
        0.44,
        false,
        bracketPaint,
      );
    }

    // Subtle crosshair ticks
    final tickPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = Colors.white.withValues(alpha: 0.65);
    for (int q = 0; q < 4; q++) {
      final a = q * (math.pi / 2);
      canvas.drawLine(
        Offset(pt.dx + math.cos(a) * (radius + 2), pt.dy + math.sin(a) * (radius + 2)),
        Offset(pt.dx + math.cos(a) * (radius + 5.5), pt.dy + math.sin(a) * (radius + 5.5)),
        tickPaint,
      );
    }
  }

  /// Draws true 3D depth-sorted ecliptic cyberspace horizon grid plane around Planet Earth.
  void _draw3DEclipticSpaceGrid({
    required Canvas canvas,
    required Offset center,
    required double globeRadius,
    required Color primaryColor,
    required bool drawFrontHalf,
  }) {
    final cosP = math.cos(pitch);
    final sinP = math.sin(pitch);
    final gridAlpha = drawFrontHalf ? 0.11 : 0.055;
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75
      ..color = primaryColor.withValues(alpha: gridAlpha);

    for (final rMul in const [1.22, 1.44, 1.66]) {
      final rad = globeRadius * rMul;
      const steps = 72;
      Offset? prev;
      for (int i = 0; i <= steps; i++) {
        final a = (i / steps) * math.pi * 2 + totalYaw * 0.3;
        final x = rad * math.sin(a);
        final z0 = rad * math.cos(a);
        final y = -z0 * sinP;
        final z = z0 * cosP;
        final isFront = z >= 0;
        if (isFront == drawFrontHalf) {
          final occluded =
              z < 0 && (x * x + y * y) < (globeRadius * globeRadius);
          if (!occluded) {
            final pt = Offset(center.dx + x, center.dy - y);
            if (prev != null && (rMul != 1.44 || i.isEven)) {
              canvas.drawLine(prev, pt, ringPaint);
            }
            prev = pt;
          } else {
            prev = null;
          }
        } else {
          prev = null;
        }
      }
    }

    // 12 radial cyberspace azimuth spokes along the ecliptic plane
    final spokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.65
      ..color = primaryColor.withValues(alpha: drawFrontHalf ? 0.09 : 0.045);
    for (int k = 0; k < 12; k++) {
      final a = k * (math.pi / 6) + totalYaw * 0.3;
      final sinA = math.sin(a);
      final cosA = math.cos(a);
      final zTest = cosA * cosP;
      if ((zTest >= 0) != drawFrontHalf) continue;

      final rStart = globeRadius * 1.16;
      final rEnd = globeRadius * 1.66;
      final x1 = rStart * sinA;
      final y1 = -(rStart * cosA) * sinP;
      final z1 = (rStart * cosA) * cosP;
      if (z1 < 0 && (x1 * x1 + y1 * y1) < (globeRadius * globeRadius)) continue;

      final x2 = rEnd * sinA;
      final y2 = -(rEnd * cosA) * sinP;
      canvas.drawLine(
        Offset(center.dx + x1, center.dy - y1),
        Offset(center.dx + x2, center.dy - y2),
        spokePaint,
      );
    }
  }

  /// Draws precision sci-fi azimuth dial, cardinal telemetry degrees & framing brackets.
  void _drawTacticalCompassGimbal(
    Canvas canvas,
    Offset center,
    double globeRadius,
    Color primaryColor,
  ) {
    final outerR = globeRadius * 1.58;
    final innerTickR = globeRadius * 1.53;

    canvas.drawCircle(
      center,
      outerR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..color = primaryColor.withValues(alpha: 0.17),
    );

    // 72 rotating precision azimuth ticks
    final majorTickPaint = Paint()
      ..color = primaryColor.withValues(alpha: 0.40)
      ..strokeWidth = 1.3;
    final minorTickPaint = Paint()
      ..color = primaryColor.withValues(alpha: 0.14)
      ..strokeWidth = 0.7;

    for (int i = 0; i < 72; i++) {
      final isMajor = i % 6 == 0;
      final a = (i * math.pi / 36) + totalYaw * 0.25;
      final r1 = isMajor ? innerTickR - 4.5 : innerTickR;
      final p1 = Offset(
        center.dx + math.cos(a) * r1,
        center.dy + math.sin(a) * r1,
      );
      final p2 = Offset(
        center.dx + math.cos(a) * outerR,
        center.dy + math.sin(a) * outerR,
      );
      canvas.drawLine(p1, p2, isMajor ? majorTickPaint : minorTickPaint);
    }

    // 4 Cardinal Azimuth Degree Readouts (000° N, 090° E, 180° S, 270° W)
    const cardinals = ['090° E', '180° S', '270° W', '000° N'];
    for (int c = 0; c < 4; c++) {
      final a = c * (math.pi / 2) + totalYaw * 0.25;
      final labelR = outerR + 13.0;
      final lx = center.dx + math.cos(a) * labelR;
      final ly = center.dy + math.sin(a) * labelR;
      final tp = TextPainter(
        text: TextSpan(
          text: cardinals[c],
          style: TextStyle(
            color: primaryColor.withValues(alpha: 0.46),
            fontSize: 8.0,
            fontWeight: FontWeight.bold,
            fontFamily: 'Consolas',
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(lx - tp.width / 2, ly - tp.height / 2));
    }

    // 4 tactical corner framing arcs
    final bracketPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..color = primaryColor.withValues(alpha: 0.44);
    final bracketRect = Rect.fromCircle(center: center, radius: outerR + 6);
    for (int q = 0; q < 4; q++) {
      canvas.drawArc(
        bracketRect,
        q * (math.pi / 2) - 0.18 + pitch * 0.2,
        0.36,
        false,
        bracketPaint,
      );
    }
  }

  /// Draws true 3D depth-sorted orbital ring + plasma wake + vector satellite + live laser downlink.
  void _draw3DOrbitalSystem({
    required Canvas canvas,
    required Offset center,
    required double globeRadius,
    required double ringRadius,
    required double inclination,
    required double ascNode,
    required double speedOffset,
    required String satLabel,
    required Color satColor,
    required _InfraNode groundNode,
    required _Vec3 Function(double lat, double lon, double r) projectVec3,
    required bool drawFrontHalf,
  }) {
    final cosInc = math.cos(inclination);
    final sinInc = math.sin(inclination);
    final cosNode = math.cos(ascNode + totalYaw * 0.18);
    final sinNode = math.sin(ascNode + totalYaw * 0.18);
    final cosP = math.cos(pitch);
    final sinP = math.sin(pitch);

    _Vec3 orbitPoint(double angle) {
      final xo = ringRadius * math.cos(angle);
      final yo = ringRadius * math.sin(angle) * sinInc;
      final zo = ringRadius * math.sin(angle) * cosInc;

      final x1 = xo * cosNode + zo * sinNode;
      final y1 = yo;
      final z1 = -xo * sinNode + zo * cosNode;

      final y = y1 * cosP - z1 * sinP;
      final z = y1 * sinP + z1 * cosP;
      return _Vec3(x1, y, z);
    }

    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = drawFrontHalf ? 1.2 : 0.85
      ..color = satColor.withValues(alpha: drawFrontHalf ? 0.34 : 0.12);

    const steps = 84;
    Offset? prev;
    for (int i = 0; i <= steps; i++) {
      final a = (i / steps) * math.pi * 2;
      final v = orbitPoint(a);
      final isFront = v.z >= 0;
      if (isFront == drawFrontHalf) {
        final hiddenByDisc =
            v.z < 0 && (v.x * v.x + v.y * v.y) < (globeRadius * globeRadius);
        if (!hiddenByDisc) {
          final pt = Offset(center.dx + v.x, center.dy - v.y);
          if (prev != null) canvas.drawLine(prev, pt, ringPaint);
          prev = pt;
        } else {
          prev = null;
        }
      } else {
        prev = null;
      }
    }

    final satAngle = (timeSeconds * 0.42 + speedOffset) % (math.pi * 2);

    // Graduated Orbital Plasma Wake Trail behind the satellite
    Offset? wakePrev;
    for (int w = 0; w <= 16; w++) {
      final wFrac = w / 16.0;
      final wa = satAngle - wFrac * 0.48;
      final wv = orbitPoint(wa);
      if ((wv.z >= 0) != drawFrontHalf) {
        wakePrev = null;
        continue;
      }
      if (wv.z < 0 && (wv.x * wv.x + wv.y * wv.y) < (globeRadius * globeRadius)) {
        wakePrev = null;
        continue;
      }
      final wPt = Offset(center.dx + wv.x, center.dy - wv.y);
      if (wakePrev != null) {
        final inv = 1.0 - wFrac;
        canvas.drawLine(
          wakePrev,
          wPt,
          Paint()
            ..color = satColor.withValues(alpha: inv * (drawFrontHalf ? 0.72 : 0.30))
            ..strokeWidth = 2.6 * inv
            ..strokeCap = StrokeCap.round,
        );
      }
      wakePrev = wPt;
    }

    // Satellite 3D position & depth check
    final sv = orbitPoint(satAngle);
    final satIsFront = sv.z >= 0;
    if (satIsFront != drawFrontHalf) return;
    if (sv.z < 0 && (sv.x * sv.x + sv.y * sv.y) < (globeRadius * globeRadius)) {
      return;
    }

    final satPt = Offset(center.dx + sv.x, center.dy - sv.y);
    final dirToCenter = (center - satPt);
    final dist = dirToCenter.distance == 0 ? 1.0 : dirToCenter.distance;
    final nx = dirToCenter.dx / dist;
    final ny = dirToCenter.dy / dist;
    final wx = -ny;
    final wy = nx;

    // Live Line-of-Sight Laser Downlink Tether to Ground Station (when both in front)
    if (drawFrontHalf) {
      final gv = projectVec3(groundNode.latRad, groundNode.lonRad, globeRadius);
      if (gv.z > globeRadius * 0.14) {
        final gPt = Offset(center.dx + gv.x, center.dy - gv.y);
        canvas.drawLine(
          satPt,
          gPt,
          Paint()
            ..shader = LinearGradient(
              colors: [
                satColor.withValues(alpha: 0.42),
                groundNode.color.withValues(alpha: 0.16),
              ],
            ).createShader(Rect.fromPoints(satPt, gPt).inflate(4))
            ..strokeWidth = 1.1,
        );
        // Animated optical laser bead streaming down from satellite to ground hub
        final beadT = (timeSeconds * 1.35 + speedOffset) % 1.0;
        final bx = satPt.dx + (gPt.dx - satPt.dx) * beadT;
        final by = satPt.dy + (gPt.dy - satPt.dy) * beadT;
        canvas.drawCircle(
          Offset(bx, by),
          1.8,
          Paint()..color = Colors.white.withValues(alpha: 0.85),
        );
      }
    }

    // Telemetry cone beam down toward Earth
    final conePath = Path()
      ..moveTo(satPt.dx, satPt.dy)
      ..lineTo(satPt.dx + nx * 30 + wx * 8.0, satPt.dy + ny * 30 + wy * 8.0)
      ..lineTo(satPt.dx + nx * 30 - wx * 8.0, satPt.dy + ny * 30 - wy * 8.0)
      ..close();
    canvas.drawPath(
      conePath,
      Paint()..color = satColor.withValues(alpha: 0.15),
    );

    if (hoveredSatCode == satLabel) {
      _drawTargetReticle(canvas, satPt, 16.0, satColor);
    }

    // Dual segmented solar panel arrays + struts
    final strutPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.75)
      ..strokeWidth = 1.2;
    canvas.drawLine(
      Offset(satPt.dx - wx * 13.5, satPt.dy - wy * 13.5),
      Offset(satPt.dx + wx * 13.5, satPt.dy + wy * 13.5),
      strutPaint,
    );

    final wingPaint = Paint()
      ..color = satColor.withValues(alpha: 0.96)
      ..strokeWidth = 3.4
      ..strokeCap = StrokeCap.butt;
    canvas.drawLine(
      Offset(satPt.dx - wx * 13.5, satPt.dy - wy * 13.5),
      Offset(satPt.dx - wx * 4.8, satPt.dy - wy * 4.8),
      wingPaint,
    );
    canvas.drawLine(
      Offset(satPt.dx + wx * 4.8, satPt.dy + wy * 4.8),
      Offset(satPt.dx + wx * 13.5, satPt.dy + wy * 13.5),
      wingPaint,
    );

    // Colored satellite aura + chassis + bright core
    final blink = 0.5 + 0.5 * math.sin(timeSeconds * 6.5 + speedOffset);
    canvas.drawCircle(
      satPt,
      10.0 * blink,
      Paint()
        ..color = satColor.withValues(alpha: 0.52 * blink)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawCircle(satPt, 4.0, Paint()..color = satColor);
    canvas.drawCircle(satPt, 1.8, Paint()..color = Colors.white);

    // Crisp floating satellite ID callout when in front hemisphere
    if (drawFrontHalf) {
      final tp = TextPainter(
        text: TextSpan(
          text: satLabel,
          style: TextStyle(
            color: satColor,
            fontSize: 8.6,
            fontWeight: FontWeight.bold,
            fontFamily: 'Consolas',
            shadows: const [Shadow(color: Colors.black, blurRadius: 4)],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(satPt.dx + 10, satPt.dy - tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _CyberGlobePainter oldDelegate) => true;
}
