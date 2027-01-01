import 'dart:math' as math;
import 'dart:typed_data';

import '../physiology.dart';
import '../pk/one_comp.dart';
import '../types.dart';
import '../units.dart';
import 'therapeutic_range.dart'
    show
        PdTargetGroup,
        isMergeableTargetGroup,
        kBzdCautionLevel,
        kD2TherapeuticHigh,
        kD2TherapeuticLow,
        kNetTherapeuticHigh,
        kNetTherapeuticLow,
        kSertTherapeuticHigh,
        kSertTherapeuticLow,
        resolveOccupancyProfile,
        resolvePdMode,
        resolvePdTargetGroup,
        resolveTherapeuticRange,
        targetGroupDisplayName;
import 'tolerance.dart' show SubstanceToleranceState, estimateSubstanceEc50;

/// Default Hill slope coefficient used for PK/PD subjective effect sigmoid
/// `E(t) = C_e(t)^n / (C_e(t)^n + (EC50 / R(t))^n)`.
const double kEffectHillN = 1.6;

/// Evaluates the PK/PD Hill sigmoid with tolerance-driven EC50 right-shift:
///   `E(t) = C^n / (C^n + (EC50 / R(t))^n)`
///
/// Shifting `EC50 -> EC50 / R(t)` (instead of multiplying `E_max * R(t)`)
/// preserves `E_max = 1.0`, so normal doses feel blunted under tolerance while
/// escalated / stacked overdoses still break through to high sedation/risk.
double evalHillEffect(
  double concentration,
  double ec50, {
  double receptorR = 1.0,
  double hillN = kEffectHillN,
}) {
  if (!concentration.isFinite ||
      !ec50.isFinite ||
      concentration <= 1e-9 ||
      ec50 <= 1e-9) {
    return 0.0;
  }
  final r = receptorR.clamp(0.01, 1.0);
  final ec50Eff = ec50 / r;
  final ratio = concentration / ec50Eff;
  final rn = math.pow(ratio, hillN).toDouble();
  if (!rn.isFinite) return 1.0;
  return (rn / (rn + 1.0)).clamp(0.0, 1.0);
}

/// Exact algebraic equivalent of shifting `EC50 -> EC50 / R(t)` directly from
/// a naive baseline effect `E_raw in [0, 1]`:
///   `E_eff = (R^n * E_raw) / (R^n * E_raw + (1 - E_raw))`
double applyHillEc50Tolerance(
  double rawEffect,
  double receptorR, {
  double hillN = kEffectHillN,
}) {
  final e = rawEffect.clamp(0.0, 1.0);
  if (e <= 1e-9) return 0.0;
  if (e >= 1.0 - 1e-9) return 1.0;
  final r = receptorR.clamp(0.01, 1.0);
  if (r >= 1.0 - 1e-6) return e;
  final rn = math.pow(r, hillN).toDouble();
  final num = rn * e;
  return (num / (num + (1.0 - e))).clamp(0.0, 1.0);
}

enum EffectPhase { upcoming, onset, comeup, peak, offset, after, over }

const Map<EffectPhase, String> kEffectPhaseLabels = {
  EffectPhase.upcoming: '尚未开始',
  EffectPhase.onset: '潜伏起效',
  EffectPhase.comeup: '药效上升',
  EffectPhase.peak: '药效峰值',
  EffectPhase.offset: '平稳回落',
  EffectPhase.after: '余效期',
  EffectPhase.over: '已消退',
};

class EffectCourse {
  const EffectCourse({
    required this.firstEffectsH,
    required this.peakStartH,
    required this.peakEndH,
    required this.overH,
    this.afterEndH,
    required this.ceiling,
    required this.hasExactDuration,
  });

  final double firstEffectsH;
  final double peakStartH;
  final double peakEndH;
  final double overH;
  final double? afterEndH;
  final double ceiling;
  final bool hasExactDuration;
}

class EffectDoseEvent {
  const EffectDoseEvent({
    required this.doseId,
    required this.drugId,
    required this.drugName,
    this.zhName,
    required this.route,
    required this.doseAmount,
    required this.displayUnit,
    required this.timeH,
    required this.course,
  });

  final String doseId;
  final String drugId;
  final String drugName;
  final String? zhName;
  final String route;
  final double doseAmount;
  final String displayUnit;
  final double timeH;
  final EffectCourse course;
}

class EffectSeries {
  const EffectSeries({
    required this.drugId,
    required this.name,
    this.zhName,
    required this.hasExactDuration,
    required this.doses,
    required this.timeH,
    required this.intensity,
    this.rawIntensity = const [],
    this.receptorR = const [],
    this.effectSiteConc = const [],
    this.normalizedDrive = const [],
    this.secondaryDrive = const [],
    this.secondaryOccupancy = const [],
    this.clinicalOnset = const [],
    this.ec50,
    this.hillN = kEffectHillN,
    this.isPkCoupled = false,
    this.pdMode = PdMode.acuteTolerance,
    this.targetGroup = PdTargetGroup.individual,
    this.isMergedTarget = false,
    this.memberDrugIds = const [],
    this.memberNames = const [],
    this.therapeuticLow,
    this.therapeuticHigh,
    this.cautionLevel,
    this.pkGroupId,
    this.isPartialAgonist = false,
    this.isLinearPlasmaWindow = false,
  });

  final String drugId;
  final String name;
  final String? zhName;
  final bool hasExactDuration;
  final List<EffectDoseEvent> doses;
  final List<double> timeH;

  /// Effective curve intensity (`0.0 .. 1.0`):
  /// - For [PdMode.occupancy] (PET occupancy): `Occ(t) = U / (1 + U)`.
  /// - For [PdMode.occupancy] ([isLinearPlasmaWindow] == true): linear plasma
  ///   concentration ratio `C(t) / scaleTop` relative to therapeutic/toxic thresholds.
  /// - For [PdMode.acuteTolerance]: tolerance-modulated Hill effect.
  final List<double> intensity;

  /// Baseline naive intensity (`R = 1.0`, zero tolerance).
  final List<double> rawIntensity;

  /// Sampled receptor sensitivity `R(t)` aligned to [timeH] (`1.0` for occupancy).
  final List<double> receptorR;

  /// Effect-site / plasma concentration aligned to [timeH] when PK-coupled.
  final List<double> effectSiteConc;

  /// Dimensionless normalized concentration drive `u(t) = C(t) / IC50` (for
  /// [PdMode.occupancy]) or `C_e(t) / EC50` (for [PdMode.acuteTolerance]), used
  /// for exact competitive target-level summation across molecules.
  final List<double> normalizedDrive;

  /// Secondary target normalized drive (e.g. SNRI NET `C(t) / IC50_NET`).
  final List<double> secondaryDrive;

  /// Secondary target occupancy `Occ_NET(t) = u_NET / (1 + u_NET)` in `[0, 1]`.
  final List<double> secondaryOccupancy;

  /// Slow 14–28d steady-state clinical onset progression for SERT/NET/D2 drugs
  /// (empty for narrow-therapeutic-window mood stabilizers).
  final List<double> clinicalOnset;

  /// Baseline `EC50` or `IC50` in matched PK display units (when PK-coupled).
  final double? ec50;

  /// Hill slope coefficient `n` used for this series (`1.0` for Langmuir occupancy).
  final double hillN;

  /// True when derived directly from PK plasma concentrations rather than fixed trapezoids.
  final bool isPkCoupled;

  /// Canonical 3-mode PD classification (`pkOnly`, `occupancy`, `acuteTolerance`).
  final PdMode pdMode;

