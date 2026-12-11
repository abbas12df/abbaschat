import 'dart:math' as math;

/// Geographic coordinate in radians for fast 3D spherical projection.
class GeoPoint {
  final double lat;
  final double lon;

  const GeoPoint(this.lat, this.lon);

  factory GeoPoint.deg(double latDeg, double lonDeg) {
    return GeoPoint(latDeg * math.pi / 180.0, lonDeg * math.pi / 180.0);
  }
}

/// Metropolitan city light node for realistic Night-Side luminescence & Zoom LOD.
class CityLightPoint {
  final double lat;
  final double lon;
  final double intensity; // 0.4 to 1.0
  final String nameAr;
  final bool isIraqiCity;

  const CityLightPoint({
    required this.lat,
    required this.lon,
    required this.intensity,
    required this.nameAr,
    this.isIraqiCity = false,
  });

  factory CityLightPoint.deg({
    required double latDeg,
    required double lonDeg,
    required double intensity,
    required String nameAr,
    bool isIraqiCity = false,
  }) {
    return CityLightPoint(
      lat: latDeg * math.pi / 180.0,
      lon: lonDeg * math.pi / 180.0,
      intensity: intensity,
      nameAr: nameAr,
      isIraqiCity: isIraqiCity,
    );
  }
}

/// Precomputed 3D geodesic shield edge connecting two neighboring spherical nodes.
class GeodesicEdge {
  final double lat1;
  final double lon1;
  final double lat2;
  final double lon2;

  const GeodesicEdge(this.lat1, this.lon1, this.lat2, this.lon2);
}

/// Real-world continental outlines, sovereign Iraq tactical borders & rivers,
/// submarine fiber-optic cables, metropolitan city lights, and geodesic shield mesh.
class WorldLandmassData {
  WorldLandmassData._();

