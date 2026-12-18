import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Crisp custom-drawn vector country flag badge (ZERO Unicode emojis).
///
/// Renders accurate vector flags for 40+ common VPN exit countries inside a
/// subtly bordered rounded rectangle. When [countryCode] is empty or unknown,
/// draws a clean vector globe (or 2-letter ISO monogram when [showMonogramForUnknown]
/// is true) so layout dimensions stay rock-steady across every Android/Desktop device.
class CountryFlagBadge extends StatelessWidget {
  final String? countryCode;
  final double width;
  final double height;
  final double borderRadius;
  final bool showMonogramForUnknown;

  const CountryFlagBadge({
    super.key,
    required this.countryCode,
    this.width = 24,
    this.height = 17,
    this.borderRadius = 4.5,
    this.showMonogramForUnknown = false,
  });

  /// Compact badge suitable for route rows, chips, and lists.
  const CountryFlagBadge.small({
    super.key,
    required this.countryCode,
    this.showMonogramForUnknown = false,
  }) : width = 18,
       height = 13,
       borderRadius = 3.5;

  /// Medium badge suitable for cards and IP headers.
  const CountryFlagBadge.medium({
    super.key,
    required this.countryCode,
    this.showMonogramForUnknown = false,
  }) : width = 26,
       height = 18,
       borderRadius = 5;

  /// Normalized 2-letter uppercase country code, or empty string if invalid.
  static String normalize(String? raw) {
    final c = (raw ?? '').trim().toUpperCase();
    if (c.length == 2 &&
        c.codeUnitAt(0) >= 65 &&
        c.codeUnitAt(0) <= 90 &&
        c.codeUnitAt(1) >= 65 &&
        c.codeUnitAt(1) <= 90) {
      return c;
    }
    return '';
  }

  /// Whether we have a dedicated vector flag painter for [code].
  static bool hasVectorFlag(String code) => _supportedCodes.contains(code);

  /// Extracts a 2-letter ISO country code from a node remark, country name
  /// (English or Persian), IATA city code, or regional-indicator flag emoji.
  static String? guessFromText(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim();

    // 1. Direct 2-letter ISO code.
    final direct = normalize(trimmed);
    if (direct.isNotEmpty) return direct;

    // 2. Regional-indicator flag emoji pair (e.g. 🇩🇪 -> DE).
    final runes = trimmed.runes.toList();
    for (var i = 0; i + 1 < runes.length; i++) {
      final a = runes[i];
      final b = runes[i + 1];
      if (a >= 0x1F1E6 && a <= 0x1F1FF && b >= 0x1F1E6 && b <= 0x1F1FF) {
        final code = String.fromCharCodes([
          65 + (a - 0x1F1E6),
          65 + (b - 0x1F1E6),
        ]);
        if (_supportedCodes.contains(code)) return code;
      }
    }

    final lower = trimmed.toLowerCase();

    // 3. Country names (English & Persian).
    for (final entry in _nameToCode.entries) {
      if (lower.contains(entry.key)) return entry.value;
    }

    // 4. Tokenized 2-letter ISO or 3-letter airport/DC codes.
    final tokens = trimmed
        .toUpperCase()
        .split(RegExp(r'[^A-Z]+'))
        .where((t) => t.length == 2 || t.length == 3);
    for (final token in tokens) {
      if (token.length == 2 && _supportedCodes.contains(token)) {
        // Avoid matching generic abbreviations like 'ID' or 'IN' unless isolated?
        if (token != 'IN' && token != 'ID' && token != 'IT' && token != 'AT') {
          return token;
        }
      }
      final byIata = _iataToCode[token];
      if (byIata != null) return byIata;
    }
    return null;
  }

  /// Strips Unicode regional-indicator flag emojis so UI rows render only our
  /// crisp custom vector [CountryFlagBadge] without duplicate emoji glyphs.
  static String stripFlagEmojis(String raw) {
    final out = StringBuffer();
    for (final rune in raw.runes) {
      if (rune >= 0x1F1E6 && rune <= 0x1F1FF) continue;
      out.writeCharCode(rune);
    }
    return out.toString().replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  }

