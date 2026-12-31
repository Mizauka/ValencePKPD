import 'dart:math' as math;

import 'physiology.dart';
import 'pk/depot.dart' show resolveSublingualTheta;
import 'pk/math.dart' show stable2StepAmount;
import 'types.dart';
import 'units.dart';

/// Standard mass-action equilibrium association constants at 37 °C:
/// - E2: Södergård et al. (1982) & Rinaldi et al. (2002), validated against
///   equilibrium dialysis (`r > 0.97`).
/// - T: Vermeulen et al. (1999) ISSAM standard.
const double kVermeulenKsE2PerMol = 3.14e8; // L/mol -> 0.314 L/nmol
const double kVermeulenKaAlbE2PerMol = 4.21e4; // L/mol
const double kVermeulenKsTPerMol = 1.0e9; // L/mol -> 1.0 L/nmol
const double kVermeulenKaAlbTPerMol = 3.6e4; // L/mol

const double kEstradiolMwGPerMol = 272.38;
const double kTestosteroneMwGPerMol = 288.42;
const double kAlbuminMwGPerMol = 66430.0;
const double kShbgHomodimerMwGPerMol = 90000.0;

/// Physiological SHBG turnover half-life (~7 days / 168 h).
const double kShbgTurnoverHalfLifeH = 168.0;
final double _kShbgDegPerH = math.ln2 / kShbgTurnoverHalfLifeH;

/// Default neutral off-HRT baseline SHBG (`nmol/L`) at BMI 22 / BF 25%.
const double kDefaultBaselineShbgNmolL = 42.0;

/// Instantaneous Vermeulen / Södergård QSSA free & bioavailable hormone result.
class VermeulenFreeHormoneResult {
  const VermeulenFreeHormoneResult({
    required this.totalE2PgMl,
    required this.freeE2PgMl,
    required this.freeE2Percent,
    required this.bioavailableE2PgMl,
    required this.bioavailableE2Percent,
    required this.shbgNmolL,
    required this.albuminGL,
    this.totalTNgdL = 0.0,
    this.freeTNgdL = 0.0,
    this.freeTPercent = 0.0,
    this.bioavailableTNgdL = 0.0,
    this.bioavailableTPercent = 0.0,
  });

  final double totalE2PgMl;
  final double freeE2PgMl;
  final double freeE2Percent;
  final double bioavailableE2PgMl;
  final double bioavailableE2Percent;
  final double shbgNmolL;
  final double albuminGL;
  final double totalTNgdL;
  final double freeTNgdL;
  final double freeTPercent;
  final double bioavailableTNgdL;
  final double bioavailableTPercent;
}