  /// Receptor/transporter target family for target-based curve merging.
  final PdTargetGroup targetGroup;

  /// True when this series represents 2+ molecules merged competitively onto one target curve.
  final bool isMergedTarget;

  /// Constituent molecule `drugId`s when [isMergedTarget] is true.
  final List<String> memberDrugIds;

  /// Constituent molecule display names when [isMergedTarget] is true.
  final List<String> memberNames;

  /// Lower bound of the therapeutic occupancy or linear plasma window.
  final double? therapeuticLow;

  /// Upper bound of the therapeutic occupancy or linear plasma window.
  final double? therapeuticHigh;

  /// High-sedation / overdose or toxicity caution threshold.
  final double? cautionLevel;

  /// Canonical PK moiety `groupId` when [isPkCoupled] is true, used by
  /// [buildTargetEffectChartSeries] to deduplicate salts/esters sharing the
  /// same combined plasma curve.
  final String? pkGroupId;

  /// True for D2 partial agonists (aripiprazole, brexpiprazole).
  final bool isPartialAgonist;

  /// True for narrow-therapeutic-window mood stabilizers & non-SERT TDM agents
  /// normalized linearly against plasma therapeutic/toxic bounds instead of
  /// Langmuir receptor saturation.
  final bool isLinearPlasmaWindow;

  /// Convenience alias: true when operating in target-occupancy mode (no acute tolerance).
  bool get isMaintenance => pdMode == PdMode.occupancy;