  /// Continental & major island polygons in [latDeg, lonDeg] loops.
  static const List<List<List<double>>> _rawPolygonsDeg = [
    // 1. Arabian Peninsula, Iraq (Mesopotamia), Levant & Anatolia
    [
      [37.0, 26.5],
      [41.0, 29.0],
      [41.5, 36.0],
      [40.5, 42.0],
      [38.5, 45.0],
      [36.0, 46.0],
      [31.0, 48.0],
      [30.0, 48.5], // Basra / Head of Gulf
      [29.0, 48.2],
      [26.5, 50.2],
      [25.2, 51.5],
      [24.2, 54.5],
      [26.2, 56.3], // Strait of Hormuz
      [22.5, 59.8],
      [19.0, 57.8],
      [16.5, 53.0],
      [14.0, 48.0],
      [12.7, 43.4], // Bab el-Mandeb
      [18.0, 41.5],
      [22.0, 39.0],
      [28.0, 34.8],
      [29.5, 34.9],
      [31.3, 34.2], // Eastern Mediterranean
      [34.0, 35.6],
      [36.2, 36.0],
      [36.8, 31.0],
      [37.0, 26.5],
    ],

    // 2. Africa
    [
      [37.2, 9.8], // Tunisia
      [35.8, -5.8], // Gibraltar
      [31.5, -9.8],
      [21.0, -17.0],
      [14.7, -17.5], // Dakar
      [8.5, -13.3],
      [4.5, -7.5],
      [5.3, 2.5],
      [4.0, 9.3], // Gulf of Guinea
      [-6.0, 12.2],
      [-15.0, 12.0],
      [-23.0, 14.4],
      [-34.4, 18.5], // Cape of Good Hope
      [-34.0, 25.6],
      [-29.8, 31.0],
      [-23.5, 35.5],
      [-15.0, 40.7],
      [-6.8, 39.3],
      [2.0, 45.3],
      [11.8, 51.3], // Horn of Africa (Somalia)
      [11.5, 43.2],
      [18.5, 38.8],
      [24.0, 35.5],
      [30.0, 32.5], // Suez
      [31.5, 31.0],
      [31.2, 25.0],
      [32.8, 21.5],
      [31.0, 16.5],
      [33.0, 11.5],
      [37.2, 9.8],
    ],

    // 3. Madagascar
    [
      [-12.0, 49.3],
      [-16.0, 50.2],
      [-25.5, 45.2],
      [-24.0, 43.7],
      [-16.0, 44.5],
      [-12.0, 49.3],
    ],

    // 4. Europe (Mainland + Scandinavia)
    [
      [36.1, -5.5], // Iberia South
      [37.0, -8.9],
      [43.3, -9.2],
      [43.5, -1.5],
      [48.4, -4.7], // Brittany
      [51.0, 1.8],
      [53.5, 8.5],
      [57.7, 10.6], // Denmark
      [55.4, 14.0],
      [59.0, 18.2],
      [65.5, 22.2],
      [71.1, 25.8], // North Cape Norway
      [68.0, 14.0],
      [62.0, 5.0],
      [58.0, 7.0],
      [54.5, 18.6], // Baltic
      [59.9, 30.2],
      [66.0, 40.0],
      [60.0, 50.0],
      [47.2, 39.7], // Sea of Azov
      [44.6, 33.5],
      [42.0, 28.0],
      [38.0, 23.8], // Greece
      [40.0, 19.8],
      [45.4, 12.3],
      [41.2, 16.8],
      [38.1, 15.6], // Italy South
      [41.8, 12.2],
      [44.4, 8.9],
      [43.3, 5.4], // Marseille
      [41.4, 2.2],
      [36.1, -5.5],
    ],

    // 5. Great Britain & Ireland
    [
      [50.1, -5.5],
      [51.4, 1.4],
      [55.0, -1.5],
      [58.6, -3.1],
      [57.5, -6.2],
      [53.4, -3.0],
      [50.1, -5.5],
    ],
    [
      [51.5, -9.8],
      [52.2, -6.4],
      [54.6, -5.5],
      [55.3, -7.4],
      [53.4, -10.0],
      [51.5, -9.8],
    ],

    // 6. Iceland
    [
      [63.5, -19.5],
      [65.0, -13.6],
      [66.4, -16.0],
      [65.8, -23.8],
      [64.0, -22.5],
      [63.5, -19.5],
    ],

    // 7. Eurasia / Asia Mainland (Iran, India, SE Asia, China, Siberia)
    [
      [38.5, 45.0],
      [30.0, 49.5],
      [25.3, 60.6],
      [24.8, 67.0], // Karachi
      [20.5, 72.8],
      [8.1, 77.5], // Southern tip of India
      [16.0, 81.5],
      [22.0, 88.8], // Bengal
      [16.0, 96.2],
      [7.0, 99.5],
      [1.3, 103.8], // Singapore
      [8.8, 104.8],
      [16.0, 108.2],
      [21.5, 108.5],
      [22.3, 114.2], // Hong Kong
      [25.5, 119.8],
      [31.2, 121.5], // Shanghai
      [37.5, 122.0],
      [39.0, 118.0],
      [39.9, 124.3],
      [35.1, 129.0], // Korea
      [43.1, 131.9],
      [53.0, 141.0],
      [60.0, 150.0],
      [52.5, 158.5], // Kamchatka
      [64.0, 178.0],
      [68.5, 160.0],
      [72.0, 128.0],
      [76.0, 100.0],
      [71.0, 72.0],
      [68.0, 50.0],
      [55.0, 50.0],
      [46.5, 48.0], // Caspian North
      [38.5, 45.0],
    ],

    // 8. Sri Lanka & Taiwan
    [
      [6.0, 80.2],
      [7.5, 81.8],
      [9.8, 80.1],
      [7.8, 79.8],
      [6.0, 80.2],
    ],
    [
      [22.0, 120.8],
      [25.2, 121.6],
      [24.5, 121.9],
      [22.6, 120.3],
      [22.0, 120.8],
    ],

    // 9. Japan & Philippines
    [
      [31.5, 130.5],
      [34.7, 135.5],
      [35.7, 140.8],
      [41.5, 141.4],
      [44.0, 144.5],
      [43.0, 140.5],
      [37.5, 137.0],
      [34.0, 131.0],
      [31.5, 130.5],
    ],
    [
      [18.5, 121.0],
      [14.5, 121.0],
      [12.8, 124.0],
      [7.0, 126.2],
      [6.1, 124.5],
      [10.5, 122.0],
      [16.0, 119.8],
      [18.5, 121.0],
    ],

    // 10. Indonesia / Borneo / Sumatra / Java
    [
      [5.5, 95.3],
      [-5.9, 105.9],
      [-8.4, 114.4],
      [-6.8, 110.4],
      [1.0, 103.5],
      [5.5, 95.3],
    ],
    [
      [-3.5, 111.5],
      [-3.3, 116.5],
      [4.2, 117.8],
      [6.9, 116.8],
      [1.5, 109.5],
      [-3.5, 111.5],
    ],
    [
      [-1.0, 131.0],
      [-5.0, 141.0],
      [-9.0, 148.0],
      [-6.5, 147.0],
      [-2.5, 140.0],
      [-1.0, 131.0],
    ],

    // 11. Australia & New Zealand
    [
      [-12.4, 130.8], // Darwin
      [-11.0, 142.5], // Cape York
      [-19.2, 146.8],
      [-27.5, 153.0], // Brisbane
      [-33.9, 151.2], // Sydney
      [-38.2, 145.0], // Melbourne
      [-35.0, 138.6],
      [-32.0, 128.0],
      [-34.0, 115.0], // Perth South
      [-22.0, 114.1], // NW Cape
      [-17.9, 122.2],
      [-12.4, 130.8],
    ],
    [
      [-34.5, 172.8],
      [-37.8, 178.4],
      [-41.5, 175.2],
      [-46.5, 168.3],
      [-44.0, 168.5],
      [-39.3, 173.8],
      [-34.5, 172.8],
    ],

    // 12. North America & Cuba
    [
      [70.5, -160.0], // Alaska North
      [61.0, -165.0],
      [55.0, -162.0],
      [59.0, -150.0],
      [54.0, -130.0],
      [47.6, -122.4], // Seattle
      [37.8, -122.4], // San Francisco
      [32.7, -117.2],
      [23.0, -110.0], // Baja tip
      [20.0, -105.0],
      [16.0, -95.0],
      [8.5, -79.5], // Panama
      [15.5, -83.5],
      [21.2, -86.8], // Yucatan
      [19.2, -96.1],
      [29.5, -95.0], // Texas
      [29.9, -90.1],
      [25.2, -80.4], // Florida tip
      [32.1, -81.1],
      [38.9, -76.5], // Washington / Virginia
      [40.7, -74.0], // New York
      [44.6, -63.6], // Nova Scotia
      [52.0, -55.8], // Labrador
      [60.0, -64.5],
      [63.0, -78.0],
      [58.0, -94.0], // Hudson Bay
      [68.0, -105.0],
      [70.0, -135.0],
      [70.5, -160.0],
    ],
    [
      [21.9, -84.9],
      [23.1, -82.3],
      [20.2, -74.2],
      [19.9, -77.7],
      [21.9, -84.9],
    ],

    // 13. Greenland
    [
      [60.0, -44.0],
      [68.5, -27.0],
      [77.0, -19.0],
      [82.5, -35.0],
      [77.5, -70.0],
      [69.0, -53.0],
      [60.0, -44.0],
    ],

    // 14. South America
    [
      [11.2, -74.2], // Colombia North
      [10.5, -66.9], // Venezuela
      [6.8, -58.1],
      [0.0, -50.0], // Amazon mouth
      [-5.8, -35.2], // Natal Brazil bulge
      [-13.0, -38.5],
      [-22.9, -43.2], // Rio
      [-34.6, -58.4], // Buenos Aires
      [-46.0, -67.5],
      [-54.8, -68.3], // Ushuaia / Tierra del Fuego
      [-52.0, -75.0],
      [-41.5, -73.0],
      [-33.0, -71.6], // Valparaiso
      [-18.5, -70.3],
      [-12.0, -77.0], // Lima
      [-5.0, -81.2],
      [1.0, -79.6],
      [8.0, -77.8],
      [11.2, -74.2],
    ],
  ];