/// Solves exact competitive SHBG + albumin mass-action equilibrium (Vermeulen
/// 1999 / Södergård 1982 QSSA) for Free & Bioavailable Estradiol (and
/// optionally Testosterone when [totalTNgdL] > 0).
///
/// Reformulates the coupled ligand equilibrium in terms of free SHBG (`S_free`)
/// on `(0, S_total]`, yielding a strictly increasing smooth scalar equation
/// (`f'(S_free) >= 1`) solved to machine precision (`< 1e-13`) in <= 8
/// safeguarded Newton iterations, or exact closed-form quadratic when single
/// ligand.
VermeulenFreeHormoneResult solveVermeulenFreeHormones({
  required double totalE2PgMl,
  double totalTNgdL = 0.0,
  required double shbgNmolL,
  double albuminGL = kDefaultAlbuminGL,
}) {
  final safeE2PgMl = (totalE2PgMl.isFinite && totalE2PgMl > 0)
      ? totalE2PgMl
      : 0.0;
  final safeTNgdL = (totalTNgdL.isFinite && totalTNgdL > 0) ? totalTNgdL : 0.0;
  final safeShbg = (shbgNmolL.isFinite && shbgNmolL > 0)
      ? shbgNmolL.clamp(1.0, 600.0)
      : kDefaultBaselineShbgNmolL;
  final safeAlbGL = (albuminGL.isFinite && albuminGL >= 15.0 && albuminGL <= 65.0)
      ? albuminGL
      : kDefaultAlbuminGL;

  final albMolL = safeAlbGL / kAlbuminMwGPerMol;
  final nE2 = 1.0 + kVermeulenKaAlbE2PerMol * albMolL;
  final nT = 1.0 + kVermeulenKaAlbTPerMol * albMolL;

  // Convert to nmol/L:
  // 1 pg/mL E2 = 1 / MW_E2 nmol/L
  // 1 ng/dL T  = 10 / MW_T nmol/L
  final e2TotalNmol = safeE2PgMl / kEstradiolMwGPerMol;
  final tTotalNmol = safeTNgdL * 10.0 / kTestosteroneMwGPerMol;

  const ksE2 = kVermeulenKsE2PerMol * 1e-9; // L/nmol
  const ksT = kVermeulenKsTPerMol * 1e-9; // L/nmol

  double e2FreeNmol = 0.0;
  double tFreeNmol = 0.0;

  if (e2TotalNmol > 0 && tTotalNmol <= 0) {
    // Exact numerically stable quadratic (no catastrophic cancellation).
    final a = nE2 * ksE2;
    final b = nE2 + ksE2 * (safeShbg - e2TotalNmol);
    final disc = math.sqrt(math.max(0.0, b * b + 4.0 * a * e2TotalNmol));
    e2FreeNmol = b >= 0
        ? (2.0 * e2TotalNmol) / (b + disc)
        : (-b + disc) / (2.0 * a);
  } else if (tTotalNmol > 0 && e2TotalNmol <= 0) {
    final a = nT * ksT;
    final b = nT + ksT * (safeShbg - tTotalNmol);
    final disc = math.sqrt(math.max(0.0, b * b + 4.0 * a * tTotalNmol));
    tFreeNmol = b >= 0
        ? (2.0 * tTotalNmol) / (b + disc)
        : (-b + disc) / (2.0 * a);
  } else if (e2TotalNmol > 0 && tTotalNmol > 0) {
    // Solve f(s) = s * (1 + ksE2*E_t/(nE2 + ksE2*s) + ksT*T_t/(nT + ksT*s)) - S_t = 0
    // Strictly increasing on [0, S_t] with f'(s) >= 1 everywhere.
    var lo = 0.0;
    var hi = safeShbg;
    var s = safeShbg;
    for (var iter = 0; iter < 20; iter++) {
      final dE = nE2 + ksE2 * s;
      final dT = nT + ksT * s;
      final fVal =
          s * (1.0 + (ksE2 * e2TotalNmol) / dE + (ksT * tTotalNmol) / dT) -
          safeShbg;
      if (fVal.abs() <= 1e-13 * safeShbg) break;
      if (fVal < 0) {
        lo = s;
      } else {
        hi = s;
      }
      final df =
          1.0 +
          (ksE2 * e2TotalNmol * nE2) / (dE * dE) +
          (ksT * tTotalNmol * nT) / (dT * dT);
      final cand = s - fVal / df;
      s = (cand > lo && cand < hi) ? cand : 0.5 * (lo + hi);
    }
    e2FreeNmol = e2TotalNmol / (nE2 + ksE2 * s);
    tFreeNmol = tTotalNmol / (nT + ksT * s);
  }

  final freeE2PgMl = e2FreeNmol * kEstradiolMwGPerMol;
  final bioE2PgMl = math.min(safeE2PgMl, freeE2PgMl * nE2);
  final freeE2Pct = safeE2PgMl > 0
      ? (freeE2PgMl / safeE2PgMl * 100.0).clamp(0.0, 100.0)
      : 0.0;
  final bioE2Pct = safeE2PgMl > 0
      ? (bioE2PgMl / safeE2PgMl * 100.0).clamp(0.0, 100.0)
      : 0.0;

  final freeTNgdL = tFreeNmol * kTestosteroneMwGPerMol / 10.0;
  final bioTNgdL = math.min(safeTNgdL, freeTNgdL * nT);
  final freeTPct = safeTNgdL > 0
      ? (freeTNgdL / safeTNgdL * 100.0).clamp(0.0, 100.0)
      : 0.0;
  final bioTPct = safeTNgdL > 0
      ? (bioTNgdL / safeTNgdL * 100.0).clamp(0.0, 100.0)
      : 0.0;

  return VermeulenFreeHormoneResult(
    totalE2PgMl: safeE2PgMl,
    freeE2PgMl: freeE2PgMl,
    freeE2Percent: freeE2Pct,
    bioavailableE2PgMl: bioE2PgMl,
    bioavailableE2Percent: bioE2Pct,
    shbgNmolL: safeShbg,
    albuminGL: safeAlbGL,
    totalTNgdL: safeTNgdL,
    freeTNgdL: freeTNgdL,
    freeTPercent: freeTPct,
    bioavailableTNgdL: bioTNgdL,
    bioavailableTPercent: bioTPct,
  );
}

/// Time-series & current summary of dynamic SHBG and Vermeulen Free/Bioavailable
/// Estradiol predictions during E2 HRT.
class E2ShbgPrediction {
  const E2ShbgPrediction({
    required this.timeH,
    required this.shbgNmolL,
    required this.freeE2PgMl,
    required this.freeE2Percent,
    required this.bioavailableE2PgMl,
    required this.bioavailableE2Percent,
    required this.baselineShbgNmolL,
    required this.currentShbgNmolL,
    required this.steadyStateShbgNmolL,
    required this.currentTotalE2PgMl,
    required this.currentFreeE2PgMl,
    required this.currentFreeE2Percent,
    required this.currentBioavailableE2PgMl,
    required this.currentBioavailableE2Percent,
    required this.albuminGL,
    required this.isLabAnchored,
    required this.labAnchorCount,
    required this.isE2Calibrated,
    required this.oralFirstPassFraction,
    required this.adiposityShbgFactor,
    this.ageShbgFactor = 1.0,
  });

