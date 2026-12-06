import 'dart:math' as math;

const List<String> kMassConcentrationUnits = [
  'pg/mL',
  'ng/mL',
  'ng/dL',
  'µg/mL',
  'mg/L',
  'mg/dL',
];

String normalizeDoseUnitKey(String unit) =>
    unit.trim().toLowerCase().replaceAll('μ', 'µ');

String normalizeUnitKey(String unit) =>
    unit.trim().toLowerCase().replaceAll('μ', 'µ');

double doseToMg(
  double amount,
  String unit, {
  double densityGPerMl = 1.0,
  double weightKg = 60.0,
}) {
  final u = normalizeDoseUnitKey(unit);
  if (u == 'mg/kg' || u.startsWith('mg/kg ')) return amount * weightKg;
  if (u == 'µg/kg' || u == 'ug/kg' || u == 'mcg/kg') {
    return (amount * weightKg) / 1000.0;
  }
  if (u == 'µg/d' || u == 'ug/d' || u == 'µg/day' || u == 'ug/day') {
    return amount / 1000.0;
  }
  if (u == 'g') return amount * 1000.0;
  if (u == 'mg' || u.startsWith('mg ')) return amount;
  if (u == 'µg' || u == 'ug' || u == 'mcg') return amount / 1000.0;
  if (u == 'ng') return amount / 1000000.0;
  if (u == 'pg') return amount / 1000000000.0;
  if (u == 'ml') return amount * densityGPerMl * 1000.0;
  return amount;
}

double mgToDoseUnit(
  double amountMg,
  String unit, {
  double densityGPerMl = 1.0,
  double weightKg = 60.0,
}) {
  final u = normalizeDoseUnitKey(unit);
  if (u == 'mg/kg' || u.startsWith('mg/kg ')) {
    return weightKg > 0 ? amountMg / weightKg : amountMg;
  }
  if (u == 'µg/kg' || u == 'ug/kg' || u == 'mcg/kg') {
    return weightKg > 0 ? (amountMg * 1000.0) / weightKg : amountMg * 1000.0;
  }
  if (u == 'µg/d' || u == 'ug/d' || u == 'µg/day' || u == 'ug/day') {
    return amountMg * 1000.0;
  }
  if (u == 'g') return amountMg / 1000.0;
  if (u == 'mg' || u.startsWith('mg ')) return amountMg;
  if (u == 'µg' || u == 'ug' || u == 'mcg') return amountMg * 1000.0;
  if (u == 'ng') return amountMg * 1000000.0;
  if (u == 'pg') return amountMg * 1000000000.0;
  if (u == 'ml') return amountMg / (densityGPerMl * 1000.0);
  return amountMg;
}

double mgPerMlToUnitFactor(String unit, [double molecularWeight = 0]) {
  final u = normalizeUnitKey(unit);
  switch (u) {
    case 'pg/ml':
      return 1e9;
    case 'ng/ml':
      return 1e6;
    case 'ng/dl':
      return 1e8;
    case 'µg/ml':
    case 'ug/ml':
    case 'mg/l':
      return 1e3;
    case 'mg/dl':
      return 1e2;
    case 'g/l':
      return 1.0;
    case '% bac':
    case '%bac':
    case 'bac':
      return 0.1;
    case 'µg/l':
    case 'ug/l':
      return 1e6;
    case 'ng/l':
      return 1e9;
    case 'pmol/l':
      return molecularWeight > 0 ? 1e12 / molecularWeight : 1e9;
    case 'nmol/l':
      return molecularWeight > 0 ? 1e9 / molecularWeight : 1e6;
    case 'µmol/l':
    case 'umol/l':
      return molecularWeight > 0 ? 1e6 / molecularWeight : 1e3;
    default:
      return 1e3;
  }
}

double convertConcentration(
  double value,
  String fromUnit,
  String toUnit, [
  double molecularWeight = 0,
]) {
  if (!value.isFinite) return 0;
  final fromKey = normalizeUnitKey(fromUnit);
  final toKey = normalizeUnitKey(toUnit);
  if (fromKey == toKey) return value;

  final mw = molecularWeight > 0 ? molecularWeight : 272.38;
  final fromFactor = mgPerMlToUnitFactor(fromKey, mw);
  final toFactor = mgPerMlToUnitFactor(toKey, mw);
  if (fromFactor <= 0) return value;
  return (value / fromFactor) * toFactor;
}