  /// Sovereign border of the Republic of Iraq for precision tactical highlight.
  static const List<List<double>> _iraqBorderDeg = [
    [37.15, 42.65], // Zakho North
    [37.30, 43.60],
    [37.05, 44.78], // Tri-border North-East
    [36.05, 45.40], // Sulaymaniyah East
    [35.10, 45.95], // Halabja / Khanaqin
    [33.90, 45.50], // Mandali
    [33.10, 46.15], // Badra
    [32.45, 47.25], // Maysan East
    [31.05, 47.70],
    [30.05, 48.45],
    [29.95, 48.55], // Al-Faw Gulf Coast
    [30.10, 47.70], // Safwan
    [29.10, 46.55], // Tri-border South
    [29.15, 44.70],
    [30.50, 42.90],
    [31.60, 41.40],
    [32.20, 39.20], // Rutba West Desert
    [33.37, 38.80], // Al-Waleed
    [34.40, 40.95], // Al-Qaim
    [35.50, 41.25],
    [36.40, 41.30], // Sinjar West
    [37.05, 42.35], // Fishkhabour
    [37.15, 42.65],
  ];

  /// Tigris River (نهر دجلة) vector polyline.
  static const List<List<double>> _tigrisDeg = [
    [37.12, 42.38],
    [36.34, 43.13], // Mosul
    [35.46, 43.28], // Baiji
    [34.20, 43.88], // Samarra
    [33.32, 44.39], // Baghdad
    [32.51, 45.82], // Kut
    [31.84, 47.14], // Amarah
    [31.00, 47.43], // Qurna confluence
    [30.51, 47.81], // Basra
    [29.97, 48.48], // Shatt al-Arab mouth
  ];

