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

/// Dose-unit conversion, strict by design.
///
/// [doseToMg] / [mgToDoseUnit] throw [ArgumentError] for any unit they
/// cannot convert exactly, instead of the historical silent fallback that
/// treated every unknown unit (`µg/h`, `IU`, `seeds`, a typo, ...) as `mg`
/// and mis-scaled doses by orders of magnitude. Callers that must degrade
/// gracefully on dataset units without a mass equivalent use
/// [tryDoseToMg] / [tryMgToDoseUnit] and handle the `null` explicitly.
///
/// Recognized units:
/// - mass: `mg` (incl. qualified forms such as `mg THC`, `mg extract`),
///   `g`, `kg`, `µg`/`ug`/`mcg`, `ng`, `pg`;
/// - volume: `mL`, `L` (via `densityGPerMl`);
/// - weight-normalized: `mg/kg`, `µg/kg`, `g/kg` (via `weightKg`);
/// - daily totals: `mg/day`, `µg/day`, `g/day` (and `/d` spellings).
///   These convert to the mass **per day**; the result is a daily total,
///   not a single dose, and must not be fed to a single-dose model as-is;
/// - rates: `µg/h`, `mg/h` (and `/hr`, `/hour` spellings). A rate is not
///   an amount: conversion requires `durationH` (e.g. patch wear time)
///   and throws without it;
/// - `IU`: an activity unit with no universal mass equivalent. Conversion
///   requires the drug-specific `iuPotencyMgPerIu` (mg per IU, e.g. from
///   `parameters['iu_potency_mg_per_iu']`) and throws without it.
double? _doseUnitMgFactor(
  String unit, {
  required double densityGPerMl,
  required double weightKg,
  double? iuPotencyMgPerIu,
  double? durationH,
}) {
  final u = normalizeDoseUnitKey(unit);
  // Qualified mass units name the moiety/extract being weighed
  // (`mg THC`, `mg DMT`, `mg extract`); the mass itself is still mg.
  if (u == 'mg' || u.startsWith('mg ')) return 1.0;
  if (u == 'g' || u.startsWith('g ')) return 1000.0;
  if (u == 'kg') return 1000000.0;
  if (u == 'µg' || u == 'ug' || u == 'mcg' || u.startsWith('µg ')) {
    return 0.001;
  }
  if (u == 'ng') return 0.000001;
  if (u == 'pg') return 0.000000001;
  if (u == 'ml' || u == 'l') {
    if (!densityGPerMl.isFinite || densityGPerMl <= 0) return null;
    return (u == 'ml' ? 1.0 : 1000.0) * densityGPerMl * 1000.0;
  }
  if (u == 'iu' || u == 'i.u.') {
    if (iuPotencyMgPerIu == null ||
        !iuPotencyMgPerIu.isFinite ||
        iuPotencyMgPerIu <= 0) {
      return null;
    }
    return iuPotencyMgPerIu;
  }
  final slash = u.indexOf('/');
  if (slash > 0) {
    final numerator = u.substring(0, slash).trim();
    final denominator = u.substring(slash + 1).trim();
    final massFactor = _doseUnitMgFactor(
      numerator,
      densityGPerMl: densityGPerMl,
      weightKg: weightKg,
      iuPotencyMgPerIu: iuPotencyMgPerIu,
    );
    if (massFactor == null) return null;
    switch (denominator) {
      case 'kg':
      case 'kg/day':
      case 'kg/d':
        if (!weightKg.isFinite || weightKg <= 0) return null;
        return massFactor * weightKg;
      case 'd':
      case 'day':
        // Daily total: mg per day (see doc comment above).
        return massFactor;
      case 'h':
      case 'hr':
      case 'hour':
        if (durationH == null || !durationH.isFinite || durationH <= 0) {
          return null;
        }
        return massFactor * durationH;
      default:
        return null;
    }
  }
  return null;
}

String _doseUnitErrorMessage(String unit) {
  final u = normalizeDoseUnitKey(unit);
  if (u == 'iu' || u == 'i.u.') {
    return 'IU has no universal mass equivalent; supply the drug-specific '
        'iuPotencyMgPerIu (mg per IU) to convert "$unit".';
  }
  if (u.endsWith('/h') || u.endsWith('/hr') || u.endsWith('/hour')) {
    return '"$unit" is a delivery rate, not an amount; supply durationH '
        '(e.g. patch wear time) to convert it to a mass.';
  }
  if (u.isEmpty) return 'Dose unit must not be empty.';
  return 'Unrecognized dose unit "$unit"; refusing to assume mg.';
}

/// Converts [amount] in [unit] to mg. Throws [ArgumentError] when the
/// unit is unknown or needs context that was not supplied (IU potency,
/// rate duration, body weight, density). See the section doc above.
double doseToMg(
  double amount,
  String unit, {
  double densityGPerMl = 1.0,
  double weightKg = 60.0,
  double? iuPotencyMgPerIu,
  double? durationH,
}) {
  final factor = _doseUnitMgFactor(
    unit,
    densityGPerMl: densityGPerMl,
    weightKg: weightKg,
    iuPotencyMgPerIu: iuPotencyMgPerIu,
    durationH: durationH,
  );
  if (factor == null) {
    throw ArgumentError.value(unit, 'unit', _doseUnitErrorMessage(unit));
  }
  return amount * factor;
}