  static double _interp(List<double> xs, List<double> ys, double x) {
    final n = math.min(xs.length, ys.length);
    if (n == 0 || x < xs.first || x > xs[n - 1]) return 0.0;
    if (n == 1) return ys.first;
    var lo = 0;
    var hi = n - 1;
    while (lo + 1 < hi) {
      final mid = (lo + hi) >> 1;
      if (xs[mid] <= x) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final span = xs[hi] - xs[lo];
    if (span <= 1e-9) return ys[lo];
    final frac = ((x - xs[lo]) / span).clamp(0.0, 1.0);
    return ys[lo] + (ys[hi] - ys[lo]) * frac;
  }

  /// Interpolates effective or baseline naive subjective intensity at [t].
  double interpolateIntensity(double t, {bool applyTolerance = true}) {
    final arr = applyTolerance
        ? intensity
        : (rawIntensity.isNotEmpty ? rawIntensity : intensity);
    if (timeH.isNotEmpty && arr.isNotEmpty) {
      return _interp(timeH, arr, t).clamp(0.0, 1.0);
    }
    var survival = 1.0;
    for (final d in doses) {
      final tau = t - d.timeH;
      if (tau >= 0 && tau <= d.course.overH) {
        final y = evalEffectCourseAt(tau, d.course);
        survival *= 1.0 - math.min(1.0, y);
      }
    }
    return (1.0 - survival).clamp(0.0, 1.0);
  }

  /// Interpolates receptor sensitivity `R(t)` at [t] (defaults to `1.0`).
  double interpolateReceptorR(double t) {
    if (timeH.isEmpty || receptorR.isEmpty) return 1.0;
    if (t <= timeH.first) return receptorR.first.clamp(0.01, 1.0);
    if (t >= timeH.last) return receptorR.last.clamp(0.01, 1.0);
    return _interp(timeH, receptorR, t).clamp(0.01, 1.0);
  }

  /// Interpolates secondary target occupancy (e.g. SNRI NET occupancy) at [t].
  double interpolateSecondaryOccupancy(double t) {
    if (timeH.isEmpty || secondaryOccupancy.isEmpty) return 0.0;
    return _interp(timeH, secondaryOccupancy, t).clamp(0.0, 1.0);
  }

  /// Interpolates slow 14–28d clinical steady-state onset progress at [t].
  double interpolateClinicalOnset(double t) {
    if (timeH.isEmpty || clinicalOnset.isEmpty) return 0.0;
    return _interp(timeH, clinicalOnset, t).clamp(0.0, 1.0);
  }

  /// Interpolates dimensionless normalized concentration drive `u(t)` at [t].
  double interpolateNormalizedDrive(double t) {
    if (timeH.isNotEmpty && normalizedDrive.isNotEmpty) {
      return math.max(0.0, _interp(timeH, normalizedDrive, t));
    }
    final raw = interpolateIntensity(t, applyTolerance: false);
    if (raw <= 1e-6) return 0.0;
    final clamped = raw.clamp(0.0, 0.995);
    final odds = clamped / (1.0 - clamped);
    if (pdMode == PdMode.occupancy || (hillN - 1.0).abs() < 1e-4) return odds;
    return math.pow(odds, 1.0 / math.max(0.25, hillN)).toDouble();
  }

  /// Interpolates secondary target normalized drive (SNRI NET) at [t].
  double interpolateSecondaryDrive(double t) {
    if (timeH.isEmpty || secondaryDrive.isEmpty) return 0.0;
    return math.max(0.0, _interp(timeH, secondaryDrive, t));
  }

  /// Resolves the pharmacodynamic phase at [t], staying synchronized with
  /// PK-coupled residual effect when [isPkCoupled] is true.
  EffectPhase phaseAt(double t, {bool applyTolerance = true}) {
    if (doses.isNotEmpty && t < doses.first.timeH) {
      return EffectPhase.upcoming;
    }
    if (!isPkCoupled) {
      EffectDoseEvent? activeDose;
      for (final d in doses) {
        final tau = t - d.timeH;
        if (tau >= 0 && tau <= d.course.overH) {
          activeDose = d;
        }
      }
      final ref = activeDose ?? (doses.isNotEmpty ? doses.last : null);
      if (ref == null) return EffectPhase.over;
      return getEffectPhase(t - ref.timeH, ref.course);
    }

    final cur = interpolateIntensity(t, applyTolerance: applyTolerance);
    final rawCur = interpolateIntensity(t, applyTolerance: false);
    EffectDoseEvent? recentDose;
    for (final d in doses) {
      if (d.timeH <= t) recentDose = d;
    }

    if (isMaintenance) {
      final lo = therapeuticLow ?? kSertTherapeuticLow;
      if (cur < 0.02) {
        if (recentDose != null && t - recentDose.timeH <= 24.0) {
          final nextVal = interpolateIntensity(t + 2.0, applyTolerance: false);
          if (nextVal > cur + 0.005) return EffectPhase.onset;
        }
        return EffectPhase.over;
      }
      if (cur >= lo) {
        return EffectPhase.peak;
      }
      final prev = interpolateIntensity(t - 2.0, applyTolerance: false);
      final next = interpolateIntensity(t + 2.0, applyTolerance: false);
      final slopePerH = (next - prev) / 4.0;
      if (slopePerH > 0.002) {
        return EffectPhase.comeup;
      }
      if (cur >= 0.12) {
        return EffectPhase.offset;
      }
      return EffectPhase.after;
    }

    if (rawCur < 0.03 && cur < 0.02) {
      if (recentDose != null &&
          t - recentDose.timeH <= math.max(0.5, recentDose.course.firstEffectsH)) {
        final nextRaw = interpolateIntensity(t + 0.25, applyTolerance: false);
        if (nextRaw > rawCur + 0.01) return EffectPhase.onset;
      }
      return EffectPhase.over;
    }

    final prev = interpolateIntensity(t - 0.25, applyTolerance: applyTolerance);
    final next = interpolateIntensity(t + 0.25, applyTolerance: applyTolerance);
    final slopePerH = (next - prev) / 0.5;

    final arr = applyTolerance
        ? intensity
        : (rawIntensity.isNotEmpty ? rawIntensity : intensity);
    var localPeak = cur;
    final winStart = t - 12.0;
    final winEnd = t + 12.0;
    for (var i = 0; i < timeH.length && i < arr.length; i++) {
      final th = timeH[i];
      if (th >= winStart && th <= winEnd && arr[i] > localPeak) {
        localPeak = arr[i];
      }
    }

    if (slopePerH > 0.03 && cur < localPeak * 0.92) {
      return EffectPhase.comeup;
    }
    if (cur >= 0.20 && (cur >= localPeak * 0.85 || slopePerH.abs() <= 0.03)) {
      return EffectPhase.peak;
    }
    if (cur >= 0.12) {
      return EffectPhase.offset;
    }
    return EffectPhase.after;
  }

  /// Estimates the time when subjective effect drops below noticeable tail.
  double effectiveOverTimeH() {
    final arr = rawIntensity.isNotEmpty ? rawIntensity : intensity;
    if (isPkCoupled && timeH.isNotEmpty && arr.isNotEmpty) {
      for (var i = math.min(timeH.length, arr.length) - 1; i >= 0; i--) {
        if (arr[i] >= 0.03) {
          return timeH[i];
        }
      }
    }
    if (doses.isEmpty) return timeH.isNotEmpty ? timeH.last : 0.0;
    var end = doses.first.timeH + doses.first.course.overH;
    for (final d in doses) {
      final e = d.timeH + d.course.overH;
      if (e > end) end = e;
    }
    return end;
  }
}

bool hasJournalTag(DrugRecord? drug) {
  if (drug == null) return false;
  if (drug.tags.any((t) => t.trim().toLowerCase() == 'journal')) return true;
  if (drug.category?.trim().toLowerCase() == 'journal') return true;
  if (drug.groupId.trim().toLowerCase() == 'journal') return true;
  return false;
}

bool isEffectJournalDrug(DrugRecord? drug) {
  if (drug == null) return false;
  if (drug.source == DrugSource.journal) return true;
  return drug.source == DrugSource.custom && hasJournalTag(drug);
}

DurationPhase? _findMatchingPhase(DrugRecord drug, String route) {
  final map = drug.durationPhases;
  if (map == null || map.isEmpty) return null;
  final rLow = (route.isEmpty ? 'oral' : route).toLowerCase();
  for (final e in map.entries) {
    if (e.key.toLowerCase() == rLow) return e.value;
  }
  return map.values.first;
}

({double firstEffectsH, double peakStartH, double peakEndH, double overH})
_synthesizeCourseFromPk(DrugRecord drug, String route) {
  final rLow = (route.isEmpty ? 'oral' : route).toLowerCase();
  final rp = drug.routeParams?[rLow];
  final merged = rp != null ? {...drug.parameters, ...rp} : drug.parameters;
  final model = createOneCompartment(merged);
  final isIv = rLow == 'intravenous' || merged['iv_bolus'] == 1;

  final hl = merged['half_life'];
  final halfLife = (hl != null && hl > 0) ? hl : math.ln2 / model.ke;
  final spanH = math.min(24.0 * 7, math.max(2.0, halfLife * 6));
  const samples = 240;
  final dt = spanH / samples;

  final vals = List<double>.filled(samples + 1, 0.0);
  var peak = 0.0;
  var peakIdx = 0;

  if (isIv) {
    peak = 1.0;
    peakIdx = 0;
    for (var i = 0; i <= samples; i++) {
      vals[i] = math.exp(-model.ke * i * dt);
    }
  } else {
    for (var i = 0; i <= samples; i++) {
      final v = oneCompartmentAmount(i * dt, 1.0, model);
      vals[i] = v;
      if (v > peak) {
        peak = v;
        peakIdx = i;
      }
    }
  }

  if (peak <= 0) {
    return (firstEffectsH: 0.25, peakStartH: 0.75, peakEndH: 2.0, overH: 5.0);
  }

  var firstEffectsH = isIv ? 0.01 : 0.1;
  var peakStartH = isIv ? 0.05 : math.max(0.15, peakIdx * dt);
  var peakEndH = math.max(peakStartH + 0.15, peakIdx * dt);
  var overH = math.max(peakEndH + 0.25, halfLife * 2.5);

  for (var i = 1; i <= peakIdx; i++) {
    final frac = vals[i] / peak;
    if (frac >= 0.08) {
      firstEffectsH = i * dt;
      break;
    }
  }
  for (var i = 1; i <= peakIdx; i++) {
    final frac = vals[i] / peak;
    if (frac >= 0.82) {
      peakStartH = math.max(firstEffectsH + 0.03, i * dt);
      break;
    }
  }
  for (var i = peakIdx; i <= samples; i++) {
    final frac = vals[i] / peak;
    if (frac >= 0.82) {
      peakEndH = math.max(peakStartH + 0.05, i * dt);
    }
    if (frac >= 0.12) {
      overH = math.max(peakEndH + 0.1, i * dt);
    }
  }

  if (isIv) {
    firstEffectsH = 0.005;
    peakStartH = 0.025;
  }

  final outPeakStart = math.max(firstEffectsH + 0.02, peakStartH);
  final outPeakEnd = math.max(outPeakStart + 0.05, peakEndH);
  final outOver = math.max(outPeakEnd + 0.1, overH);
  return (
    firstEffectsH: firstEffectsH,
    peakStartH: outPeakStart,
    peakEndH: outPeakEnd,
    overH: outOver,
  );
}

EffectCourse resolveEffectCourse(
  DrugRecord drug,
  DoseRecord dose, {
  double? referenceDoseMg,
}) {
  final commonMg = drug.parameters['common_dose_mg'];
  final refMg = (commonMg != null && commonMg > 0) ? commonMg : referenceDoseMg;

  final strength = (refMg != null && refMg > 0 && dose.doseAmount > 0)
      ? (commonMg != null
            ? dose.doseAmount / refMg
            : 0.78 * (dose.doseAmount / refMg))
      : 0.78;

  final ceiling = math.min(1.15, math.max(0.35, strength)) / 1.15;

  final phase = _findMatchingPhase(drug, dose.route);
  if (phase != null) {
    final firstEffectsH = math.max(0.0, phase.onsetH ?? 0.0);
    final fallbackTotal = (phase.totalH != null && phase.totalH! > 0)
        ? phase.totalH!
        : 4.0;
    final comeupH = (phase.comeupH != null && phase.comeupH! > 0)
        ? phase.comeupH!
        : math.max(
            0.03,
            math.min(0.45, (phase.peakH ?? fallbackTotal * 0.35) * 0.25),
          );
    final peakStartH = firstEffectsH + comeupH;
    final peakH = (phase.peakH != null && phase.peakH! > 0)
        ? phase.peakH!
        : math.max(0.2, (fallbackTotal - peakStartH) * 0.45);
    final peakEndH = peakStartH + peakH;
    final offsetH = (phase.offsetH != null && phase.offsetH! > 0)
        ? phase.offsetH!
        : math.max(
            0.2,
            fallbackTotal > peakEndH ? fallbackTotal - peakEndH : peakH * 0.8,
          );
    final overH = peakEndH + offsetH;
    final afterEndH = (phase.afterH != null && phase.afterH! > 0)
        ? overH + phase.afterH!
        : null;

    return EffectCourse(
      firstEffectsH: firstEffectsH,
      peakStartH: peakStartH,
      peakEndH: peakEndH,
      overH: overH,
      afterEndH: afterEndH,
      ceiling: ceiling,
      hasExactDuration: true,
    );
  }

  final synth = _synthesizeCourseFromPk(drug, dose.route);
  return EffectCourse(
    firstEffectsH: synth.firstEffectsH,
    peakStartH: synth.peakStartH,
    peakEndH: synth.peakEndH,
    overH: synth.overH,
    ceiling: ceiling,
    hasExactDuration: false,
  );
}

double _sampleCubicBezierYAtX(
  double targetX,
  double x0,
  double y0,
  double x1,
  double y1,
  double x2,
  double y2,
  double x3,
  double y3,
) {
  final span = x3 - x0;
  if (span <= 1e-9) return y3;
  if (targetX <= x0) return y0;
  if (targetX >= x3) return y3;

  double evalX(double u) {
    final inv = 1.0 - u;
    return inv * inv * inv * x0 +
        3 * inv * inv * u * x1 +
        3 * inv * u * u * x2 +
        u * u * u * x3;
  }

  double evalXDeriv(double u) {
    final inv = 1.0 - u;
    return 3 * inv * inv * (x1 - x0) +
        6 * inv * u * (x2 - x1) +
        3 * u * u * (x3 - x2);
  }

  var lo = 0.0;
  var hi = 1.0;
  var u = (targetX - x0) / span;
  for (var iter = 0; iter < 12; iter++) {
    final err = evalX(u) - targetX;
    if (err.abs() < 1e-6 * span) break;
    if (err > 0) {
      hi = u;
    } else {
      lo = u;
    }
    final d = evalXDeriv(u);
    final next = d.abs() > 1e-9 ? u - err / d : 0.5 * (lo + hi);
    u = (next > lo && next < hi) ? next : 0.5 * (lo + hi);
  }

  final inv = 1.0 - u;
  return inv * inv * inv * y0 +
      3 * inv * inv * u * y1 +
      3 * inv * u * u * y2 +
      u * u * u * y3;
}

double evalEffectCourseAt(double tauH, EffectCourse course) {
  if (!tauH.isFinite || tauH < 0 || tauH > course.overH) return 0;

  final w = course.firstEffectsH;
  final re = course.peakStartH;
  final j = course.peakEndH;
  final end = course.overH;
  final u = course.ceiling;

  if (tauH <= w) {
    return w > 1e-6 ? 0.01 * (tauH / w) : 0.01;
  }
  if (tauH <= re) {
    return _sampleCubicBezierYAtX(
      tauH,
      w,
      0.01,
      w + (re - w) * 0.55,
      0.04 * u,
      w + (re - w) * 0.60,
      u,
      re,
      u,
    );
  }
  if (tauH <= j) {
    return u;
  }
  return _sampleCubicBezierYAtX(
    tauH,
    j,
    u,
    j + (end - j) * 0.45,
    u,
    j + (end - j) * 0.50,
    0.02,
    end,
    0.0,
  );
}

class EffectCurveSegments {
  const EffectCurveSegments({
    required this.t0,
    required this.tOnset,
    required this.tComeupC1,
    required this.tComeupC2,
    required this.tPeakStart,
    required this.tPeakEnd,
    required this.tOffsetC1,
    required this.tOffsetC2,
    required this.tOver,
    required this.ceiling,
  });