  /// Euphrates River (نهر الفرات) vector polyline.
  static const List<List<double>> _euphratesDeg = [
    [34.45, 40.92], // Al-Qaim
    [34.14, 42.38], // Haditha
    [33.43, 43.30], // Ramadi
    [32.98, 44.20], // Musayyib
    [32.02, 44.40], // Kufa / Najaf
    [31.32, 45.29], // Samawah
    [31.04, 46.26], // Nasiriyah
    [31.00, 47.43], // Joins Tigris at Qurna
  ];

  /// International Submarine Fiber-Optic Corridors connecting Middle East, Europe, Asia & US.
  static const List<List<List<double>>> _submarineCablesDeg = [
    // 1. FALCON /IMEWE Corridor: Basra -> Gulf -> Red Sea -> Mediterranean -> Frankfurt/London
    [
      [29.95, 48.55], // Al-Faw Iraq
      [27.00, 51.50], // Arabian Gulf
      [26.20, 56.40], // Strait of Hormuz
      [22.50, 61.50], // Arabian Sea
      [14.50, 49.50], // Gulf of Aden
      [12.60, 43.30], // Bab el-Mandeb
      [20.50, 38.50], // Red Sea
      [29.90, 32.55], // Suez
      [33.50, 28.00], // East Med
      [36.50, 16.00], // Central Med
      [43.20, 5.35], // Marseille Landing
      [50.11, 8.68], // Frankfurt Terrestrial Fiber
      [51.50, -0.12], // London
    ],
    // 2. SEA-ME-WE Eastbound: Arabian Sea -> Mumbai -> Malacca -> Singapore -> Tokyo
    [
      [22.50, 61.50],
      [18.95, 72.80], // Mumbai
      [5.80, 80.50], // South of Sri Lanka
      [5.50, 95.00], // North Sumatra
      [1.35, 103.82], // Singapore Hub
      [14.00, 114.00], // South China Sea
      [22.30, 114.20], // Hong Kong
      [35.60, 139.80], // Tokyo
    ],
    // 3. Transatlantic Backbone: London -> Atlantic -> Virginia (US-East)
    [
      [51.50, -0.12], // London
      [50.20, -12.00],
      [47.50, -28.00],
      [44.00, -45.00],
      [41.00, -62.00],
      [39.04, -77.48], // Virginia FS-IAD
    ],
  ];