/// Non-throwing [doseToMg]: `null` when the unit cannot be converted
/// with the context supplied.
double? tryDoseToMg(
  double amount,
  String unit, {
  double densityGPerMl = 1.0,
  double weightKg = 60.0,
  double? iuPotencyMgPerIu,
  double? durationH,
}) {
  final factor = _doseUnitMgFactor(
    unit,
    densityGPerMl: densityGPerMl,
    weightKg: weightKg,
    iuPotencyMgPerIu: iuPotencyMgPerIu,
    durationH: durationH,
  );
  return factor == null ? null : amount * factor;
}

/// Converts [amountMg] mg into [unit]; the exact inverse of [doseToMg],
/// with the same strictness (unknown / context-less units throw).
double mgToDoseUnit(
  double amountMg,
  String unit, {
  double densityGPerMl = 1.0,
  double weightKg = 60.0,
  double? iuPotencyMgPerIu,
  double? durationH,
}) {
  final factor = _doseUnitMgFactor(
    unit,
    densityGPerMl: densityGPerMl,
    weightKg: weightKg,
    iuPotencyMgPerIu: iuPotencyMgPerIu,
    durationH: durationH,
  );
  if (factor == null || factor <= 0) {
    throw ArgumentError.value(unit, 'unit', _doseUnitErrorMessage(unit));
  }
  return amountMg / factor;
}

/// Non-throwing [mgToDoseUnit]: `null` when the unit cannot be converted
/// with the context supplied.
double? tryMgToDoseUnit(
  double amountMg,
  String unit, {
  double densityGPerMl = 1.0,
  double weightKg = 60.0,
  double? iuPotencyMgPerIu,
  double? durationH,
}) {
  final factor = _doseUnitMgFactor(
    unit,
    densityGPerMl: densityGPerMl,
    weightKg: weightKg,
    iuPotencyMgPerIu: iuPotencyMgPerIu,
    durationH: durationH,
  );
  return (factor == null || factor <= 0) ? null : amountMg / factor;
}

/// True when [unit] is a delivery-rate unit (`µg/h`, `mg/hr`, ...) that
/// needs a duration context to become an amount.
bool isDoseRateUnit(String unit) {
  final u = normalizeDoseUnitKey(unit);
  return u.endsWith('/h') || u.endsWith('/hr') || u.endsWith('/hour');
}

/// True when [unit] is a daily-total unit (`mg/day`, `µg/d`, ...).
bool isDailyDoseUnit(String unit) {
  final u = normalizeDoseUnitKey(unit);
  return u.endsWith('/d') || u.endsWith('/day');
}

/// Returns `true` when [unit] is a molar concentration unit (`pmol/L`,
/// `nmol/L`, `µmol/L`, `umol/L`, `mmol/L`, or `mol/L`).
bool isMolarConcentrationUnit(String unit) {
  switch (normalizeUnitKey(unit)) {
    case 'pmol/l':
    case 'nmol/l':
    case 'µmol/l':
    case 'umol/l':
    case 'mmol/l':
    case 'mol/l':
      return true;
    default:
      return false;
  }
}

double? _molarScalePerMolPerL(String normalizedUnit) {
  switch (normalizedUnit) {
    case 'pmol/l':
      return 1e12;
    case 'nmol/l':
      return 1e9;
    case 'µmol/l':
    case 'umol/l':
      return 1e6;
    case 'mmol/l':
      return 1e3;
    case 'mol/l':
      return 1.0;
    default:
      return null;
  }
}

/// Returns the multiplicative factor converting `mg/mL` to [unit], or `null`
/// when [unit] is unrecognized or requires a positive [molecularWeight] (g/mol)
/// that was not supplied.
double? tryMgPerMlToUnitFactor(String unit, [double molecularWeight = 0]) {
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
    case 'mg/ml':
    case 'g/l':
      return 1.0;
    case 'g/dl':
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
    case 'nmol/l':
    case 'µmol/l':
    case 'umol/l':
    case 'mmol/l':
    case 'mol/l':
      if (!molecularWeight.isFinite || molecularWeight <= 0) return null;
      return _molarScalePerMolPerL(u)! / molecularWeight;
    default:
      return null;
  }
}