  static const Map<String, String> _nameToCode = {
    'germany': 'DE', 'deutschland': 'DE', 'آلمان': 'DE', 'frankfurt': 'DE', 'berlin': 'DE', 'munich': 'DE',
    'netherlands': 'NL', 'holland': 'NL', 'هلند': 'NL', 'amsterdam': 'NL',
    'united states': 'US', 'usa': 'US', 'america': 'US', 'آمریکا': 'US', 'new york': 'US', 'los angeles': 'US', 'dallas': 'US', 'miami': 'US', 'seattle': 'US', 'chicago': 'US', 'ashburn': 'US',
    'united kingdom': 'GB', 'britain': 'GB', 'england': 'GB', 'london': 'GB', 'انگلیس': 'GB', 'بریتانیا': 'GB',
    'france': 'FR', 'paris': 'FR', 'فرانسه': 'FR',
    'finland': 'FI', 'helsinki': 'FI', 'فنلاند': 'FI',
    'sweden': 'SE', 'stockholm': 'SE', 'سوئد': 'SE',
    'switzerland': 'CH', 'zurich': 'CH', 'geneva': 'CH', 'سوئیس': 'CH',
    'singapore': 'SG', 'سنگاپور': 'SG',
    'japan': 'JP', 'tokyo': 'JP', 'osaka': 'JP', 'ژاپن': 'JP',
    'south korea': 'KR', 'korea': 'KR', 'seoul': 'KR', 'کره': 'KR',
    'hong kong': 'HK', 'هنگ کنگ': 'HK',
    'canada': 'CA', 'toronto': 'CA', 'montreal': 'CA', 'vancouver': 'CA', 'کانادا': 'CA',
    'australia': 'AU', 'sydney': 'AU', 'melbourne': 'AU', 'استرالیا': 'AU',
    'turkey': 'TR', 'turkiye': 'TR', 'türkiye': 'TR', 'istanbul': 'TR', 'ترکیه': 'TR',
    'iran': 'IR', 'tehran': 'IR', 'ایران': 'IR',
    'united arab emirates': 'AE', 'uae': 'AE', 'dubai': 'AE', 'امارات': 'AE', 'دبی': 'AE',
    'poland': 'PL', 'warsaw': 'PL', 'لهستان': 'PL',
    'italy': 'IT', 'milan': 'IT', 'rome': 'IT', 'ایتالیا': 'IT',
    'spain': 'ES', 'madrid': 'ES', 'barcelona': 'ES', 'اسپانیا': 'ES',
    'russia': 'RU', 'moscow': 'RU', 'روسیه': 'RU',
    'ukraine': 'UA', 'kyiv': 'UA', 'اوکراین': 'UA',
    'india': 'IN', 'mumbai': 'IN', 'هند': 'IN',
    'brazil': 'BR', 'sao paulo': 'BR', 'برزیل': 'BR',
    'austria': 'AT', 'vienna': 'AT', 'اتریش': 'AT',
    'belgium': 'BE', 'brussels': 'BE', 'بلژیک': 'BE',
    'norway': 'NO', 'oslo': 'NO', 'نروژ': 'NO',
    'denmark': 'DK', 'copenhagen': 'DK', 'دانمارک': 'DK',
    'ireland': 'IE', 'dublin': 'IE', 'ایرلند': 'IE',
    'czech': 'CZ', 'prague': 'CZ', 'چک': 'CZ',
    'romania': 'RO', 'bucharest': 'RO', 'رومانی': 'RO',
    'bulgaria': 'BG', 'sofia': 'BG', 'بلغارستان': 'BG',
    'taiwan': 'TW', 'taipei': 'TW', 'تایوان': 'TW',
    'china': 'CN', 'چین': 'CN',
    'saudi': 'SA', 'عربستان': 'SA',
    'luxembourg': 'LU', 'لوکزامبورگ': 'LU',
    'estonia': 'EE', 'latvia': 'LV', 'lithuania': 'LT',
    'hungary': 'HU', 'budapest': 'HU', 'مجارستان': 'HU',
    'greece': 'GR', 'athens': 'GR', 'یونان': 'GR',
    'portugal': 'PT', 'lisbon': 'PT', 'پرتغال': 'PT',
    'indonesia': 'ID', 'thailand': 'TH', 'vietnam': 'VN', 'malaysia': 'MY',
  };