  /// Coastline polygons subdivided for smooth 3D spherical curvature.
  static final List<List<GeoPoint>> coastlinePolygons = _rawPolygonsDeg
      .map((poly) => _subdividePolyline(poly, maxStepDeg: 2.6))
      .toList(growable: false);

  static final List<GeoPoint> iraqBorder = _subdividePolyline(
    _iraqBorderDeg,
    maxStepDeg: 0.8,
  );

  static final List<GeoPoint> tigrisRiver = _subdividePolyline(
    _tigrisDeg,
    maxStepDeg: 0.6,
  );

  static final List<GeoPoint> euphratesRiver = _subdividePolyline(
    _euphratesDeg,
    maxStepDeg: 0.6,
  );

  static final List<List<GeoPoint>> submarineCables = _submarineCablesDeg
      .map((c) => _subdividePolyline(c, maxStepDeg: 2.2))
      .toList(growable: false);

  static List<GeoPoint> _subdividePolyline(
    List<List<double>> poly, {
    required double maxStepDeg,
  }) {
    final pts = <GeoPoint>[];
    for (int i = 0; i < poly.length - 1; i++) {
      final lat1 = poly[i][0];
      final lon1 = poly[i][1];
      final lat2 = poly[i + 1][0];
      final lon2 = poly[i + 1][1];
      final dist = math.sqrt(
        (lat2 - lat1) * (lat2 - lat1) + (lon2 - lon1) * (lon2 - lon1),
      );
      final steps = math.max(1, (dist / maxStepDeg).ceil());
      for (int s = 0; s < steps; s++) {
        final t = s / steps;
        pts.add(
          GeoPoint.deg(lat1 + (lat2 - lat1) * t, lon1 + (lon2 - lon1) * t),
        );
      }
    }
    if (poly.isNotEmpty) {
      pts.add(GeoPoint.deg(poly.last[0], poly.last[1]));
    }
    return List.unmodifiable(pts);
  }

  /// Key Iraqi governorate beacons for high-zoom Mesopotamia LOD + night lights.
  static final List<CityLightPoint> iraqCities = List.unmodifiable([
    CityLightPoint.deg(
      latDeg: 33.3152,
      lonDeg: 44.3661,
      intensity: 1.0,
      nameAr: 'بغداد',
      isIraqiCity: true,
    ),
    CityLightPoint.deg(
      latDeg: 30.5085,
      lonDeg: 47.7804,
      intensity: 0.92,
      nameAr: 'البصرة',
      isIraqiCity: true,
    ),
    CityLightPoint.deg(
      latDeg: 36.3450,
      lonDeg: 43.1575,
      intensity: 0.90,
      nameAr: 'الموصل',
      isIraqiCity: true,
    ),
    CityLightPoint.deg(
      latDeg: 36.1901,
      lonDeg: 44.0091,
      intensity: 0.88,
      nameAr: 'أربيل',
      isIraqiCity: true,
    ),
    CityLightPoint.deg(
      latDeg: 32.0000,
      lonDeg: 44.3333,
      intensity: 0.84,
      nameAr: 'النجف',
      isIraqiCity: true,
    ),
    CityLightPoint.deg(
      latDeg: 32.6160,
      lonDeg: 44.0249,
      intensity: 0.82,
      nameAr: 'كربلاء',
      isIraqiCity: true,
    ),
    CityLightPoint.deg(
      latDeg: 35.4681,
      lonDeg: 44.3922,
      intensity: 0.80,
      nameAr: 'كركوك',
      isIraqiCity: true,
    ),
    CityLightPoint.deg(
      latDeg: 35.5558,
      lonDeg: 45.4351,
      intensity: 0.78,
      nameAr: 'السليمانية',
      isIraqiCity: true,
    ),
    CityLightPoint.deg(
      latDeg: 33.4258,
      lonDeg: 43.2992,
      intensity: 0.74,
      nameAr: 'الأنبار',
      isIraqiCity: true,
    ),
    CityLightPoint.deg(
      latDeg: 31.0439,
      lonDeg: 46.2575,
      intensity: 0.75,
      nameAr: 'ذي قار',
      isIraqiCity: true,
    ),
  ]);