/// Strict variant of [tryMgPerMlToUnitFactor]: throws [ArgumentError] for an
/// unrecognized [unit] (including blank) or a molar [unit] without a positive
/// finite [molecularWeight], instead of silently assuming `mg/L` (or
/// MW = 1000 g/mol) and mis-scaling concentrations by orders of magnitude.
/// Callers that accept an omitted display unit must normalize it to an
/// explicit unit (e.g. `mg/L`) before calling.
double mgPerMlToUnitFactor(String unit, [double molecularWeight = 0]) {
  final exact = tryMgPerMlToUnitFactor(unit, molecularWeight);
  if (exact != null) return exact;
  if (isMolarConcentrationUnit(unit)) {
    throw ArgumentError.value(
      molecularWeight,
      'molecularWeight',
      'Positive molecularWeight (g/mol) is required for molar concentration '
          'unit "$unit".',
    );
  }
  throw ArgumentError.value(
    unit,
    'unit',
    'Unrecognized concentration unit "$unit".',
  );
}

/// Attempts to convert concentration [value] from [fromUnit] to [toUnit].
///
/// Returns `null` when either unit is unrecognized, or when converting between
/// a mass unit and a molar unit without a positive finite [molecularWeight]
/// (g/mol), preventing silent 1000x fallbacks on unknown units.
double? tryConvertConcentration(
  double value,
  String fromUnit,
  String toUnit, [
  double molecularWeight = 0,
]) {
  if (!value.isFinite) return 0.0;
  final fromKey = normalizeUnitKey(fromUnit);
  final toKey = normalizeUnitKey(toUnit);
  if (fromKey == toKey) return value;

  final fromMolar = _molarScalePerMolPerL(fromKey);
  final toMolar = _molarScalePerMolPerL(toKey);

  // Pure molar <-> molar conversion does not require molecular weight.
  if (fromMolar != null && toMolar != null) {
    return (value / fromMolar) * toMolar;
  }

  // Crossing between mass and molar units strictly requires a positive MW.
  if ((fromMolar != null) != (toMolar != null)) {
    if (!molecularWeight.isFinite || molecularWeight <= 0) {
      return null;
    }
    final fromFactor = tryMgPerMlToUnitFactor(fromKey, molecularWeight);
    final toFactor = tryMgPerMlToUnitFactor(toKey, molecularWeight);
    if (fromFactor == null || toFactor == null || fromFactor <= 0) {
      return null;
    }
    return (value / fromFactor) * toFactor;
  }

  // Pure mass <-> mass conversion requires both units to be recognized.
  final fromFactor = tryMgPerMlToUnitFactor(fromKey);
  final toFactor = tryMgPerMlToUnitFactor(toKey);
  if (fromFactor == null || toFactor == null || fromFactor <= 0) {
    return null;
  }
  return (value / fromFactor) * toFactor;
}

/// Converts concentration [value] from [fromUnit] to [toUnit].
///
/// Throws [ArgumentError] when either unit is unrecognized, or when converting
/// between mass and molar concentration units with a missing or non-positive
/// [molecularWeight].
double convertConcentration(
  double value,
  String fromUnit,
  String toUnit, [
  double molecularWeight = 0,
]) {
  final converted = tryConvertConcentration(
    value,
    fromUnit,
    toUnit,
    molecularWeight,
  );
  if (converted == null) {
    final crossesMassMolar =
        isMolarConcentrationUnit(fromUnit) !=
        isMolarConcentrationUnit(toUnit);
    if (crossesMassMolar &&
        (!molecularWeight.isFinite || molecularWeight <= 0)) {
      throw ArgumentError.value(
        molecularWeight,
        'molecularWeight',
        'Positive molecularWeight (g/mol) is required to convert between mass '
            'and molar concentration units ("$fromUnit" -> "$toUnit").',
      );
    }
    throw ArgumentError(
      'Unrecognized concentration unit in conversion '
      '"$fromUnit" -> "$toUnit".',
    );
  }
  return converted;
}

({String unit, double factor}) autoPickConcentrationUnit(
  double peakInNative,
  String nativeUnit, {
  double? targetMax,
}) {
  final nativeKey = normalizeUnitKey(nativeUnit);
  if (nativeKey.isNotEmpty && isMolarConcentrationUnit(nativeUnit)) {
    // No molecular weight is available here to convert molar -> mass units;
    // keep the native molar unit instead of mislabelling the value as mg/L.
    return (unit: nativeUnit.trim(), factor: 1.0);
  }
  if (nativeKey.isNotEmpty &&
      tryMgPerMlToUnitFactor(nativeUnit) == null) {
    throw ArgumentError.value(
      nativeUnit,
      'nativeUnit',
      'Unrecognized concentration unit "$nativeUnit".',
    );
  }
  final isListedMassUnit = kMassConcentrationUnits.any(
    (u) => normalizeUnitKey(u) == nativeKey,
  );
  if (nativeKey.isNotEmpty && !isListedMassUnit) {
    // Recognized mass unit outside the auto-pick candidate set (e.g. mg/mL,
    // g/L, % BAC): rescale through mg/L so the returned factor stays
    // relative to the caller's native unit.
    final toMgL = convertConcentration(1, nativeUnit, 'mg/L');
    final picked = autoPickConcentrationUnit(
      peakInNative * toMgL,
      'mg/L',
      targetMax: targetMax == null ? null : targetMax * toMgL,
    );
    return (unit: picked.unit, factor: picked.factor * toMgL);
  }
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