  static const Map<String, String> _iataToCode = {
    'FRA': 'DE', 'BER': 'DE', 'MUC': 'DE', 'DUS': 'DE',
    'AMS': 'NL', 'RTM': 'NL',
    'HEL': 'FI', 'CDG': 'FR', 'PAR': 'FR', 'MRS': 'FR',
    'ARN': 'SE', 'STO': 'SE', 'ZRH': 'CH', 'GVA': 'CH',
    'SIN': 'SG', 'NRT': 'JP', 'HND': 'JP', 'TYO': 'JP', 'KIX': 'JP',
    'ICN': 'KR', 'HKG': 'HK', 'IST': 'TR', 'LHR': 'GB', 'LON': 'GB',
    'JFK': 'US', 'EWR': 'US', 'LAX': 'US', 'SJC': 'US', 'SFO': 'US',
    'MIA': 'US', 'ORD': 'US', 'DFW': 'US', 'SEA': 'US', 'IAD': 'US',
    'ATL': 'US', 'YYZ': 'CA', 'YUL': 'CA', 'YVR': 'CA',
    'WAW': 'PL', 'MIL': 'IT', 'MXP': 'IT', 'MAD': 'ES', 'BCN': 'ES',
    'VIE': 'AT', 'BRU': 'BE', 'OSL': 'NO', 'CPH': 'DK', 'DUB': 'IE',
    'PRG': 'CZ', 'OTP': 'RO', 'SOF': 'BG', 'DXB': 'AE', 'BOM': 'IN',
    'SYD': 'AU', 'MEL': 'AU', 'GRU': 'BR', 'BUD': 'HU', 'ATH': 'GR',
    'LIS': 'PT', 'LUX': 'LU', 'TPE': 'TW', 'KUL': 'MY', 'BKK': 'TH',
  };

  static const Set<String> _supportedCodes = {
    'DE', 'NL', 'US', 'GB', 'UK', 'FR', 'FI', 'SE', 'CH', 'SG', 'JP', 'KR',
    'HK', 'CA', 'AU', 'TR', 'IR', 'AE', 'PL', 'IT', 'ES', 'RU', 'UA', 'IN',
    'BR', 'AT', 'BE', 'NO', 'DK', 'IE', 'CZ', 'RO', 'BG', 'TW', 'CN', 'SA',
    'LU', 'EE', 'LV', 'LT', 'HU', 'GR', 'PT', 'ID', 'TH', 'VN', 'MY', 'IL',
  };

  @override
  Widget build(BuildContext context) {
    final code = normalize(countryCode);
    final scheme = Theme.of(context).colorScheme;
    final hasFlag = code.isNotEmpty && hasVectorFlag(code);

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.55),
          width: 0.65,
        ),
        color: hasFlag
            ? Colors.transparent
            : scheme.surfaceContainerHighest.withValues(alpha: 0.85),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular((borderRadius - 0.5).clamp(1, 20)),
        child: hasFlag
            ? CustomPaint(
                size: Size(width, height),
                painter: _VectorFlagPainter(code),
              )
            : (showMonogramForUnknown && code.isNotEmpty
                  ? Center(
                      child: Text(
                        code,
                        style: TextStyle(
                          fontSize: (height * 0.54).clamp(7.5, 11.0),
                          fontWeight: FontWeight.w900,
                          color: scheme.onSurfaceVariant,
                          letterSpacing: 0.2,
                          height: 1,
                        ),
                      ),
                    )
                  : CustomPaint(
                      size: Size(width, height),
                      painter: _VectorGlobePainter(scheme.primary),
                    )),
      ),
    );
  }
}

class _VectorGlobePainter extends CustomPainter {
  final Color color;
  const _VectorGlobePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = math.min(size.width, size.height) * 0.36;
    final stroke = Paint()
      ..color = color.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = (r * 0.22).clamp(0.8, 1.4);

    canvas.drawCircle(Offset(cx, cy), r, stroke);
    canvas.drawLine(Offset(cx - r, cy), Offset(cx + r, cy), stroke);
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, cy), width: r * 1.05, height: r * 2),
      stroke,
    );
  }

  @override
  bool shouldRepaint(_VectorGlobePainter oldDelegate) =>
      oldDelegate.color != color;
}

class _VectorFlagPainter extends CustomPainter {
  final String code;
  const _VectorFlagPainter(this.code);