  /// Major global metropolitan clusters for glowing Night-Side Earth luminescence.
  static final List<CityLightPoint> worldCities = List.unmodifiable([
    ...iraqCities,
    // Middle East & North Africa
    CityLightPoint.deg(latDeg: 24.7136, lonDeg: 46.6753, intensity: 0.95, nameAr: 'الرياض'),
    CityLightPoint.deg(latDeg: 21.4858, lonDeg: 39.1925, intensity: 0.88, nameAr: 'جدة'),
    CityLightPoint.deg(latDeg: 25.2048, lonDeg: 55.2708, intensity: 0.96, nameAr: 'دبي'),
    CityLightPoint.deg(latDeg: 29.3759, lonDeg: 47.9774, intensity: 0.86, nameAr: 'الكويت'),
    CityLightPoint.deg(latDeg: 25.2854, lonDeg: 51.5310, intensity: 0.85, nameAr: 'الدوحة'),
    CityLightPoint.deg(latDeg: 23.5880, lonDeg: 58.3829, intensity: 0.78, nameAr: 'مسقط'),
    CityLightPoint.deg(latDeg: 31.9454, lonDeg: 35.9284, intensity: 0.82, nameAr: 'عمّان'),
    CityLightPoint.deg(latDeg: 33.5138, lonDeg: 36.2765, intensity: 0.80, nameAr: 'دمشق'),
    CityLightPoint.deg(latDeg: 33.8938, lonDeg: 35.5018, intensity: 0.82, nameAr: 'بيروت'),
    CityLightPoint.deg(latDeg: 30.0444, lonDeg: 31.2357, intensity: 0.98, nameAr: 'القاهرة'),
    CityLightPoint.deg(latDeg: 31.2001, lonDeg: 29.9187, intensity: 0.84, nameAr: 'الإسكندرية'),
    CityLightPoint.deg(latDeg: 33.5731, lonDeg: -7.5898, intensity: 0.84, nameAr: 'الدار البيضاء'),
    CityLightPoint.deg(latDeg: 36.7538, lonDeg: 3.0588, intensity: 0.82, nameAr: 'الجزائر'),
    CityLightPoint.deg(latDeg: 36.8065, lonDeg: 10.1815, intensity: 0.78, nameAr: 'تونس'),
    CityLightPoint.deg(latDeg: 41.0082, lonDeg: 28.9784, intensity: 0.97, nameAr: 'إسطنبول'),
    CityLightPoint.deg(latDeg: 39.9334, lonDeg: 32.8597, intensity: 0.84, nameAr: 'أنقرة'),
    CityLightPoint.deg(latDeg: 35.6892, lonDeg: 51.3890, intensity: 0.92, nameAr: 'طهران'),
    // Europe
    CityLightPoint.deg(latDeg: 51.5074, lonDeg: -0.1278, intensity: 0.98, nameAr: 'لندن'),
    CityLightPoint.deg(latDeg: 48.8566, lonDeg: 2.3522, intensity: 0.96, nameAr: 'باريس'),
    CityLightPoint.deg(latDeg: 50.1109, lonDeg: 8.6821, intensity: 0.92, nameAr: 'فرانكفورت'),
    CityLightPoint.deg(latDeg: 52.5200, lonDeg: 13.4050, intensity: 0.90, nameAr: 'برلين'),
    CityLightPoint.deg(latDeg: 40.4168, lonDeg: -3.7038, intensity: 0.88, nameAr: 'مدريد'),
    CityLightPoint.deg(latDeg: 41.9028, lonDeg: 12.4964, intensity: 0.88, nameAr: 'روما'),
    CityLightPoint.deg(latDeg: 52.3676, lonDeg: 4.9041, intensity: 0.86, nameAr: 'أمستردام'),
    CityLightPoint.deg(latDeg: 59.3293, lonDeg: 18.0686, intensity: 0.80, nameAr: 'ستوكهولم'),
    CityLightPoint.deg(latDeg: 52.2297, lonDeg: 21.0122, intensity: 0.82, nameAr: 'وارسو'),
    CityLightPoint.deg(latDeg: 55.7558, lonDeg: 37.6173, intensity: 0.96, nameAr: 'موسكو'),
    // Asia & Oceania
    CityLightPoint.deg(latDeg: 19.0760, lonDeg: 72.8777, intensity: 0.95, nameAr: 'مومباي'),
    CityLightPoint.deg(latDeg: 28.6139, lonDeg: 77.2090, intensity: 0.95, nameAr: 'نيودلهي'),
    CityLightPoint.deg(latDeg: 13.7563, lonDeg: 100.5018, intensity: 0.90, nameAr: 'بانكوك'),
    CityLightPoint.deg(latDeg: 1.3521, lonDeg: 103.8198, intensity: 0.96, nameAr: 'سنغافورة'),
    CityLightPoint.deg(latDeg: -6.2088, lonDeg: 106.8456, intensity: 0.90, nameAr: 'جاكرتا'),
    CityLightPoint.deg(latDeg: 22.3193, lonDeg: 114.1694, intensity: 0.96, nameAr: 'هونغ كونغ'),
    CityLightPoint.deg(latDeg: 31.2304, lonDeg: 121.4737, intensity: 0.98, nameAr: 'شنغهاي'),
    CityLightPoint.deg(latDeg: 39.9042, lonDeg: 116.4074, intensity: 0.96, nameAr: 'بكين'),
    CityLightPoint.deg(latDeg: 37.5665, lonDeg: 126.9780, intensity: 0.95, nameAr: 'سيول'),
    CityLightPoint.deg(latDeg: 35.6762, lonDeg: 139.6503, intensity: 1.00, nameAr: 'طوكيو'),
    CityLightPoint.deg(latDeg: -33.8688, lonDeg: 151.2093, intensity: 0.88, nameAr: 'سيدني'),
    CityLightPoint.deg(latDeg: -37.8136, lonDeg: 144.9631, intensity: 0.84, nameAr: 'ملبورن'),
    // Americas & Sub-Saharan Africa
    CityLightPoint.deg(latDeg: 40.7128, lonDeg: -74.0060, intensity: 1.00, nameAr: 'نيويورك'),
    CityLightPoint.deg(latDeg: 38.9072, lonDeg: -77.0369, intensity: 0.90, nameAr: 'واشنطن'),
    CityLightPoint.deg(latDeg: 41.8781, lonDeg: -87.6298, intensity: 0.90, nameAr: 'شيكاغو'),
    CityLightPoint.deg(latDeg: 43.6532, lonDeg: -79.3832, intensity: 0.88, nameAr: 'تورونتو'),
    CityLightPoint.deg(latDeg: 34.0522, lonDeg: -118.2437, intensity: 0.94, nameAr: 'لوس أنجلوس'),
    CityLightPoint.deg(latDeg: 37.7749, lonDeg: -122.4194, intensity: 0.90, nameAr: 'سان فرانسيسكو'),
    CityLightPoint.deg(latDeg: 19.4326, lonDeg: -99.1332, intensity: 0.92, nameAr: 'مكسيكو سيتي'),
    CityLightPoint.deg(latDeg: -23.5505, lonDeg: -46.6333, intensity: 0.94, nameAr: 'ساو باولو'),
    CityLightPoint.deg(latDeg: -34.6037, lonDeg: -58.3816, intensity: 0.88, nameAr: 'بوينس آيرس'),
    CityLightPoint.deg(latDeg: 6.5244, lonDeg: 3.3792, intensity: 0.84, nameAr: 'لاغوس'),
    CityLightPoint.deg(latDeg: -26.2041, lonDeg: 28.0473, intensity: 0.84, nameAr: 'جوهانسبرغ'),
  ]);