({String unit, double factor}) autoPickConcentrationUnit(
  double peakInNative,
  String nativeUnit, {
  double? targetMax,
}) {
  final nativeKey = normalizeUnitKey(nativeUnit);
  final safeNative = kMassConcentrationUnits.firstWhere(
    (u) => normalizeUnitKey(u) == nativeKey,
    orElse: () => 'mg/L',
  );
  if (!peakInNative.isFinite || peakInNative <= 0) {
    return (unit: safeNative, factor: 1.0);
  }

  if (targetMax == null) {
    if (safeNative == 'ng/dL' && peakInNative >= 1 && peakInNative < 10000) {
      return (unit: 'ng/dL', factor: 1.0);
    }
    if (safeNative == 'mg/dL' && peakInNative >= 0.5 && peakInNative < 2000) {
      return (unit: 'mg/dL', factor: 1.0);
    }
  }

  // Exclude ng/dL (and mg/dL / µg/mL) from automatic conversion targets unless
  // the substance's own native unit is already that unit (e.g. Testosterone in ng/dL).
  final candidates = <String>[
    'pg/mL',
    'ng/mL',
    'mg/L',
    if (safeNative == 'ng/dL' ||
        safeNative == 'mg/dL' ||
        safeNative == 'µg/mL')
      safeNative,
  ];
  if (targetMax != null && targetMax > 0) {
    final maxAllowedScaled = targetMax * 2.0;
    ({String unit, double factor, double score})? best;
    ({String unit, double factor, double scaled})? smallestOver;
    for (final u in candidates) {
      final factor = convertConcentration(1, safeNative, u);
      final scaled = peakInNative * factor;
      if (scaled <= 0) continue;
      if (scaled > maxAllowedScaled) {
        if (smallestOver == null || scaled < smallestOver.scaled) {
          smallestOver = (unit: u, factor: factor, scaled: scaled);
        }
        continue;
      }
      final ratio = scaled / targetMax;
      final inRange = ratio >= 0.05 && ratio <= 1.2;
      final dist =
          (math.log(math.max(ratio, 1e-9)) / math.ln10 -
                  math.log(0.45) / math.ln10)
              .abs();
      final score = (inRange ? 0.0 : 10.0) + dist;
      if (best == null || score < best.score) {
        best = (unit: u, factor: factor, score: score);
      }
    }
    if (best != null) return (unit: best.unit, factor: best.factor);
    if (smallestOver != null) {
      return (unit: smallestOver.unit, factor: smallestOver.factor);
    }
  }

  for (final u in const ['pg/mL', 'ng/mL', 'mg/L']) {
    final factor = convertConcentration(1, safeNative, u);
    final scaled = peakInNative * factor;
    if (scaled >= 1 && scaled < 1000) {
      return (unit: u, factor: factor);
    }
  }

  final mgFactor = convertConcentration(1, safeNative, 'mg/L');
  if (peakInNative * mgFactor >= 1000) {
    return (unit: 'mg/L', factor: mgFactor);
  }
  final pgFactor = convertConcentration(1, safeNative, 'pg/mL');
  return (unit: 'pg/mL', factor: pgFactor);
}

String formatConcentration(double value, String nativeUnit) {
  final fallbackUnit = nativeUnit.isNotEmpty ? nativeUnit : 'mg/L';
  if (!value.isFinite || value <= 0) {
    return '0 $fallbackUnit';
  }
  final picked = autoPickConcentrationUnit(value, nativeUnit);
  final scaled = value * picked.factor;
  if (!scaled.isFinite || scaled < 0.0005) {
    return '0 $fallbackUnit';
  }
  final formatted = scaled >= 100
      ? scaled.toStringAsFixed(1)
      : scaled >= 10
      ? scaled.toStringAsFixed(1)
      : scaled >= 1
      ? scaled.toStringAsFixed(2)
      : scaled.toStringAsFixed(3);
  return '$formatted ${picked.unit}';
}

String formatDoseAmount(double amount) {
  if (!amount.isFinite) return '0';
  if ((amount - amount.roundToDouble()).abs() < 1e-6) {
    return '${amount.round()}';
  }
  final s = amount >= 10
      ? amount.toStringAsFixed(2)
      : amount.toStringAsFixed(3);
  return s.replaceFirst(RegExp(r'\.?0+$'), '');
}