  final double t0;
  final double tOnset;
  final (double, double) tComeupC1;
  final (double, double) tComeupC2;
  final double tPeakStart;
  final double tPeakEnd;
  final (double, double) tOffsetC1;
  final (double, double) tOffsetC2;
  final double tOver;
  final double ceiling;
}

EffectCurveSegments getEffectCurveSegments(
  double doseTimeH,
  EffectCourse course,
) {
  final w = course.firstEffectsH;
  final re = course.peakStartH;
  final j = course.peakEndH;
  final end = course.overH;
  final u = course.ceiling;
  return EffectCurveSegments(
    t0: doseTimeH,
    tOnset: doseTimeH + w,
    tComeupC1: (doseTimeH + w + (re - w) * 0.55, 0.04 * u),
    tComeupC2: (doseTimeH + w + (re - w) * 0.60, u),
    tPeakStart: doseTimeH + re,
    tPeakEnd: doseTimeH + j,
    tOffsetC1: (doseTimeH + j + (end - j) * 0.45, u),
    tOffsetC2: (doseTimeH + j + (end - j) * 0.50, 0.02),
    tOver: doseTimeH + end,
    ceiling: u,
  );
}

EffectPhase getEffectPhase(double tauH, EffectCourse course) {
  if (tauH < 0) return EffectPhase.upcoming;
  if (tauH < course.firstEffectsH) return EffectPhase.onset;
  if (tauH < course.peakStartH) return EffectPhase.comeup;
  if (tauH < course.peakEndH) return EffectPhase.peak;
  if (tauH < course.overH) return EffectPhase.offset;
  if (course.afterEndH != null && tauH < course.afterEndH!) {
    return EffectPhase.after;
  }
  return EffectPhase.over;
}

SimulationOutput? _matchPkForEffect(
  DrugRecord drug,
  List<SimulationOutput>? pkResults,
) {
  if (pkResults == null || pkResults.isEmpty) return null;
  final gid = drug.groupId.isNotEmpty ? drug.groupId : drug.drugId;
  for (final r in pkResults) {
    if (r.timeH.isEmpty || r.concentrations.isEmpty) continue;
    if (r.groupId == gid ||
        r.drugName.toLowerCase() == drug.name.toLowerCase()) {
      return r;
    }
  }
  return null;
}

/// Advances the linear first-order equilibration ODE `dy/dt = k * (u(t) - y)`
/// across `[t0, t0 + dt]` assuming a piecewise-linear input ramp from [u0] to
/// [u1], using the exact convex-combination exponential ramp solution:
///
///   `y(t1) = y0 * alpha + u0 * (beta - alpha) + u1 * (1 - beta)`
///
/// where `alpha = exp(-k*dt)` and `beta = (1 - exp(-k*dt)) / (k*dt)`.
double stepFirstOrderLinearRamp(
  double y0,
  double u0,
  double u1,
  double k,
  double dt,
) {
  if (dt <= 0 || k <= 0) return y0;
  final x = k * dt;
  if (!x.isFinite) return u1;
  if (x < 1e-4) {
    final alpha = 1.0 - x + 0.5 * x * x - (x * x * x) / 6.0;
    final beta = 1.0 - 0.5 * x + (x * x) / 6.0 - (x * x * x) / 24.0;
    return y0 * alpha + u0 * (beta - alpha) + u1 * (1.0 - beta);
  }
  final alpha = math.exp(-x);
  final beta = (1.0 - alpha) / x;
  return y0 * alpha + u0 * (beta - alpha) + u1 * (1.0 - beta);
}

/// Resolves the intrinsic blood-brain barrier (BBB) effect-compartment
/// equilibration rate constant `k_e0` (h^-1) from molecular properties of
/// [drug] rather than the route of the first chronological dose event.
double resolveMolecularKe0(DrugRecord drug) {
  final explicitKe0 = drug.parameters['ke0'];
  if (explicitKe0 != null && explicitKe0.isFinite && explicitKe0 > 0) {
    return explicitKe0;
  }
  final explicitTHalf = drug.parameters['t_half_ke0'];
  if (explicitTHalf != null && explicitTHalf.isFinite && explicitTHalf > 0) {
    return math.ln2 / explicitTHalf;
  }

  final phases = drug.durationPhases;
  if (phases != null && phases.isNotEmpty) {
    double? minRapidOnset;
    double? minMucosalOnset;
    double? minOtherOnset;

    for (final entry in phases.entries) {
      final onset = entry.value.onsetH;
      if (onset == null || !onset.isFinite || onset <= 0) continue;
      final r = entry.key.trim().toLowerCase();
      if (r == 'iv' ||
          r == 'intravenous' ||
          r == 'inhaled' ||
          r == 'smoked' ||
          r == 'vaped' ||
          r == 'insufflated' ||
          r == 'snorted' ||
          r == 'im' ||
          r == 'sc' ||
          r == 'injection') {
        minRapidOnset = minRapidOnset == null
            ? onset
            : math.min(minRapidOnset, onset);
      } else if (r == 'sublingual' || r == 'buccal' || r == 'rectal') {
        minMucosalOnset = minMucosalOnset == null
            ? onset
            : math.min(minMucosalOnset, onset);
      } else {
        minOtherOnset = minOtherOnset == null
            ? onset
            : math.min(minOtherOnset, onset);
      }
    }

    if (minRapidOnset != null) {
      final tHalf = (minRapidOnset * 0.50).clamp(0.03, 0.35);
      return math.ln2 / tHalf;
    }
    if (minMucosalOnset != null) {
      final tHalf = (minMucosalOnset * 0.35).clamp(0.05, 0.35);
      return math.ln2 / tHalf;
    }
    if (minOtherOnset != null) {
      final tHalf = (minOtherOnset * 0.25).clamp(0.08, 0.35);
      return math.ln2 / tHalf;
    }
  }

  final ddi = (drug.ddiClass ?? '').trim().toLowerCase();
  final cat = (drug.category ?? '').trim().toLowerCase();
  if (ddi == 'benzodiazepine' ||
      ddi == 'alcohol' ||
      ddi == 'alcohol_ghb' ||
      ddi == 'opioid' ||
      ddi == 'dissociative' ||
      ddi == 'dxm' ||
      ddi == 'cannabinoid' ||
      cat == 'benzodiazepine' ||
      cat == 'opioid' ||
      cat == 'dissociative' ||
      cat == 'depressant') {
    return math.ln2 / 0.12;
  }
  if (ddi == 'stimulant' ||
      ddi == 'psychedelic' ||
      cat == 'stimulant' ||
      cat == 'psychedelic') {
    return math.ln2 / 0.15;
  }
  return math.ln2 / 0.18;
}

({List<double> timeH, List<double> ceVals}) _computeEffectSiteProfile({
  required DrugRecord drug,
  required SimulationOutput pk,
  required List<EffectDoseEvent> events,
}) {
  // Build a refined time grid merging PK timestamps with acute post-dose anchor
  // steps so rapid onsets/peaks render smoothly even on multi-month spans.
  final pts = <double>[...pk.timeH];
  final pkStart = pk.timeH.first;
  final pkEnd = pk.timeH.last;
  for (final ev in events) {
    for (final off in const [0.0, 0.15, 0.35, 0.65, 1.0, 1.5, 2.25, 3.5, 5.0]) {
      final t = ev.timeH + off;
      if (t >= pkStart && t <= pkEnd) pts.add(t);
    }
  }
  pts.sort();
  final grid = <double>[pts.first];
  for (var i = 1; i < pts.length; i++) {
    if (pts[i] - grid.last > 1e-3) grid.add(pts[i]);
  }

  // Sheiner effect-compartment equilibration: dC_e/dt = k_e0 * (C(t) - C_e(t))
  // integrated via exact piecewise-linear exponential ramp using intrinsic
  // molecular k_e0 (independent of events.first route).
  final ke0 = resolveMolecularKe0(drug);

  final ceVals = List<double>.filled(grid.length, 0.0);
  final effConc = pk.effectiveConcentrations;
  var ce = EffectSeries._interp(pk.timeH, effConc, grid.first);
  ceVals[0] = ce;
  var prevC = ce;

  for (var i = 1; i < grid.length; i++) {
    final dt = grid[i] - grid[i - 1];
    final curC = EffectSeries._interp(pk.timeH, effConc, grid[i]);
    if (dt > 0) {
      ce = stepFirstOrderLinearRamp(ce, prevC, curC, ke0, dt);
      if (ce < 0) ce = 0.0;
    }
    ceVals[i] = ce;
    prevC = curC;
  }

  return (timeH: grid, ceVals: ceVals);
}

/// Neuroadaptation half-life (`5.0 days = 120 h`) for the secondary slow
/// clinical steady-state onset progression curve on SERT / occupancy drugs
/// (~14–28 days to converge onto the live receptor occupancy plateau).
const double _kClinicalOnsetHalfLifeH = 5.0 * 24.0;

List<double> _integrateClinicalOnset(List<double> timeH, List<double> occ) {
  final n = math.min(timeH.length, occ.length);
  if (n == 0) return const [];
  final kAdapt = math.ln2 / _kClinicalOnsetHalfLifeH;
  final out = List<double>.filled(n, 0.0);
  var e = 0.0;
  var prevTarget = occ[0];
  out[0] = e;
  for (var i = 1; i < n; i++) {
    final dt = timeH[i] - timeH[i - 1];
    final curTarget = occ[i];
    if (dt > 0) {
      e = stepFirstOrderLinearRamp(
        e,
        prevTarget,
        curTarget,
        kAdapt,
        dt,
      ).clamp(0.0, 1.0);
    }
    out[i] = e;
    prevTarget = curTarget;
  }
  return out;
}

({
  List<double> timeH,
  List<double> occupancy,
  List<double> normalizedDrive,
  List<double> secondaryDrive,
  List<double> secondaryOccupancy,
  List<double> clinicalOnset,
  List<double> plasmaConc,
  double ic50Primary,
  double windowLow,
  double windowHigh,
  double? cautionLevel,
  bool isPartialAgonist,
  bool isLinearPlasmaWindow,
})
_computeOccupancyProfile({
  required DrugRecord drug,
  required SimulationOutput pk,
  required double weightKg,
  required PdTargetGroup targetGroup,
}) {
  final pkUnit = pk.displayUnit.isNotEmpty ? pk.displayUnit : 'mg/L';
  final occProfile = resolveOccupancyProfile(drug);

  final n = math.min(pk.timeH.length, pk.concentrations.length);
  final grid = List<double>.generate(n, (i) => pk.timeH[i]);
  final plasma = List<double>.generate(
    n,
    (i) => math.max(0.0, pk.concentrations[i]),
  );

  // Narrow-therapeutic-window mood stabilizers (lithium, valproate,
  // carbamazepine, lamotrigine) and non-SERT atypical agents (mirtazapine,
  // bupropion) with curated AGNP TDM plasma ranges use linear plasma
  // normalization against therapeutic/toxicity thresholds instead of
  // Langmuir saturation (which otherwise masks lethal lithium levels) and
  // bypass SERT 5-day neuroadaptation lag for mood stabilizers.
  if (occProfile == null) {
    final txRange = resolveTherapeuticRange(drug);
    if (txRange != null && txRange.midMin > 0 && txRange.midMax > txRange.midMin) {
      final convMw = pk.molecularWeight > 0
          ? pk.molecularWeight
          : drug.effectiveMolarWeight;
      final midMinConv = convertConcentration(
        txRange.midMin,
        txRange.unit,
        pkUnit,
        convMw,
      );
      final midMaxConv = convertConcentration(
        txRange.midMax,
        txRange.unit,
        pkUnit,
        convMw,
      );
      final highMaxConv = convertConcentration(
        txRange.highMax,
        txRange.unit,
        pkUnit,
        convMw,
      );
      final scaleTop = math.max(
        highMaxConv > 0 ? highMaxConv : midMaxConv * 1.25,
        midMaxConv * 1.05,
      );
      final safeScaleTop = scaleTop.isFinite && scaleTop > 1e-9 ? scaleTop : 1.0;
      final winLow = (midMinConv / safeScaleTop).clamp(0.05, 0.90);
      final winHigh = (midMaxConv / safeScaleTop).clamp(winLow + 0.05, 0.95);
      final caution = targetGroup == PdTargetGroup.moodStabilizer
          ? (highMaxConv / safeScaleTop).clamp(winHigh, 1.0)
          : null;
      final drivePri = List<double>.generate(
        n,
        (i) => midMaxConv > 1e-9 ? plasma[i] / midMaxConv : 0.0,
      );
      final linearVals = List<double>.generate(
        n,
        (i) => (plasma[i] / safeScaleTop).clamp(0.0, 1.0),
      );
      return (
        timeH: grid,
        occupancy: linearVals,
        normalizedDrive: drivePri,
        secondaryDrive: const <double>[],
        secondaryOccupancy: const <double>[],
        clinicalOnset: targetGroup == PdTargetGroup.moodStabilizer
            ? const <double>[]
            : _integrateClinicalOnset(grid, linearVals),
        plasmaConc: plasma,
        ic50Primary: midMaxConv > 1e-9 ? midMaxConv : 1.0,
        windowLow: winLow,
        windowHigh: winHigh,
        cautionLevel: caution,
        isPartialAgonist: false,
        isLinearPlasmaWindow: true,
      );
    }
  }

  double ic50Pri;
  double? ic50Sec;
  var winLow = switch (targetGroup) {
    PdTargetGroup.d2 => kD2TherapeuticLow,
    PdTargetGroup.net => kNetTherapeuticLow,
    _ => kSertTherapeuticLow,
  };
  var winHigh = switch (targetGroup) {
    PdTargetGroup.d2 => kD2TherapeuticHigh,
    PdTargetGroup.net => kNetTherapeuticHigh,
    _ => kSertTherapeuticHigh,
  };
  final isPartialAgonist = occProfile?.isPartialAgonist ?? false;

  if (occProfile != null && occProfile.primaryIc50 > 0) {
    ic50Pri = convertConcentration(
      occProfile.primaryIc50,
      occProfile.unit,
      pkUnit,
      drug.molecularWeight,
    );
    if (occProfile.secondaryIc50 != null && occProfile.secondaryIc50! > 0) {
      ic50Sec = convertConcentration(
        occProfile.secondaryIc50!,
        occProfile.unit,
        pkUnit,
        drug.molecularWeight,
      );
    }
    winLow = occProfile.windowLow;
    winHigh = occProfile.windowHigh;
  } else {
    final ec50Est = estimateSubstanceEc50(
      drug: drug,
      pk: pk,
      weightKg: weightKg,
    );
    ic50Pri = ec50Est * ((1.0 - winLow) / winLow);
  }
  if (!ic50Pri.isFinite || ic50Pri <= 1e-9) ic50Pri = 1.0;
  if (ic50Sec != null && (!ic50Sec.isFinite || ic50Sec <= 1e-9)) {
    ic50Sec = null;
  }

  final drivePri = List<double>.filled(n, 0.0);
  final occPri = List<double>.filled(n, 0.0);
  final driveSec = ic50Sec != null ? List<double>.filled(n, 0.0) : const <double>[];
  final occSec = ic50Sec != null ? List<double>.filled(n, 0.0) : const <double>[];

  for (var i = 0; i < n; i++) {
    final c = plasma[i];
    final u = c / ic50Pri;
    drivePri[i] = u;
    occPri[i] = u > 1e-9 ? (u / (1.0 + u)).clamp(0.0, 1.0) : 0.0;
    if (ic50Sec != null) {
      final uSec = c / ic50Sec;
      driveSec[i] = uSec;
      occSec[i] = uSec > 1e-9 ? (uSec / (1.0 + uSec)).clamp(0.0, 1.0) : 0.0;
    }
  }

  final onset = targetGroup == PdTargetGroup.moodStabilizer
      ? const <double>[]
      : _integrateClinicalOnset(grid, occPri);
  return (
    timeH: grid,
    occupancy: occPri,
    normalizedDrive: drivePri,
    secondaryDrive: driveSec,
    secondaryOccupancy: occSec,
    clinicalOnset: onset,
    plasmaConc: plasma,
    ic50Primary: ic50Pri,
    windowLow: winLow,
    windowHigh: winHigh,
    cautionLevel: null,
    isPartialAgonist: isPartialAgonist,
    isLinearPlasmaWindow: false,
  );
}

List<EffectSeries> simulateEffectSeries(
  List<DoseRecord> doses,
  DrugRecord? Function(String drugId) resolveDrug, {
  List<SimulationOutput>? pkResults,
  double weightKg = 60.0,
  UserPhysiology? physiology,
}) {
  final effectiveWeightKg = physiology?.safeWeightKg ?? weightKg;
  final buckets = <String, ({DrugRecord drug, List<DoseRecord> doses})>{};

  for (final dose in doses) {
    if (dose.route.toLowerCase() == 'patchremove') continue;
    final drug = resolveDrug(dose.drugId);
    if (drug == null ||
        !isEffectJournalDrug(drug) ||
        resolvePdMode(drug) == PdMode.pkOnly) {
      continue;
    }
    final bucket = buckets.putIfAbsent(
      drug.drugId,
      () => (drug: drug, doses: []),
    );
    bucket.doses.add(dose);
  }

  final series = <EffectSeries>[];

  for (final entry in buckets.values) {
    final drug = entry.drug;
    final sorted = [...entry.doses]
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    final positiveAmts =
        sorted.map((d) => d.doseAmount).where((v) => v > 0).toList()..sort();
    final medianMg = positiveAmts.isNotEmpty
        ? positiveAmts[positiveAmts.length ~/ 2]
        : null;

    final events = <EffectDoseEvent>[];
    var minT = double.infinity;
    var maxT = double.negativeInfinity;
    var anyExact = false;

    for (final d in sorted) {
      final course = resolveEffectCourse(drug, d, referenceDoseMg: medianMg);
      if (course.hasExactDuration) anyExact = true;
      final endT = d.timestamp + course.overH;
      if (d.timestamp < minT) minT = d.timestamp;
      if (endT > maxT) maxT = endT;

      final routeLower = (d.route.isEmpty ? 'oral' : d.route).toLowerCase();
      String? matchedUnit;
      for (final r in drug.routes) {
        if (r.route.toLowerCase() == routeLower) {
          matchedUnit = r.unit;
          break;
        }
      }
      final unit =
          d.inputUnit ??
          matchedUnit ??
          (drug.doseUnit.isNotEmpty ? drug.doseUnit : 'mg');

      events.add(
        EffectDoseEvent(
          doseId: d.doseId,
          drugId: drug.drugId,
          drugName: drug.name,
          zhName: drug.zhName,
          route: d.route.isEmpty ? 'oral' : d.route,
          doseAmount: d.doseAmount,
          displayUnit: unit,
          timeH: d.timestamp,
          course: course,
        ),
      );
    }

    final pdMode = resolvePdMode(drug);
    final targetGroup = resolvePdTargetGroup(drug);
    final caution = targetGroup == PdTargetGroup.gabaBzd
        ? kBzdCautionLevel
        : null;
    final matchedPk = _matchPkForEffect(drug, pkResults);
    if (matchedPk != null) {
      final canonicalPkGroup = matchedPk.groupId.isNotEmpty
          ? matchedPk.groupId
          : (drug.groupId.isNotEmpty ? drug.groupId : matchedPk.drugName);
      if (pdMode == PdMode.occupancy) {
        final profile = _computeOccupancyProfile(
          drug: drug,
          pk: matchedPk,
          weightKg: effectiveWeightKg,
          targetGroup: targetGroup,
        );
        series.add(
          EffectSeries(
            drugId: drug.drugId,
            name: drug.name,
            zhName: drug.zhName,
            hasExactDuration: anyExact,
            doses: events,
            timeH: profile.timeH,
            intensity: profile.occupancy,
            rawIntensity: profile.occupancy,
            receptorR: List<double>.filled(profile.timeH.length, 1.0),
            effectSiteConc: profile.plasmaConc,
            normalizedDrive: profile.normalizedDrive,
            secondaryDrive: profile.secondaryDrive,
            secondaryOccupancy: profile.secondaryOccupancy,
            clinicalOnset: profile.clinicalOnset,
            ec50: profile.ic50Primary,
            hillN: 1.0,
            isPkCoupled: true,
            pdMode: PdMode.occupancy,
            targetGroup: targetGroup,
            therapeuticLow: profile.windowLow,
            therapeuticHigh: profile.windowHigh,
            cautionLevel: profile.cautionLevel,
            pkGroupId: canonicalPkGroup,
            isPartialAgonist: profile.isPartialAgonist,
            isLinearPlasmaWindow: profile.isLinearPlasmaWindow,
          ),
        );
        continue;
      }

      final ec50 = estimateSubstanceEc50(
        drug: drug,
        pk: matchedPk,
        weightKg: effectiveWeightKg,
      );
      if (ec50 > 1e-9) {
        final profile = _computeEffectSiteProfile(
          drug: drug,
          pk: matchedPk,
          events: events,
        );
        final drive = List<double>.generate(
          profile.timeH.length,
          (i) => math.max(0.0, profile.ceVals[i] / ec50),
        );
        final rawHill = List<double>.generate(
          profile.timeH.length,
          (i) => evalHillEffect(
            profile.ceVals[i],
            ec50,
            receptorR: 1.0,
            hillN: kEffectHillN,
          ),
        );
        series.add(
          EffectSeries(
            drugId: drug.drugId,
            name: drug.name,
            zhName: drug.zhName,
            hasExactDuration: anyExact,
            doses: events,
            timeH: profile.timeH,
            intensity: rawHill,
            rawIntensity: rawHill,
            receptorR: List<double>.filled(profile.timeH.length, 1.0),
            effectSiteConc: profile.ceVals,
            normalizedDrive: drive,
            ec50: ec50,
            hillN: kEffectHillN,
            isPkCoupled: true,
            pdMode: PdMode.acuteTolerance,
            targetGroup: targetGroup,
            cautionLevel: caution,
            pkGroupId: canonicalPkGroup,
          ),
        );
        continue;
      }
    }

    final startTime = minT - 0.5;
    final endTime = maxT + 1.0;
    final span = math.max(1.0, endTime - startTime);
    final steps = math.min(1800, math.max(240, (span / 0.05).ceil()));
    final stepSize = span / (steps - 1);
    final invStep = 1.0 / stepSize;

    final survival = Float64List(steps)..fillRange(0, steps, 1.0);
    for (final ev in events) {
      final iStart = math.max(0, ((ev.timeH - startTime) * invStep).floor());
      final iEnd = math.min(
        steps - 1,
        ((ev.timeH + ev.course.overH - startTime) * invStep).ceil(),
      );
      for (var i = iStart; i <= iEnd; i++) {
        final tau = startTime + i * stepSize - ev.timeH;
        if (tau >= 0 && tau <= ev.course.overH) {
          final y = evalEffectCourseAt(tau, ev.course);
          if (y > 0) {
            survival[i] *= 1.0 - math.min(1.0, y);
          }
        }
      }
    }

    final timeH = List<double>.generate(steps, (i) => startTime + i * stepSize);
    final intensity = List<double>.generate(
      steps,
      (i) => math.min(1.0, math.max(0.0, 1.0 - survival[i])),
    );

    final fallbackOccProf = resolveOccupancyProfile(drug);
    series.add(
      EffectSeries(
        drugId: drug.drugId,
        name: drug.name,
        zhName: drug.zhName,
        hasExactDuration: anyExact,
        doses: events,
        timeH: timeH,
        intensity: intensity,
        rawIntensity: intensity,
        receptorR: List<double>.filled(steps, 1.0),
        pdMode: pdMode,
        targetGroup: targetGroup,
        therapeuticLow: pdMode == PdMode.occupancy
            ? (fallbackOccProf?.windowLow ??
                  switch (targetGroup) {
                    PdTargetGroup.d2 => kD2TherapeuticLow,
                    PdTargetGroup.net => kNetTherapeuticLow,
                    _ => kSertTherapeuticLow,
                  })
            : null,
        therapeuticHigh: pdMode == PdMode.occupancy
            ? (fallbackOccProf?.windowHigh ??
                  switch (targetGroup) {
                    PdTargetGroup.d2 => kD2TherapeuticHigh,
                    PdTargetGroup.net => kNetTherapeuticHigh,
                    _ => kSertTherapeuticHigh,
                  })
            : null,
        cautionLevel: caution,
        isPartialAgonist: fallbackOccProf?.isPartialAgonist ?? false,
      ),
    );
  }

  return series..sort((a, b) => a.name.compareTo(b.name));
}

List<double> _buildUnifiedTargetGrid(List<EffectSeries> members) {
  final raw = <double>[];
  for (final m in members) {
    raw.addAll(m.timeH);
    for (final d in m.doses) {
      raw.add(d.timeH);
    }
  }
  if (raw.isEmpty) return const [];
  raw.sort();
  final minT = raw.first;
  final maxT = raw.last;
  final span = math.max(1.0, maxT - minT);
  final minGap = raw.length > 1400 ? math.max(1e-3, span / 1200.0) : 1e-3;
  final clean = <double>[raw.first];
  for (var i = 1; i < raw.length; i++) {
    if (raw[i] - clean.last >= minGap || i == raw.length - 1) {
      clean.add(raw[i]);
    }
  }
  return clean;
}

/// Target-based Effect Chart curve merger:
/// - Individual molecule KPI cards remain separate (driven by `individualSeries`).
/// - On the Effect Chart, 2+ molecules acting on the same receptor/transporter
///   target (`5-HT / SERT` for SSRIs+SNRIs, `D2` for antipsychotics,
///   `GABA / BZD` for benzodiazepines, `NMDA` for dissociatives, etc.) merge
///   competitively into ONE unified target curve:
///   - `occupancy`: `Occ_total(t) = (Σ C_i/IC50_i) / (1 + Σ C_i/IC50_i)`
///     (+ competitive NET secondary overlay & continuous slow clinical onset).
///   - `acuteTolerance`: `U(t) = Σ C_e,i/EC50_i`, shared `R_group(t)`,
///     naive `U^n/(U^n + 1)` vs tolerance-adjusted `(R·U)^n/((R·U)^n + 1)`.
List<EffectSeries> buildTargetEffectChartSeries(
  List<EffectSeries> individualSeries, {
  List<SubstanceToleranceState> toleranceStates = const [],
}) {
  if (individualSeries.length <= 1) return individualSeries;

  final tolByDrugId = <String, SubstanceToleranceState>{
    for (final ts in toleranceStates) ts.drugId: ts,
  };

  final grouped = <(PdMode, PdTargetGroup), List<EffectSeries>>{};
  final ungrouped = <EffectSeries>[];

  for (final s in individualSeries) {
    if (isMergeableTargetGroup(s.targetGroup)) {
      grouped.putIfAbsent((s.pdMode, s.targetGroup), () => []).add(s);
    } else {
      ungrouped.add(s);
    }
  }

  final out = <EffectSeries>[...ungrouped];

  for (final entry in grouped.entries) {
    final mode = entry.key.$1;
    final group = entry.key.$2;
    final members = entry.value;
    if (members.length == 1) {
      out.add(members.first);
      continue;
    }

    // Deduplicate formulations/salts/esters that share the exact same combined
    // PK curve (`pkGroupId`) so their common plasma concentration is never
    // summed twice in competitive target drive aggregation.
    final moietyBuckets = <String, List<EffectSeries>>{};
    for (final m in members) {
      final pkKey = m.pkGroupId?.trim().toLowerCase() ?? '';
      final key = (m.isPkCoupled && pkKey.isNotEmpty)
          ? 'pk:$pkKey'
          : 'drug:${m.drugId}';
      moietyBuckets.putIfAbsent(key, () => []).add(m);
    }

    final grid = _buildUnifiedTargetGrid(members);
    if (grid.isEmpty) {
      out.addAll(members);
      continue;
    }

    final combinedDoses = <EffectDoseEvent>[
      for (final m in members) ...m.doses,
    ]..sort((a, b) => a.timeH.compareTo(b.timeH));
    final memberIds = [for (final m in members) m.drugId];
    final memberNames = [
      for (final m in members)
        (m.zhName != null && m.zhName!.isNotEmpty) ? m.zhName! : m.name,
    ];
    final enTitle = targetGroupDisplayName(group, isZh: false);
    final zhTitle = targetGroupDisplayName(group, isZh: true);

    if (mode == PdMode.occupancy) {
      final drivePri = List<double>.filled(grid.length, 0.0);
      final occPri = List<double>.filled(grid.length, 0.0);
      final hasSecondary = members.any((m) => m.secondaryDrive.isNotEmpty);
      final driveSec = hasSecondary
          ? List<double>.filled(grid.length, 0.0)
          : const <double>[];
      final occSec = hasSecondary
          ? List<double>.filled(grid.length, 0.0)
          : const <double>[];

      for (var i = 0; i < grid.length; i++) {
        final t = grid[i];
        var sumU = 0.0;
        var sumSec = 0.0;
        for (final bucket in moietyBuckets.values) {
          var moietyU = 0.0;
          var moietySec = 0.0;
          for (final m in bucket) {
            final u = m.interpolateNormalizedDrive(t);
            if (u > moietyU) moietyU = u;
            if (hasSecondary) {
              final s = m.interpolateSecondaryDrive(t);
              if (s > moietySec) moietySec = s;
            }
          }
          sumU += moietyU;
          sumSec += moietySec;
        }
        drivePri[i] = sumU;
        occPri[i] = sumU > 1e-9 ? (sumU / (1.0 + sumU)).clamp(0.0, 1.0) : 0.0;
        if (hasSecondary) {
          driveSec[i] = sumSec;
          occSec[i] = sumSec > 1e-9
              ? (sumSec / (1.0 + sumSec)).clamp(0.0, 1.0)
              : 0.0;
        }
      }

      final onset = _integrateClinicalOnset(grid, occPri);
      final winLow =
          members.first.therapeuticLow ??
          (group == PdTargetGroup.d2 ? kD2TherapeuticLow : kSertTherapeuticLow);
      final winHigh =
          members.first.therapeuticHigh ??
          (group == PdTargetGroup.d2
              ? kD2TherapeuticHigh
              : kSertTherapeuticHigh);

      out.add(
        EffectSeries(
          drugId: 'target_${group.id}',
          name: enTitle,
          zhName: zhTitle,
          hasExactDuration: members.any((m) => m.hasExactDuration),
          doses: combinedDoses,
          timeH: grid,
          intensity: occPri,
          rawIntensity: occPri,
          receptorR: List<double>.filled(grid.length, 1.0),
          normalizedDrive: drivePri,
          secondaryDrive: driveSec,
          secondaryOccupancy: occSec,
          clinicalOnset: onset,
          hillN: 1.0,
          isPkCoupled: true,
          pdMode: PdMode.occupancy,
          targetGroup: group,
          isMergedTarget: true,
          memberDrugIds: memberIds,
          memberNames: memberNames,
          therapeuticLow: winLow,
          therapeuticHigh: winHigh,
        ),
      );
    } else {
      // Acute target group (e.g. GABA / BZD): competitive agonist summation
      // sharing the target group's unified receptor sensitivity R_group(t).
      SubstanceToleranceState? sharedTol;
      for (final m in members) {
        if (tolByDrugId.containsKey(m.drugId)) {
          sharedTol = tolByDrugId[m.drugId];
          break;
        }
      }

      final drive = List<double>.filled(grid.length, 0.0);
      final rawVals = List<double>.filled(grid.length, 0.0);
      final effVals = List<double>.filled(grid.length, 0.0);
      final rVals = List<double>.filled(grid.length, 1.0);

      for (var i = 0; i < grid.length; i++) {
        final t = grid[i];
        var sumU = 0.0;
        var minR = 1.0;
        for (final bucket in moietyBuckets.values) {
          var moietyU = 0.0;
          for (final m in bucket) {
            final u = m.interpolateNormalizedDrive(t);
            if (u > moietyU) moietyU = u;
            final mr = m.interpolateReceptorR(t);
            if (mr < minR) minR = mr;
          }
          sumU += moietyU;
        }
        final r = sharedTol != null
            ? sharedTol.interpolateReceptorR(t).clamp(0.01, 1.0)
            : minR.clamp(0.01, 1.0);
        drive[i] = sumU;
        rVals[i] = r;
        if (sumU <= 1e-9) {
          rawVals[i] = 0.0;
          effVals[i] = 0.0;
        } else {
          final rawUn = math.pow(sumU, kEffectHillN).toDouble();
          rawVals[i] = rawUn.isFinite
              ? (rawUn / (rawUn + 1.0)).clamp(0.0, 1.0)
              : 1.0;
          final effUn = math.pow(sumU * r, kEffectHillN).toDouble();
          effVals[i] = effUn.isFinite
              ? (effUn / (effUn + 1.0)).clamp(0.0, 1.0)
              : 1.0;
        }
      }

      out.add(
        EffectSeries(
          drugId: 'target_${group.id}',
          name: enTitle,
          zhName: zhTitle,
          hasExactDuration: members.any((m) => m.hasExactDuration),
          doses: combinedDoses,
          timeH: grid,
          intensity: effVals,
          rawIntensity: rawVals,
          receptorR: rVals,
          normalizedDrive: drive,
          hillN: kEffectHillN,
          isPkCoupled: true,
          pdMode: PdMode.acuteTolerance,
          targetGroup: group,
          isMergedTarget: true,
          memberDrugIds: memberIds,
          memberNames: memberNames,
          cautionLevel: group == PdTargetGroup.gabaBzd
              ? kBzdCautionLevel
              : null,
        ),
      );
    }
  }

  return out..sort((a, b) => a.name.compareTo(b.name));
}