  /// High-resolution spherical Fibonacci dot-matrix points strictly inside real continents.
  static final List<GeoPoint> landmassDots = _buildLandmassDots();

  static List<GeoPoint> _buildLandmassDots() {
    final result = <GeoPoint>[];
    const totalSamples = 6400;
    final goldenRatio = (1.0 + math.sqrt(5.0)) / 2.0;

    for (int i = 0; i < totalSamples; i++) {
      final y = 1.0 - (i / (totalSamples - 1)) * 2.0;
      final latRad = math.asin(y.clamp(-1.0, 1.0));
      final latDeg = latRad * 180.0 / math.pi;

      if (latDeg.abs() > 83.0) continue;

      final theta = 2.0 * math.pi * i / goldenRatio;
      double lonDeg = (theta * 180.0 / math.pi) % 360.0;
      if (lonDeg > 180.0) lonDeg -= 360.0;
      if (lonDeg < -180.0) lonDeg += 360.0;

      if (_isInsideAnyLandmass(latDeg, lonDeg)) {
        result.add(GeoPoint.deg(latDeg, lonDeg));
      }
    }
    return List.unmodifiable(result);
  }

  /// Precomputed 3D Geodesic Shield Dome lattice edges (~210 edges across 86 spherical vertices).
  static final List<GeodesicEdge> shieldGeodesicEdges = _buildGeodesicEdges();