  final List<double> timeH;
  final List<double> shbgNmolL;
  final List<double> freeE2PgMl;
  final List<double> freeE2Percent;
  final List<double> bioavailableE2PgMl;
  final List<double> bioavailableE2Percent;

  /// Off-E2 / pre-stimulation baseline SHBG (`nmol/L`) after body-composition
  /// and developmental age adjustment or explicit user baseline.
  final double baselineShbgNmolL;

  /// Predicted (or SHBG-lab-anchored) SHBG at `nowH` (`nmol/L`).
  final double currentShbgNmolL;

  /// Projected equilibrium SHBG (`nmol/L`) if the recent E2 dosing pattern
  /// continues to steady state (~3–4 weeks).
  final double steadyStateShbgNmolL;

  final double currentTotalE2PgMl;
  final double currentFreeE2PgMl;
  final double currentFreeE2Percent;
  final double currentBioavailableE2PgMl;
  final double currentBioavailableE2Percent;
  final double albuminGL;

  /// True when one or more logged `SHBG` lab measurements anchored the curve.
  final bool isLabAnchored;
  final int labAnchorCount;

  /// True when the upstream E2 PK curve itself used lab calibration.
  final bool isE2Calibrated;

  /// Fraction `[0, 1]` of recent E2 dose load passing through hepatic first-pass
  /// (oral = `1.0`, parenteral = `0.0`, sublingual = `1 - theta`).
  final double oralFirstPassFraction;

  /// BMI / body-fat adiposity modifier applied to baseline SHBG (`1.0` neutral,
  /// `< 1.0` higher adiposity/insulin suppression, `> 1.0` leaner baseline).
  final double adiposityShbgFactor;

  /// Developmental & senescence age modifier applied to baseline SHBG (`1.0`
  /// neutral for 18–35 yr or explicit baseline, `> 1.0` in early puberty and
  /// older adulthood).
  final double ageShbgFactor;

  /// Interpolates SHBG and free/bioavailable E2 at an arbitrary [epochH].
  ({
    double shbgNmolL,
    double freeE2PgMl,
    double freeE2Percent,
    double bioavailableE2PgMl,
    double bioavailableE2Percent,
  })
  interpolateAt(double epochH) {
    if (timeH.isEmpty) {
      return (
        shbgNmolL: baselineShbgNmolL,
        freeE2PgMl: 0.0,
        freeE2Percent: 0.0,
        bioavailableE2PgMl: 0.0,
        bioavailableE2Percent: 0.0,
      );
    }
    if (epochH < timeH.first) {
      return (
        shbgNmolL: shbgNmolL.first,
        freeE2PgMl: 0.0,
        freeE2Percent: 0.0,
        bioavailableE2PgMl: 0.0,
        bioavailableE2Percent: 0.0,
      );
    }
    if (epochH > timeH.last) {
      final dtTail = epochH - timeH.last;
      final anchoredBaseline = shbgNmolL.first;
      final decayedShbg =
          anchoredBaseline +
          (shbgNmolL.last - anchoredBaseline) *
              math.exp(-_kShbgDegPerH * dtTail);
      return (
        shbgNmolL: decayedShbg,
        freeE2PgMl: 0.0,
        freeE2Percent: 0.0,
        bioavailableE2PgMl: 0.0,
        bioavailableE2Percent: 0.0,
      );
    }
    return (
      shbgNmolL: _interpSeries(timeH, shbgNmolL, epochH),
      freeE2PgMl: _interpSeries(timeH, freeE2PgMl, epochH),
      freeE2Percent: _interpSeries(timeH, freeE2Percent, epochH),
      bioavailableE2PgMl: _interpSeries(timeH, bioavailableE2PgMl, epochH),
      bioavailableE2Percent: _interpSeries(timeH, bioavailableE2Percent, epochH),
    );
  }
}