  void _hStripes(Canvas canvas, Size s, List<Color> colors, [List<double>? weights]) {
    final total = weights == null
        ? colors.length.toDouble()
        : weights.fold<double>(0, (a, b) => a + b);
    double y = 0;
    for (var i = 0; i < colors.length; i++) {
      final h = s.height * ((weights?[i] ?? 1.0) / total);
      canvas.drawRect(
        Rect.fromLTWH(0, y, s.width, h + 0.5),
        Paint()..color = colors[i],
      );
      y += h;
    }
  }

  void _vStripes(Canvas canvas, Size s, List<Color> colors, [List<double>? weights]) {
    final total = weights == null
        ? colors.length.toDouble()
        : weights.fold<double>(0, (a, b) => a + b);
    double x = 0;
    for (var i = 0; i < colors.length; i++) {
      final w = s.width * ((weights?[i] ?? 1.0) / total);
      canvas.drawRect(
        Rect.fromLTWH(x, 0, w + 0.5, s.height),
        Paint()..color = colors[i],
      );
      x += w;
    }
  }

  void _nordicCross(
    Canvas canvas,
    Size s,
    Color bg,
    Color cross, {
    Color? innerCross,
  }) {
    canvas.drawRect(Offset.zero & s, Paint()..color = bg);
    final cx = s.width * 0.34;
    final cy = s.height * 0.5;
    final thick = s.height * 0.24;
    final p = Paint()..color = cross;
    canvas.drawRect(Rect.fromLTWH(cx - thick / 2, 0, thick, s.height), p);
    canvas.drawRect(Rect.fromLTWH(0, cy - thick / 2, s.width, thick), p);
    if (innerCross != null) {
      final t2 = thick * 0.54;
      final p2 = Paint()..color = innerCross;
      canvas.drawRect(Rect.fromLTWH(cx - t2 / 2, 0, t2, s.height), p2);
      canvas.drawRect(Rect.fromLTWH(0, cy - t2 / 2, s.width, t2), p2);
    }
  }