  static List<GeodesicEdge> _buildGeodesicEdges() {
    const nodeCount = 86;
    final goldenRatio = (1.0 + math.sqrt(5.0)) / 2.0;
    final lats = <double>[];
    final lons = <double>[];
    final xs = <double>[];
    final ys = <double>[];
    final zs = <double>[];

    for (int i = 0; i < nodeCount; i++) {
      final y = 1.0 - (i / (nodeCount - 1)) * 2.0;
      final lat = math.asin(y.clamp(-1.0, 1.0));
      final lon = (2.0 * math.pi * i / goldenRatio) % (math.pi * 2);
      final cl = math.cos(lat);
      lats.add(lat);
      lons.add(lon);
      xs.add(cl * math.sin(lon));
      ys.add(math.sin(lat));
      zs.add(cl * math.cos(lon));
    }

    final edges = <GeodesicEdge>[];
    // Connect vertices within angular chord threshold (~0.48 rad) to form triangular/hexagonal dome
    for (int i = 0; i < nodeCount; i++) {
      for (int j = i + 1; j < nodeCount; j++) {
        final dx = xs[i] - xs[j];
        final dy = ys[i] - ys[j];
        final dz = zs[i] - zs[j];
        final distSq = dx * dx + dy * dy + dz * dz;
        if (distSq < 0.25) {
          edges.add(GeodesicEdge(lats[i], lons[i], lats[j], lons[j]));
        }
      }
    }
    return List.unmodifiable(edges);
  }

  /// Ray-casting point-in-polygon check in (latDeg, lonDeg).
  static bool _isInsideAnyLandmass(double lat, double lon) {
    for (final poly in _rawPolygonsDeg) {
      if (_pointInPolygon(lat, lon, poly)) return true;
    }
    return false;
  }

  static bool _pointInPolygon(
    double lat,
    double lon,
    List<List<double>> poly,
  ) {
    bool inside = false;
    for (int i = 0, j = poly.length - 1; i < poly.length; j = i++) {
      final yi = poly[i][0];
      final xi = poly[i][1];
      final yj = poly[j][0];
      final xj = poly[j][1];

      final intersect = ((yi > lat) != (yj > lat)) &&
          (lon <
              (xj - xi) * (lat - yi) / ((yj - yi) == 0 ? 1e-9 : (yj - yi)) +
                  xi);
      if (intersect) inside = !inside;
    }
    return inside;
  }
}