/// Computes the BMI / body-fat adiposity modulation multiplier on baseline
/// hepatic SHBG synthesis (higher BMI/adiposity suppresses SHBG via insulin /
/// hepatic lipid signaling).
///
/// Explicit body composition (`bodyFatPercent` or `leanBodyMassKgOverride`)
/// takes precedence over BMI-only approximation, matching [UserPhysiology].
double computeAdiposityShbgFactor(UserPhysiology physiology) {
  if (physiology.validBodyFatPercent != null ||
      physiology.validLeanBodyMassOverrideKg != null) {
    final bf = physiology.effectiveBodyFatPercent;
    if (bf != null && bf.isFinite) {
      return math.exp(-0.022 * (bf - 25.0)).clamp(0.45, 1.55);
    }
  }
  final bmi = physiology.bmi;
  if (bmi != null && bmi.isFinite && bmi > 0) {
    return math.exp(-0.032 * (bmi - 22.0)).clamp(0.45, 1.55);
  }
  return 1.0;
}

/// Computes the lifespan developmental & senescence age modulation multiplier
/// on off-HRT baseline hepatic SHBG synthesis (Kelsey et al. 2014; Vermeulen
/// 1996):
/// - Early puberty (`10–17 yr`): elevated pre-/early-pubertal SHBG converging
///   downward toward adult levels by age 18.
/// - Young & prime adulthood (`18–35 yr`): neutral adult plateau (`1.0`).
/// - Midlife to advanced age (`> 35 yr`): gradual ~0.85%/yr upward drift as
///   GH/IGF-1 declines.
///
/// Returns `1.0` when age is omitted.
double computeAgeShbgFactor(UserPhysiology physiology) {
  final age = physiology.effectiveAgeYears;
  if (age == null || !age.isFinite) return 1.0;
  if (age < 18.0) {
    final norm = ((18.0 - age) / 8.0).clamp(0.0, 1.0);
    return (1.0 + 0.65 * math.pow(norm, 1.6).toDouble()).clamp(1.0, 1.70);
  }
  if (age <= 35.0) return 1.0;
  return math.exp(0.0085 * (age - 35.0)).clamp(1.0, 1.60);
}

bool _isE2Drug(DrugRecord drug) {
  final group = drug.groupId.trim().toUpperCase();
  if (group == 'E2') return true;
  final id = drug.drugId.trim().toLowerCase();
  return id == 'hrt_e2' ||
      id == 'hrt_ev' ||
      id == 'hrt_eb' ||
      id == 'hrt_ec' ||
      id == 'hrt_en' ||
      id == 'hrt_eu';
}

bool _isShbgLab(LabResult lab) {
  final g = lab.groupId.trim().toUpperCase();
  return g == 'SHBG';
}

double? _convertShbgLabToNmolL(LabResult lab) {
  if (!lab.concValue.isFinite || lab.concValue <= 0) return null;
  final u = lab.unit.trim().toLowerCase();
  if (u.isEmpty || u == 'nmol/l' || u == 'nm') {
    return lab.concValue;
  }
  final converted = tryConvertConcentration(
    lab.concValue,
    lab.unit,
    'nmol/L',
    kShbgHomodimerMwGPerMol,
  );
  if (converted != null && converted.isFinite && converted > 0) {
    return converted;
  }
  return null;
}