  void _star(Canvas canvas, Offset c, double r, Color color) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final angle = -math.pi / 2 + i * math.pi / 5;
      final rad = i.isEven ? r : r * 0.42;
      final pt = Offset(c.dx + math.cos(angle) * rad, c.dy + math.sin(angle) * rad);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  void paint(Canvas canvas, Size s) {
    const red = Color(0xFFD80027);
    const darkRed = Color(0xFFA51931);
    const white = Color(0xFFFFFFFF);
    const blue = Color(0xFF0052B4);
    const navy = Color(0xFF012169);
    const sky = Color(0xFF0072CE);
    const green = Color(0xFF007A3D);
    const emerald = Color(0xFF239F40);
    const yellow = Color(0xFFFFDA44);
    const gold = Color(0xFFFFCE00);
    const black = Color(0xFF15171A);
    const orange = Color(0xFFFF9933);

    switch (code) {
      case 'DE':
        _hStripes(canvas, s, [black, const Color(0xFFDD0000), gold]);
      case 'NL':
        _hStripes(canvas, s, [const Color(0xFFAE1C28), white, const Color(0xFF21468B)]);
      case 'LU':
        _hStripes(canvas, s, [const Color(0xFFED2939), white, const Color(0xFF00A1DE)]);
      case 'FR':
        _vStripes(canvas, s, [const Color(0xFF002395), white, const Color(0xFFED2939)]);
      case 'IT':
        _vStripes(canvas, s, [const Color(0xFF009246), white, const Color(0xFFCE2B37)]);
      case 'BE':
        _vStripes(canvas, s, [black, yellow, red]);
      case 'IE':
        _vStripes(canvas, s, [const Color(0xFF169B62), white, const Color(0xFFFF883E)]);
      case 'RO':
        _vStripes(canvas, s, [const Color(0xFF002B7F), yellow, red]);
      case 'RU':
        _hStripes(canvas, s, [white, blue, red]);
      case 'UA':
        _hStripes(canvas, s, [const Color(0xFF0057B7), const Color(0xFFFFD700)]);
      case 'PL':
        _hStripes(canvas, s, [white, const Color(0xFFDC143C)]);
      case 'ID':
        _hStripes(canvas, s, [red, white]);
      case 'AT':
        _hStripes(canvas, s, [const Color(0xFFED2939), white, const Color(0xFFED2939)]);
      case 'HU':
        _hStripes(canvas, s, [const Color(0xFFCD2A3E), white, const Color(0xFF436F4D)]);
      case 'BG':
        _hStripes(canvas, s, [white, const Color(0xFF00966E), const Color(0xFFD62612)]);
      case 'EE':
        _hStripes(canvas, s, [sky, black, white]);
      case 'LT':
        _hStripes(canvas, s, [const Color(0xFFFDB913), const Color(0xFF006A44), const Color(0xFFC1272D)]);
      case 'LV':
        _hStripes(canvas, s, [const Color(0xFF9E3039), white, const Color(0xFF9E3039)], [2, 1, 2]);
      case 'ES':
        _hStripes(canvas, s, [const Color(0xFFAA151B), const Color(0xFFF1BF00), const Color(0xFFAA151B)], [1, 2, 1]);
      case 'TH':
        _hStripes(canvas, s, [darkRed, white, const Color(0xFF2D2A4A), white, darkRed], [1, 1, 2, 1, 1]);
      case 'FI':
        _nordicCross(canvas, s, white, const Color(0xFF003580));
      case 'SE':
        _nordicCross(canvas, s, const Color(0xFF006AA7), const Color(0xFFFECC00));
      case 'DK':
        _nordicCross(canvas, s, const Color(0xFFC8102E), white);
      case 'NO':
        _nordicCross(canvas, s, const Color(0xFFBA0C2F), white, innerCross: const Color(0xFF00205B));
      case 'CH':
        canvas.drawRect(Offset.zero & s, Paint()..color = red);
        final cw = s.height * 0.2;
        final cl = s.height * 0.56;
        final cx = s.width / 2;
        final cy = s.height / 2;
        canvas.drawRect(Rect.fromCenter(center: Offset(cx, cy), width: cl, height: cw), Paint()..color = white);
        canvas.drawRect(Rect.fromCenter(center: Offset(cx, cy), width: cw, height: cl), Paint()..color = white);
      case 'JP':
        canvas.drawRect(Offset.zero & s, Paint()..color = white);
        canvas.drawCircle(
          Offset(s.width / 2, s.height / 2),
          s.height * 0.29,
          Paint()..color = const Color(0xFFBC002D),
        );
      case 'KR':
        canvas.drawRect(Offset.zero & s, Paint()..color = white);
        final r = s.height * 0.26;
        final c = Offset(s.width / 2, s.height / 2);
        canvas.drawArc(Rect.fromCircle(center: c, radius: r), math.pi, math.pi, true, Paint()..color = const Color(0xFFCD2E3A));
        canvas.drawArc(Rect.fromCircle(center: c, radius: r), 0, math.pi, true, Paint()..color = const Color(0xFF0047A0));
      case 'TR':
        canvas.drawRect(Offset.zero & s, Paint()..color = const Color(0xFFE30A17));
        final c = Offset(s.width * 0.42, s.height / 2);
        canvas.drawCircle(c, s.height * 0.26, Paint()..color = white);
        canvas.drawCircle(
          Offset(c.dx + s.height * 0.08, c.dy),
          s.height * 0.21,
          Paint()..color = const Color(0xFFE30A17),
        );
        _star(canvas, Offset(s.width * 0.64, s.height / 2), s.height * 0.13, white);
      case 'IR':
        _hStripes(canvas, s, [emerald, white, const Color(0xFFDA0000)]);
        canvas.drawCircle(
          Offset(s.width / 2, s.height / 2),
          s.height * 0.11,
          Paint()..color = const Color(0xFFDA0000),
        );
      case 'IN':
        _hStripes(canvas, s, [orange, white, const Color(0xFF138808)]);
        canvas.drawCircle(
          Offset(s.width / 2, s.height / 2),
          s.height * 0.12,
          Paint()
            ..color = const Color(0xFF000080)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0,
        );
      case 'AE':
        _hStripes(canvas, s, [green, white, black]);
        canvas.drawRect(Rect.fromLTWH(0, 0, s.width * 0.28, s.height), Paint()..color = red);
      case 'SA':
        canvas.drawRect(Offset.zero & s, Paint()..color = const Color(0xFF006C35));
        canvas.drawRect(
          Rect.fromCenter(center: Offset(s.width / 2, s.height * 0.64), width: s.width * 0.52, height: s.height * 0.08),
          Paint()..color = white,
        );
        canvas.drawRect(
          Rect.fromCenter(center: Offset(s.width / 2, s.height * 0.42), width: s.width * 0.46, height: s.height * 0.14),
          Paint()..color = white.withValues(alpha: 0.9),
        );
      case 'SG':
        _hStripes(canvas, s, [const Color(0xFFEF3340), white]);
        final c = Offset(s.width * 0.24, s.height * 0.25);
        canvas.drawCircle(c, s.height * 0.16, Paint()..color = white);
        canvas.drawCircle(Offset(c.dx + s.height * 0.06, c.dy), s.height * 0.14, Paint()..color = const Color(0xFFEF3340));
      case 'HK':
        canvas.drawRect(Offset.zero & s, Paint()..color = const Color(0xFFDE2910));
        _star(canvas, Offset(s.width / 2, s.height / 2), s.height * 0.24, white);
      case 'CN':
        canvas.drawRect(Offset.zero & s, Paint()..color = const Color(0xFFDE2910));
        _star(canvas, Offset(s.width * 0.22, s.height * 0.30), s.height * 0.16, yellow);
      case 'VN':
        canvas.drawRect(Offset.zero & s, Paint()..color = const Color(0xFFDA251D));
        _star(canvas, Offset(s.width / 2, s.height / 2), s.height * 0.26, yellow);
      case 'TW':
        canvas.drawRect(Offset.zero & s, Paint()..color = const Color(0xFFFE0000));
        canvas.drawRect(Rect.fromLTWH(0, 0, s.width * 0.5, s.height * 0.5), Paint()..color = const Color(0xFF000095));
        canvas.drawCircle(Offset(s.width * 0.25, s.height * 0.25), s.height * 0.13, Paint()..color = white);
      case 'CA':
        _vStripes(canvas, s, [red, white, red], [1, 2, 1]);
        _star(canvas, Offset(s.width / 2, s.height / 2), s.height * 0.22, red);
      case 'US':
        for (var i = 0; i < 7; i++) {
          final h = s.height / 7;
          canvas.drawRect(
            Rect.fromLTWH(0, i * h, s.width, h + 0.4),
            Paint()..color = i.isEven ? const Color(0xFFB22234) : white,
          );
        }
        canvas.drawRect(
          Rect.fromLTWH(0, 0, s.width * 0.44, s.height * 0.56),
          Paint()..color = const Color(0xFF3C3B6E),
        );
        for (var r = 0; r < 3; r++) {
          for (var c = 0; c < 4; c++) {
            canvas.drawCircle(
              Offset(s.width * (0.08 + c * 0.095), s.height * (0.12 + r * 0.16)),
              s.height * 0.035,
              Paint()..color = white,
            );
          }
        }
      case 'GB' || 'UK':
        canvas.drawRect(Offset.zero & s, Paint()..color = navy);
        final diagWhite = Paint()
          ..color = white
          ..strokeWidth = s.height * 0.20;
        final diagRed = Paint()
          ..color = const Color(0xFFC8102E)
          ..strokeWidth = s.height * 0.09;
        canvas.drawLine(Offset.zero, Offset(s.width, s.height), diagWhite);
        canvas.drawLine(Offset(s.width, 0), Offset(0, s.height), diagWhite);
        canvas.drawLine(Offset.zero, Offset(s.width, s.height), diagRed);
        canvas.drawLine(Offset(s.width, 0), Offset(0, s.height), diagRed);
        final cw = s.height * 0.28;
        final cr = s.height * 0.16;
        canvas.drawRect(Rect.fromCenter(center: Offset(s.width / 2, s.height / 2), width: s.width, height: cw), Paint()..color = white);
        canvas.drawRect(Rect.fromCenter(center: Offset(s.width / 2, s.height / 2), width: cw, height: s.height), Paint()..color = white);
        canvas.drawRect(Rect.fromCenter(center: Offset(s.width / 2, s.height / 2), width: s.width, height: cr), Paint()..color = const Color(0xFFC8102E));
        canvas.drawRect(Rect.fromCenter(center: Offset(s.width / 2, s.height / 2), width: cr, height: s.height), Paint()..color = const Color(0xFFC8102E));
      case 'AU':
        canvas.drawRect(Offset.zero & s, Paint()..color = navy);
        canvas.drawRect(Rect.fromLTWH(0, 0, s.width * 0.46, s.height * 0.48), Paint()..color = const Color(0xFFC8102E));
        canvas.drawRect(Rect.fromLTWH(0, s.height * 0.18, s.width * 0.46, s.height * 0.12), Paint()..color = white);
        canvas.drawRect(Rect.fromLTWH(s.width * 0.18, 0, s.width * 0.10, s.height * 0.48), Paint()..color = white);
        _star(canvas, Offset(s.width * 0.72, s.height * 0.35), s.height * 0.09, white);
        _star(canvas, Offset(s.width * 0.78, s.height * 0.68), s.height * 0.11, white);
        _star(canvas, Offset(s.width * 0.23, s.height * 0.72), s.height * 0.11, white);
      case 'CZ':
        _hStripes(canvas, s, [white, red]);
        final tri = Path()
          ..moveTo(0, 0)
          ..lineTo(s.width * 0.48, s.height / 2)
          ..lineTo(0, s.height)
          ..close();
        canvas.drawPath(tri, Paint()..color = const Color(0xFF11457E));
      case 'BR':
        canvas.drawRect(Offset.zero & s, Paint()..color = const Color(0xFF009C3B));
        final diamond = Path()
          ..moveTo(s.width / 2, s.height * 0.14)
          ..lineTo(s.width * 0.86, s.height / 2)
          ..lineTo(s.width / 2, s.height * 0.86)
          ..lineTo(s.width * 0.14, s.height / 2)
          ..close();
        canvas.drawPath(diamond, Paint()..color = const Color(0xFFFFDF00));
        canvas.drawCircle(Offset(s.width / 2, s.height / 2), s.height * 0.18, Paint()..color = const Color(0xFF002776));
      case 'PT':
        _vStripes(canvas, s, [const Color(0xFF006600), red], [2, 3]);
        canvas.drawCircle(Offset(s.width * 0.4, s.height / 2), s.height * 0.16, Paint()..color = yellow);
      case 'GR':
        for (var i = 0; i < 9; i++) {
          final h = s.height / 9;
          canvas.drawRect(
            Rect.fromLTWH(0, i * h, s.width, h + 0.4),
            Paint()..color = i.isEven ? const Color(0xFF0D5EAF) : white,
          );
        }
        canvas.drawRect(Rect.fromLTWH(0, 0, s.width * 0.4, s.height * 0.56), Paint()..color = const Color(0xFF0D5EAF));
        canvas.drawRect(Rect.fromLTWH(s.width * 0.16, 0, s.width * 0.08, s.height * 0.56), Paint()..color = white);
        canvas.drawRect(Rect.fromLTWH(0, s.height * 0.22, s.width * 0.4, s.height * 0.12), Paint()..color = white);
      case 'MY':
        for (var i = 0; i < 7; i++) {
          final h = s.height / 7;
          canvas.drawRect(Rect.fromLTWH(0, i * h, s.width, h + 0.4), Paint()..color = i.isEven ? const Color(0xFFCC0001) : white);
        }
        canvas.drawRect(Rect.fromLTWH(0, 0, s.width * 0.48, s.height * 0.56), Paint()..color = const Color(0xFF010066));
        canvas.drawCircle(Offset(s.width * 0.22, s.height * 0.28), s.height * 0.13, Paint()..color = yellow);
      case 'IL':
        canvas.drawRect(Offset.zero & s, Paint()..color = white);
        canvas.drawRect(Rect.fromLTWH(0, s.height * 0.14, s.width, s.height * 0.14), Paint()..color = blue);
        canvas.drawRect(Rect.fromLTWH(0, s.height * 0.72, s.width, s.height * 0.14), Paint()..color = blue);
        _star(canvas, Offset(s.width / 2, s.height / 2), s.height * 0.16, blue);
      default:
        canvas.drawRect(Offset.zero & s, Paint()..color = const Color(0xFF2B3540));
    }
  }

  @override
  bool shouldRepaint(_VectorFlagPainter oldDelegate) => oldDelegate.code != code;
}