double _interpSeries(List<double> xs, List<double> ys, double x) {
  if (xs.isEmpty || ys.isEmpty) return 0.0;
  if (x <= xs.first) return ys.first;
  if (x >= xs.last) return ys.last;
  var lo = 0;
  var hi = xs.length - 1;
  while (lo + 1 < hi) {
    final mid = (lo + hi) >> 1;
    if (xs[mid] <= x) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  final span = xs[hi] - xs[lo];
  if (span <= 1e-12) return ys[lo];
  final frac = ((x - xs[lo]) / span).clamp(0.0, 1.0);
  return ys[lo] + (ys[hi] - ys[lo]) * frac;
}

/// Predicts dynamic serum SHBG (`nmol/L`) and Vermeulen Free / Bioavailable E2
/// trajectories for an active Estradiol (`E2`) HRT simulation.
///
/// Pharmacological mechanisms captured:
/// 1. **Baseline & Body Composition**: Adiposity/BMI inversely modulates basal
///    hepatic SHBG unless overridden by [UserPhysiology.baselineShbgNmolL].
/// 2. **Route-Dependent Hepatic First-Pass**: Oral E2 (and the swallowed
///    `(1 - theta)` fraction of sublingual E2) delivers high portal-vein E2 to
///    hepatocytes, driving substantially stronger SHBG elevation than
///    parenteral routes (`injection`, `sc`, `patchApply`, `gel`, `pellet`).
/// 3. **Systemic Estrogenic Drive & Turnover Lag**: Integrates causal SHBG
///    synthesis/degradation ODE (`t1/2 ≈ 7 days`) along [e2Simulation.timeH].
/// 4. **Co-Medication Modulation**: Optional exogenous Testosterone (`tSimulation`)
///    and progestogenic anti-androgen (`CPA`/`MPA`) damping hooks.
/// 5. **SHBG Lab Anchoring**: When `labResults` contains `SHBG` (`nmol/L`)
///    assays, computes a regularized Bayesian shrinkage scale factor anchoring
///    the predicted trajectory to measured labs while preserving causal shape.
///
/// Returns `null` when [e2Simulation] is empty or contains no positive E2 curve.
E2ShbgPrediction? predictE2HrtShbg({
  required List<DoseRecord> doses,
  required Map<String, DrugRecord> drugsById,
  required SimulationOutput e2Simulation,
  SimulationOutput? tSimulation,
  UserPhysiology physiology = const UserPhysiology(),
  List<LabResult> labResults = const [],
  double? nowH,
  bool isE2Calibrated = false,
}) {
  final grid = e2Simulation.timeH;
  if (grid.isEmpty || e2Simulation.concentrations.length != grid.length) {
    return null;
  }

  final refNowH = nowH ?? grid.last;
  final e2Mw = e2Simulation.molecularWeight > 0
      ? e2Simulation.molecularWeight
      : kEstradiolMwGPerMol;
  final e2Unit = e2Simulation.displayUnit.isNotEmpty
      ? e2Simulation.displayUnit
      : 'pg/mL';

  final e2PgMl = List<double>.filled(grid.length, 0.0);
  var anyPositiveE2 = false;
  for (var i = 0; i < grid.length; i++) {
    final raw = e2Simulation.concentrations[i];
    if (!raw.isFinite || raw <= 0) continue;
    // Strict: unknown displayUnit throws rather than treating raw as pg/mL.
    final pg = convertConcentration(raw, e2Unit, 'pg/mL', e2Mw);
    if (pg.isFinite && pg > 0) {
      e2PgMl[i] = pg;
      anyPositiveE2 = true;
    }
  }
  if (!anyPositiveE2) return null;

  // Optional T series (ng/dL) for competitive SHBG binding & androgenic SHBG damping.
  List<double>? tNgdL;
  if (tSimulation != null &&
      tSimulation.timeH.isNotEmpty &&
      tSimulation.concentrations.length == tSimulation.timeH.length) {
    final tMw = tSimulation.molecularWeight > 0
        ? tSimulation.molecularWeight
        : kTestosteroneMwGPerMol;
    final tUnit = tSimulation.displayUnit.isNotEmpty
        ? tSimulation.displayUnit
        : 'ng/dL';
    tNgdL = List<double>.filled(grid.length, 0.0);
    for (var i = 0; i < grid.length; i++) {
      final rawT = _interpSeries(
        tSimulation.timeH,
        tSimulation.concentrations,
        grid[i],
      );
      if (rawT.isFinite && rawT > 0) {
        tNgdL[i] = convertConcentration(rawT, tUnit, 'ng/dL', tMw);
      }
    }
  }

  // Extract E2 oral/sublingual portal events and causal CPA/MPA timestamps.
  final portalDoses = <({double timeH, double swallowedE2Mg, double ka})>[];
  final cpaMpaTimesH = <double>[];
  var recentTotalE2EquivMg = 0.0;
  var recentSwallowedE2Mg = 0.0;
  final recentWindowStart = refNowH - 24.0 * 14.0;
  double? firstE2DoseTimeH;
  var hasPastPortalDose = false;

  for (final d in doses) {
    final route = (d.route.isEmpty ? 'oral' : d.route).toLowerCase();
    if (route == 'patchremove') continue;
    final drug = drugsById[d.drugId];
    if (drug == null) continue;

    final gUp = drug.groupId.trim().toUpperCase();
    final idLow = drug.drugId.toLowerCase();
    if (gUp == 'CPA' ||
        idLow == 'hrt_cpa' ||
        idLow == 'hrt_mpa' ||
        gUp == 'MPA') {
      cpaMpaTimesH.add(d.timestamp);
    }

    if (!_isE2Drug(drug)) continue;

    final eqFactor =
        drug.parameters['equivalence_factor'] ??
        ((drug.molecularWeight > 0)
            ? (kEstradiolMwGPerMol / drug.molecularWeight)
            : 1.0);
    final e2EquivMg = d.doseAmount > 0 ? d.doseAmount * eqFactor : 0.0;

    // For patches with release rate only (`doseAmount == 0`), estimate systemic mg.
    final patchDailyMg =
        (route == 'patchapply' || route == 'pellet') && e2EquivMg <= 0
            ? ((d.extras?.releaseRateUgDay ?? 0.0) / 1000.0) * 3.5
            : 0.0;
    final totalDoseEquiv = e2EquivMg > 0 ? e2EquivMg : patchDailyMg;

    if (totalDoseEquiv > 0 && d.timestamp <= refNowH) {
      if (firstE2DoseTimeH == null || d.timestamp < firstE2DoseTimeH) {
        firstE2DoseTimeH = d.timestamp;
      }
    }

    double swallowedFrac = 0.0;
    if (route == 'oral') {
      swallowedFrac = 1.0;
    } else if (route == 'sublingual') {
      final merged = drug.routeParams?['sublingual'] != null
          ? {...drug.parameters, ...drug.routeParams!['sublingual']!}
          : drug.parameters;
      final theta = resolveSublingualTheta(d.extras, merged).clamp(0.0, 0.95);
      swallowedFrac = 1.0 - theta;
    }

    if (d.timestamp >= recentWindowStart && d.timestamp <= refNowH) {
      recentTotalE2EquivMg += totalDoseEquiv;
      recentSwallowedE2Mg += e2EquivMg * swallowedFrac;
    }

    if (swallowedFrac > 0 && e2EquivMg > 0) {
      final ka =
          drug.routeParams?[route]?['oral_ka'] ??
          drug.parameters['oral_ka'] ??
          drug.parameters['ka'] ??
          0.32;
      if (d.timestamp <= refNowH) {
        hasPastPortalDose = true;
      }
      portalDoses.add((
        timeH: d.timestamp,
        swallowedE2Mg: e2EquivMg * swallowedFrac,
        ka: ka.clamp(0.05, 5.0),
      ));
    }
  }
  portalDoses.sort((a, b) => a.timeH.compareTo(b.timeH));
  cpaMpaTimesH.sort();

  final oralFirstPassFraction = recentTotalE2EquivMg > 1e-9
      ? (recentSwallowedE2Mg / recentTotalE2EquivMg).clamp(0.0, 1.0)
      : (hasPastPortalDose ? 1.0 : 0.0);

  // Baseline SHBG adjusted for BMI/body fat and developmental age unless
  // explicitly overridden.
  final hasCustomBaseline = physiology.validBaselineShbgNmolL != null;
  final rawAdiposityFactor = computeAdiposityShbgFactor(physiology);
  final rawAgeFactor = computeAgeShbgFactor(physiology);
  final effectiveAdiposityFactor = hasCustomBaseline ? 1.0 : rawAdiposityFactor;
  final effectiveAgeFactor = hasCustomBaseline ? 1.0 : rawAgeFactor;
  final baselineShbg = hasCustomBaseline
      ? physiology.validBaselineShbgNmolL!.clamp(8.0, 250.0)
      : (kDefaultBaselineShbgNmolL * rawAdiposityFactor * rawAgeFactor).clamp(
          15.0,
          115.0,
        );

  // Precompute intra-hepatic portal E2 signaling pool (mg/24h equiv) via exact
  // analytical Bateman solution of:
  //   dG/dt = -k_a * G,  dP/dt = k_p * (24 * k_a * G - P),  k_p = 0.06 h^-1
  // Guaranteeing strict causality (0 before dose), grid-independent mass
  // conservation, and full tail capture for slow-ka oral esters (e.g. EV 0.05).
  final portalDailyLoad = List<double>.filled(grid.length, 0.0);
  if (portalDoses.isNotEmpty) {
    const kPortalPool = 0.06; // h^-1 (~11.5 h hepatic transcriptional integration)
    final maxTaus = [
      for (final pd in portalDoses)
        math.max(96.0, 16.0 / math.min(pd.ka, kPortalPool)),
    ];
    var startDoseIdx = 0;
    for (var i = 0; i < grid.length; i++) {
      final t = grid[i];
      while (startDoseIdx < portalDoses.length &&
          (t - portalDoses[startDoseIdx].timeH) > maxTaus[startDoseIdx]) {
        startDoseIdx++;
      }
      var poolMg = 0.0;
      for (var j = startDoseIdx; j < portalDoses.length; j++) {
        final pd = portalDoses[j];
        final tau = t - pd.timeH;
        if (tau <= 0) break;
        if (tau > maxTaus[j]) continue;
        poolMg += stable2StepAmount(
          tau,
          pd.swallowedE2Mg,
          1.0,
          pd.ka,
          kPortalPool,
        );
      }
      portalDailyLoad[i] = math.max(0.0, 24.0 * kPortalPool * poolMg);
    }
  }

  // Compute uncalibrated causal SHBG trajectory via exact exponential Euler.
  //
  // Target SHBG:
  //   SHBG_target(t) = SHBG_0 * (1 + stim_sys(C_E2) + stim_hep(P_portal)) * mods
  //   dSHBG/dt = k_deg * (SHBG_target(t) - SHBG(t)),  t1/2 = 7 days
  const eMaxSys = 2.4;
  const ec50SysPgMl = 240.0;
  const hillSys = 1.15;
  const eMaxHep = 3.2;
  const ec50HepMgPerDay = 2.5;
  const cpaActiveWindowH = 24.0 * 14.0;
  var cpaCursor = 0;

  double progestinModAt(double t) {
    if (cpaMpaTimesH.isEmpty) return 1.0;
    while (cpaCursor + 1 < cpaMpaTimesH.length &&
        cpaMpaTimesH[cpaCursor + 1] <= t) {
      cpaCursor++;
    }
    final latest = cpaMpaTimesH[cpaCursor];
    if (latest <= t && (t - latest) <= cpaActiveWindowH) {
      return 0.90;
    }
    return 1.0;
  }

  double computeTargetShbgAt(int idx) {
    final cE2 = e2PgMl[idx];
    final stimSys = cE2 > 0
        ? eMaxSys *
              math.pow(cE2, hillSys) /
              (math.pow(ec50SysPgMl, hillSys) + math.pow(cE2, hillSys))
        : 0.0;
    final pLoad = portalDailyLoad[idx];
    final stimHep = pLoad > 0
        ? eMaxHep * pLoad / (ec50HepMgPerDay + pLoad)
        : 0.0;
    final progestinMod = progestinModAt(grid[idx]);
    var androgenMod = 1.0;
    if (tNgdL != null && tNgdL[idx] > 70.0) {
      // Smooth continuous androgenic SHBG damping above suppressed/female
      // threshold (~70 ng/dL), avoiding a discontinuous step jump at 100 ng/dL.
      final excessT = tNgdL[idx] - 70.0;
      final e2Sq = excessT * excessT;
      androgenMod = 1.0 / (1.0 + 0.45 * (e2Sq / (e2Sq + 280.0 * 280.0)));
    }
    final rawTarget =
        baselineShbg *
        (1.0 + (stimSys + stimHep) * progestinMod) *
        androgenMod;
    return rawTarget.clamp(8.0, 280.0);
  }

  final targetSeries = List<double>.filled(grid.length, baselineShbg);
  final rawShbgSeries = List<double>.filled(grid.length, baselineShbg);
  var curShbg = baselineShbg;
  targetSeries[0] = computeTargetShbgAt(0);
  rawShbgSeries[0] = curShbg;

  for (var i = 1; i < grid.length; i++) {
    final dt = grid[i] - grid[i - 1];
    final tgt = computeTargetShbgAt(i);
    targetSeries[i] = tgt;
    if (dt > 0) {
      final midTgt = 0.5 * (targetSeries[i - 1] + tgt);
      curShbg = (midTgt + (curShbg - midTgt) * math.exp(-_kShbgDegPerH * dt))
          .clamp(8.0, 280.0);
    }
    rawShbgSeries[i] = curShbg;
  }

  // Optional SHBG lab anchoring (Bayesian log-ratio shrinkage toward observed SHBG).
  // Strictly ignores labs outside the active simulation window or in the future
  // so unlogged historical regimens cannot clamp onto baseline and inflate scale.
  final shbgLabs = <({double timeH, double valueNmolL})>[];
  for (final lab in labResults) {
    if (!_isShbgLab(lab)) continue;
    if (lab.timeH < grid.first || lab.timeH > grid.last || lab.timeH > refNowH) {
      continue;
    }
    final val = _convertShbgLabToNmolL(lab);
    if (val != null && val >= 5.0 && val <= 400.0) {
      shbgLabs.add((timeH: lab.timeH, valueNmolL: val));
    }
  }

  var labScale = 1.0;
  var labAnchorCount = 0;
  if (shbgLabs.isNotEmpty) {
    // Exponential recency-weighted shrinkage on log(obs / pred).
    const priorPrecision = 0.35; // gentle shrinkage for single lab
    var sumWLogRatio = 0.0;
    var sumW = 0.0;
    for (final obs in shbgLabs) {
      final pred = _interpSeries(grid, rawShbgSeries, obs.timeH);
      if (pred <= 1e-6) continue;
      final ageDays = math.max(0.0, (refNowH - obs.timeH) / 24.0);
      final w = math.exp(-ageDays / 90.0).clamp(0.0, 1.0);
      if (w <= 1e-6) continue;
      sumWLogRatio += w * math.log(obs.valueNmolL / pred);
      sumW += w;
      labAnchorCount++;
    }
    if (sumW > 0) {
      final shrunkLogRatio = sumWLogRatio / (sumW + priorPrecision);
      labScale = math.exp(shrunkLogRatio).clamp(0.35, 3.0);
    }
  }

  final finalShbg = List<double>.filled(grid.length, baselineShbg);
  final freeE2Series = List<double>.filled(grid.length, 0.0);
  final freeE2PctSeries = List<double>.filled(grid.length, 0.0);
  final bioE2Series = List<double>.filled(grid.length, 0.0);
  final bioE2PctSeries = List<double>.filled(grid.length, 0.0);
  final alb = physiology.validAlbuminGL;

  for (var i = 0; i < grid.length; i++) {
    final s = (rawShbgSeries[i] * labScale).clamp(6.0, 350.0);
    finalShbg[i] = s;
    final eq = solveVermeulenFreeHormones(
      totalE2PgMl: e2PgMl[i],
      totalTNgdL: tNgdL != null ? tNgdL[i] : 0.0,
      shbgNmolL: s,
      albuminGL: alb,
    );
    freeE2Series[i] = eq.freeE2PgMl;
    freeE2PctSeries[i] = eq.freeE2Percent;
    bioE2Series[i] = eq.bioavailableE2PgMl;
    bioE2PctSeries[i] = eq.bioavailableE2Percent;
  }

  // Projected steady-state SHBG: time-weighted average of target SHBG over the
  // trailing 7 days up to refNowH, starting no earlier than the first active E2
  // dose so the 24h pre-dose simulation pad never dilutes newly started regimens,
  // and reverting to baselineShbg over any post-horizon cleared tail.
  final activeStartH = firstE2DoseTimeH != null
      ? math.max(grid.first, firstE2DoseTimeH)
      : grid.first;
  final ssWinEnd = math.min(grid.last, refNowH);
  final ssWinStart = math.min(ssWinEnd, math.max(activeStartH, refNowH - 168.0));
  var ssWeightedSum = 0.0;
  var ssDur = 0.0;
  for (var i = 1; i < grid.length; i++) {
    final t0 = math.max(ssWinStart, grid[i - 1]);
    final t1 = math.min(ssWinEnd, grid[i]);
    if (t1 <= t0) continue;
    final dt = t1 - t0;
    ssWeightedSum += 0.5 * (targetSeries[i - 1] + targetSeries[i]) * dt;
    ssDur += dt;
  }
  if (refNowH > grid.last) {
    final postStart = math.max(grid.last, refNowH - 168.0);
    final postDt = math.max(0.0, refNowH - postStart);
    if (postDt > 0) {
      ssWeightedSum += baselineShbg * postDt;
      ssDur += postDt;
    }
  }
  final steadyStateRaw = ssDur > 1e-6
      ? (ssWeightedSum / ssDur)
      : (refNowH > grid.last || refNowH < grid.first
            ? baselineShbg
            : _interpSeries(grid, targetSeries, refNowH));
  final steadyStateShbg = (steadyStateRaw * labScale).clamp(6.0, 350.0);

  final double currentShbg;
  final double currentTotalE2;
  final double currentT;
  if (refNowH > grid.last) {
    final dtTail = refNowH - grid.last;
    final rawAtNow =
        baselineShbg +
        (rawShbgSeries.last - baselineShbg) * math.exp(-_kShbgDegPerH * dtTail);
    currentShbg = (rawAtNow * labScale).clamp(6.0, 350.0);
    currentTotalE2 = 0.0;
    currentT = 0.0;
  } else if (refNowH < grid.first) {
    currentShbg = finalShbg.first;
    currentTotalE2 = 0.0;
    currentT = 0.0;
  } else {
    currentShbg = _interpSeries(grid, finalShbg, refNowH);
    currentTotalE2 = _interpSeries(grid, e2PgMl, refNowH);
    currentT = tNgdL != null ? _interpSeries(grid, tNgdL, refNowH) : 0.0;
  }
  final currentEq = solveVermeulenFreeHormones(
    totalE2PgMl: currentTotalE2,
    totalTNgdL: currentT,
    shbgNmolL: currentShbg,
    albuminGL: alb,
  );

  return E2ShbgPrediction(
    timeH: grid,
    shbgNmolL: finalShbg,
    freeE2PgMl: freeE2Series,
    freeE2Percent: freeE2PctSeries,
    bioavailableE2PgMl: bioE2Series,
    bioavailableE2Percent: bioE2PctSeries,
    baselineShbgNmolL: baselineShbg,
    currentShbgNmolL: currentShbg,
    steadyStateShbgNmolL: steadyStateShbg,
    currentTotalE2PgMl: currentTotalE2,
    currentFreeE2PgMl: currentEq.freeE2PgMl,
    currentFreeE2Percent: currentEq.freeE2Percent,
    currentBioavailableE2PgMl: currentEq.bioavailableE2PgMl,
    currentBioavailableE2Percent: currentEq.bioavailableE2Percent,
    albuminGL: alb,
    isLabAnchored: labAnchorCount > 0,
    labAnchorCount: labAnchorCount,
    isE2Calibrated: isE2Calibrated,
    oralFirstPassFraction: oralFirstPassFraction,
    adiposityShbgFactor: effectiveAdiposityFactor,
    ageShbgFactor: effectiveAgeFactor,
  );
}
