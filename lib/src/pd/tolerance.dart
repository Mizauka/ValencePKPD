import 'dart:math' as math;

import '../physiology.dart';
import '../types.dart';
import '../units.dart';
import 'ddi.dart';
import 'effect_curve.dart';
import 'layered_tolerance.dart';
import 'therapeutic_range.dart';

export 'layered_tolerance.dart';

enum ToleranceBuildSpeed {
  immediate,
  fewDays,
  oneWeek,
  prolonged,
  rapidRepeated,
}

enum ToleranceBarLevel { full, half }

/// Pharmacodynamic tolerance profile for a psychoactive substance, combining
/// PsychonautWiki reference intervals with the two-parameter PK/PD receptor
/// downregulation ODE (`kDown`, `kRec`):
///
///   dR/dt = kRec * (1 - R(t)) - kDown * S(t) * R(t)
///
/// where `R(t) in (0, 1]` is available receptor sensitivity and
/// `1 - R(t) in [0, 1)` is current tolerance (0%–100%).
class ToleranceProfile {
  const ToleranceProfile({
    required this.halfDays,
    required this.zeroDays,
    required this.halfRangeDays,
    required this.zeroRangeDays,
    required this.buildSpeed,
    required this.kDown,
    this.hillN = 1.0,
    this.crossToleranceGroup,
  });

  final double halfDays;
  final double zeroDays;
  final (double, double) halfRangeDays;
  final (double, double) zeroRangeDays;
  final ToleranceBuildSpeed buildSpeed;

  /// Receptor downregulation rate constant (h^-1).
  final double kDown;

  /// Hill coefficient used for PK concentration -> receptor occupancy S(t).
  final double hillN;

  final String? crossToleranceGroup;

  double get halfHours => halfDays * 24.0;
  double get zeroHours => zeroDays * 24.0;

  /// Receptor recovery rate constant (h^-1), calibrated so washout halves
  /// tolerance in [halfDays].
  double get kRec => math.ln2 / math.max(1.0, halfHours);
}

class ToleranceBarSegment {
  const ToleranceBarSegment({
    required this.startH,
    required this.endH,
    required this.level,
  });

  final double startH;
  final double endH;
  final ToleranceBarLevel level;
}

class SubstanceToleranceState {
  const SubstanceToleranceState({
    required this.drugId,
    required this.name,
    this.zhName,
    required this.groupId,
    required this.profile,
    required this.segments,
    required this.curveTimeH,
    required this.receptorR,
    required this.toleranceCurve,
    required this.currentTolerance,
    required this.peakTolerance,
    required this.lastDoseTimeH,
    this.estimatedHalfTimeH,
    this.estimatedZeroTimeH,
    this.effectiveKRec,
    required this.crossTolerantDrugNames,
    this.layered,
  });

  final String drugId;
  final String name;
  final String? zhName;
  final String groupId;
  final ToleranceProfile profile;

  /// Journal-style horizontal full/half tolerance bar segments.
  final List<ToleranceBarSegment> segments;

  /// Continuous PK/PD receptor downregulation ODE time grid (epoch hours).
  final List<double> curveTimeH;

  /// Available receptor sensitivity R(t) in (0, 1].
  final List<double> receptorR;

  /// Continuous tolerance curve 1 - R(t) in [0, 1].
  final List<double> toleranceCurve;

  /// Current tolerance 1 - R(t_ref) at referenceTimeH (0.0 .. 1.0).
  final double currentTolerance;

  /// Maximum 1 - R(t) across the simulated window.
  final double peakTolerance;

  final double lastDoseTimeH;
  final double? estimatedHalfTimeH;
  final double? estimatedZeroTimeH;

  /// Effective recovery rate constant `k_rec` (h^-1) for this target pool.
  final double? effectiveKRec;
  final List<String> crossTolerantDrugNames;

  /// Multi-timescale log-shift tolerance snapshot (`acute` / `adaptive` / `deep`
  /// / `synthesis` + differential safety endpoint & cross-class modulation).
  final LayeredToleranceSnapshot? layered;

  /// Available receptor sensitivity R(t_ref) in (0, 1].
  double get currentReceptorR => (1.0 - currentTolerance).clamp(0.0, 1.0);

  /// Dynamic EC50 magnification factor: EC50_eff = EC50 / R(t).
  ///
  /// Capped at 100x, matching the receptor ODE's R floor of 0.01
  /// (`curR.clamp(0.01, 1.0)`): the previous 0.05 floor capped the
  /// multiplier at 20x, contradicting ODE equilibria below R = 0.05
  /// (e.g. steep psychedelic tolerance near R ~ 0.017).
  double get ec50Multiplier => 1.0 / math.max(0.01, currentReceptorR);

  /// Multi-timescale log-space `EC50` right-shift factor `exp(ln S)` when
  /// [layered] is computed, falling back to [ec50Multiplier].
  double get layeredShiftFactor => layered?.shiftFactorNow ?? ec50Multiplier;

  /// Differential safety-endpoint `EC50` right-shift factor (e.g. opioid
  /// respiratory depression or stimulant pressor load), or `null` when the
  /// mechanism has no split safety endpoint.
  double? get safetyShiftFactor => layered?.safetyShiftNow;

  /// Overdose/toxicity vulnerability gap `layeredShiftFactor / safetyShiftFactor`
  /// (`> 1.0` when desired effect tolerized more or recovered slower than the
  /// safety endpoint).
  double? get safetyVulnerabilityGap => layered?.safetyVulnerabilityGap;

  bool get isActive => currentTolerance > 0.02 || (layered?.totalLnShiftNow ?? 0) > 0.02;

  /// Interpolates available receptor sensitivity R(t) at any epoch hour [timeH].
  double interpolateReceptorR(double timeH) {
    if (curveTimeH.isEmpty || receptorR.isEmpty) return 1.0;
    if (timeH <= curveTimeH.first) return 1.0;
    if (timeH >= curveTimeH.last) {
      final dt = timeH - curveTimeH.last;
      final tLast = (1.0 - receptorR.last).clamp(0.0, 1.0);
      final kRec = effectiveKRec ?? profile.kRec;
      final tDecayed = tLast * math.exp(-kRec * dt);
      return (1.0 - tDecayed).clamp(0.0, 1.0);
    }
    var lo = 0;
    var hi = curveTimeH.length - 1;
    while (lo + 1 < hi) {
      final mid = (lo + hi) >> 1;
      if (curveTimeH[mid] <= timeH) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final t0 = curveTimeH[lo];
    final t1 = curveTimeH[hi];
    final span = t1 - t0;
    if (span <= 1e-9) return receptorR[lo].clamp(0.0, 1.0);
    final frac = ((timeH - t0) / span).clamp(0.0, 1.0);
    return (receptorR[lo] + (receptorR[hi] - receptorR[lo]) * frac).clamp(
      0.0,
      1.0,
    );
  }

  /// Interpolates continuous tolerance `1 - R(t)` in [0, 1] at [timeH].
  double interpolateTolerance(double timeH) =>
      (1.0 - interpolateReceptorR(timeH)).clamp(0.0, 1.0);

  /// Single-source causal `EC50` right-shift multiplier `S(t) >= 1.0` at
  /// [timeH]: uses the 3-timescale layered trajectory when a recognized
  /// receptor class is present, otherwise falls back to the legacy 1-ODE
  /// receptor curve `1 / R(t)`. Never blends both tracks with `max(...)`.
  double interpolateShiftFactor(double timeH) {
    final l = layered;
    if (l != null &&
        l.receptorClass != ToleranceReceptorClass.unknown &&
        l.timeH.isNotEmpty) {
      return l.interpolateShiftFactor(timeH);
    }
    return 1.0 / math.max(0.01, interpolateReceptorR(timeH));
  }

  /// Single-source causal safety-endpoint `EC50` right-shift multiplier
  /// `S_safe(t) >= 1.0` at [timeH] (e.g. opioid respiratory or stimulant
  /// pressor tolerance), falling back to 35% blunting of desired-effect shift
  /// when no split safety endpoint exists.
  double interpolateSafetyShiftFactor(double timeH) {
    final l = layered;
    if (l != null &&
        l.receptorClass != ToleranceReceptorClass.unknown &&
        l.safetyShiftSeries != null &&
        l.safetyShiftSeries!.isNotEmpty) {
      return l.interpolateSafetyShiftFactor(timeH) ?? 1.0;
    }
    final shift = interpolateShiftFactor(timeH);
    return 1.0 + 0.35 * (shift - 1.0);
  }
}

const Map<String, ToleranceProfile> _kCuratedProfiles = {
  'journal_dxm': ToleranceProfile(
    halfDays: 5.0,
    zeroDays: 10.5,
    halfRangeDays: (3, 7),
    zeroRangeDays: (7, 14),
    buildSpeed: ToleranceBuildSpeed.prolonged,
    kDown: 0.048,
    crossToleranceGroup: 'dissociatives',
  ),
  'journal_ketamine': ToleranceProfile(
    halfDays: 5.0,
    zeroDays: 10.5,
    halfRangeDays: (3, 7),
    zeroRangeDays: (7, 14),
    buildSpeed: ToleranceBuildSpeed.prolonged,
    kDown: 0.055,
    crossToleranceGroup: 'dissociatives',
  ),
  'journal_quetiapine': ToleranceProfile(
    halfDays: 5.0,
    zeroDays: 12.0,
    halfRangeDays: (3, 7),
    zeroRangeDays: (7, 14),
    buildSpeed: ToleranceBuildSpeed.oneWeek,
    kDown: 0.024,
    crossToleranceGroup: 'antipsychotics',
  ),
  'journal_alprazolam': ToleranceProfile(
    halfDays: 5.5,
    zeroDays: 14.0,
    halfRangeDays: (3, 7),
    zeroRangeDays: (7, 14),
    buildSpeed: ToleranceBuildSpeed.fewDays,
    kDown: 0.026,
    crossToleranceGroup: 'benzodiazepines',
  ),
  'journal_lorazepam': ToleranceProfile(
    halfDays: 5.5,
    zeroDays: 14.0,
    halfRangeDays: (3, 7),
    zeroRangeDays: (7, 14),
    buildSpeed: ToleranceBuildSpeed.fewDays,
    kDown: 0.025,
    crossToleranceGroup: 'benzodiazepines',
  ),
  'journal_diazepam': ToleranceProfile(
    halfDays: 10.5,
    zeroDays: 21.0,
    halfRangeDays: (7, 14),
    zeroRangeDays: (14, 28),
    buildSpeed: ToleranceBuildSpeed.oneWeek,
    kDown: 0.0065,
    crossToleranceGroup: 'benzodiazepines',
  ),
  'journal_clonazepam': ToleranceProfile(
    halfDays: 10.0,
    zeroDays: 21.0,
    halfRangeDays: (7, 14),
    zeroRangeDays: (14, 28),
    buildSpeed: ToleranceBuildSpeed.oneWeek,
    kDown: 0.0068,
    crossToleranceGroup: 'benzodiazepines',
  ),
  'journal_zolpidem': ToleranceProfile(
    halfDays: 4.0,
    zeroDays: 10.0,
    halfRangeDays: (3, 5),
    zeroRangeDays: (7, 14),
    buildSpeed: ToleranceBuildSpeed.fewDays,
    kDown: 0.045,
    crossToleranceGroup: 'benzodiazepines',
  ),
  'journal_pregabalin': ToleranceProfile(
    halfDays: 4.0,
    zeroDays: 10.0,
    halfRangeDays: (3, 5),
    zeroRangeDays: (7, 14),
    buildSpeed: ToleranceBuildSpeed.fewDays,
    kDown: 0.045,
    crossToleranceGroup: 'gabapentinoids',
  ),
  'journal_gabapentin': ToleranceProfile(
    halfDays: 3.5,
    zeroDays: 7.0,
    halfRangeDays: (2, 4),
    zeroRangeDays: (5, 10),
    buildSpeed: ToleranceBuildSpeed.fewDays,
    kDown: 0.045,
    crossToleranceGroup: 'gabapentinoids',
  ),
  'journal_tianeptine': ToleranceProfile(
    halfDays: 4.0,
    zeroDays: 10.0,
    halfRangeDays: (3, 5),
    zeroRangeDays: (7, 14),
    buildSpeed: ToleranceBuildSpeed.fewDays,
    kDown: 0.065,
    crossToleranceGroup: 'opioids',
  ),
  'journal_lsd': ToleranceProfile(
    halfDays: 6.0,
    zeroDays: 14.0,
    halfRangeDays: (5, 7),
    zeroRangeDays: (12, 14),
    buildSpeed: ToleranceBuildSpeed.immediate,
    kDown: 0.34,
    crossToleranceGroup: 'psychedelics',
  ),
  'journal_psilocybin': ToleranceProfile(
    halfDays: 5.0,
    zeroDays: 12.0,
    halfRangeDays: (3, 7),
    zeroRangeDays: (7, 14),
    buildSpeed: ToleranceBuildSpeed.immediate,
    kDown: 0.32,
    crossToleranceGroup: 'psychedelics',
  ),
  'journal_mdma': ToleranceProfile(
    halfDays: 10.5,
    zeroDays: 28.0,
    halfRangeDays: (7, 14),
    zeroRangeDays: (21, 28),
    buildSpeed: ToleranceBuildSpeed.rapidRepeated,
    kDown: 0.22,
    crossToleranceGroup: 'empathogens',
  ),
  'journal_mda': ToleranceProfile(
    halfDays: 10.5,
    zeroDays: 28.0,
    halfRangeDays: (7, 14),
    zeroRangeDays: (21, 28),
    buildSpeed: ToleranceBuildSpeed.rapidRepeated,
    kDown: 0.22,
    crossToleranceGroup: 'empathogens',
  ),
  'journal_caffeine': ToleranceProfile(
    halfDays: 4.0,
    zeroDays: 10.0,
    halfRangeDays: (3, 5),
    zeroRangeDays: (7, 12),
    buildSpeed: ToleranceBuildSpeed.oneWeek,
    kDown: 0.036,
    crossToleranceGroup: 'xanthines',
  ),
  'journal_nicotine': ToleranceProfile(
    halfDays: 3.0,
    zeroDays: 10.0,
    halfRangeDays: (2, 4),
    zeroRangeDays: (7, 14),
    buildSpeed: ToleranceBuildSpeed.fewDays,
    kDown: 0.065,
    crossToleranceGroup: 'nicotinics',
  ),
  'journal_alcohol': ToleranceProfile(
    halfDays: 5.0,
    zeroDays: 10.5,
    halfRangeDays: (3, 7),
    zeroRangeDays: (7, 14),
    buildSpeed: ToleranceBuildSpeed.prolonged,
    kDown: 0.040,
    crossToleranceGroup: 'gabaergics',
  ),
  'journal_cannabis': ToleranceProfile(
    halfDays: 5.0,
    zeroDays: 14.0,
    halfRangeDays: (3, 7),
    zeroRangeDays: (7, 14),
    buildSpeed: ToleranceBuildSpeed.prolonged,
    kDown: 0.038,
    crossToleranceGroup: 'cannabinoids',
  ),
  'journal_amphetamine': ToleranceProfile(
    halfDays: 5.0,
    zeroDays: 10.5,
    halfRangeDays: (3, 7),
    zeroRangeDays: (7, 14),
    buildSpeed: ToleranceBuildSpeed.prolonged,
    kDown: 0.030,
    crossToleranceGroup: 'stimulants',
  ),
  'journal_methylphenidate': ToleranceProfile(
    halfDays: 4.5,
    zeroDays: 10.5,
    halfRangeDays: (3, 7),
    zeroRangeDays: (7, 14),
    buildSpeed: ToleranceBuildSpeed.prolonged,
    kDown: 0.044,
    crossToleranceGroup: 'stimulants',
  ),
  'journal_modafinil': ToleranceProfile(
    halfDays: 3.5,
    zeroDays: 7.0,
    halfRangeDays: (2, 5),
    zeroRangeDays: (7, 10),
    buildSpeed: ToleranceBuildSpeed.oneWeek,
    kDown: 0.024,
    crossToleranceGroup: 'stimulants',
  ),
};

/// Returns whether [drug] participates in acute psychoactive tolerance prediction.
/// Steady-state maintenance therapies (SSRIs, SNRIs, TCAs, mood stabilizers,
/// long-term antipsychotics, and endocrine HRT medications) are excluded.
bool isToleranceTrackedDrug(DrugRecord? drug) {
  if (drug == null) return false;
  if (isMaintenanceDrug(drug)) return false;
  if (drug.source == DrugSource.hrt) return false;
  if (isEffectJournalDrug(drug)) return true;
  if (_kCuratedProfiles.containsKey(drug.drugId)) return true;
  final ddi = (drug.ddiClass ?? '').toLowerCase();
  if (ddi.isNotEmpty && ddi != 'hrt_endocrine') return true;
  final cat = (drug.category ?? '').toLowerCase();
  return const {
    'dissociative',
    'psychedelic',
    'stimulant',
    'opioid',
    'depressant',
    'empathogen',
    'cannabinoid',
    'deliriant',
  }.contains(cat);
}

/// Resolves the PsychonautWiki + PK/PD receptor downregulation profile for [drug].
ToleranceProfile? resolveToleranceProfile(DrugRecord? drug) {
  if (!isToleranceTrackedDrug(drug) || drug == null) return null;

  final curated = _kCuratedProfiles[drug.drugId];
  if (curated != null) return curated;

  final nameLow = drug.name.toLowerCase();
  if (nameLow.contains('dextromethorphan') || nameLow == 'dxm') {
    return _kCuratedProfiles['journal_dxm'];
  }
  if (nameLow.contains('quetiapine')) {
    return _kCuratedProfiles['journal_quetiapine'];
  }
  if (nameLow.contains('alprazolam')) {
    return _kCuratedProfiles['journal_alprazolam'];
  }
  if (nameLow.contains('clonazepam')) {
    return _kCuratedProfiles['journal_clonazepam'];
  }
  if (nameLow.contains('diazepam')) {
    return _kCuratedProfiles['journal_diazepam'];
  }
  if (nameLow.contains('lorazepam')) {
    return _kCuratedProfiles['journal_lorazepam'];
  }
  if (nameLow.contains('pregabalin')) {
    return _kCuratedProfiles['journal_pregabalin'];
  }
  if (nameLow.contains('gabapentin')) {
    return _kCuratedProfiles['journal_gabapentin'];
  }
  if (nameLow.contains('tianeptine')) {
    return _kCuratedProfiles['journal_tianeptine'];
  }

  final ddi = (drug.ddiClass ?? '').toLowerCase();
  final cat = (drug.category ?? '').toLowerCase();
  final hlH = drug.parameters['half_life'] ?? 8.0;

  // Guard generic class fallbacks against long-half-life exposure blowup:
  // a drug that stays near steady-state 24h/day integrates much more S(t)dt
  // than a 6-10h drug, so scale kDown down smoothly for half_life > 12h.
  ToleranceProfile scaleForHalfLife(ToleranceProfile base) {
    if (hlH <= 12.0 || base.buildSpeed == ToleranceBuildSpeed.immediate) {
      return base;
    }
    final factor = math
        .pow(10.0 / hlH, 0.55)
        .toDouble()
        .clamp(0.32, 1.0);
    return ToleranceProfile(
      halfDays: base.halfDays,
      zeroDays: base.zeroDays,
      halfRangeDays: base.halfRangeDays,
      zeroRangeDays: base.zeroRangeDays,
      buildSpeed: base.buildSpeed,
      kDown: base.kDown * factor,
      hillN: base.hillN,
      crossToleranceGroup: base.crossToleranceGroup,
    );
  }

  if (ddi == 'dxm' || ddi == 'dissociative' || cat == 'dissociative') {
    return scaleForHalfLife(
      const ToleranceProfile(
        halfDays: 5.0,
        zeroDays: 10.5,
        halfRangeDays: (3, 7),
        zeroRangeDays: (7, 14),
        buildSpeed: ToleranceBuildSpeed.prolonged,
        kDown: 0.048,
        crossToleranceGroup: 'dissociatives',
      ),
    );
  }
  if (ddi == 'benzodiazepine') {
    return scaleForHalfLife(
      const ToleranceProfile(
        halfDays: 6.0,
        zeroDays: 14.0,
        halfRangeDays: (4, 8),
        zeroRangeDays: (10, 21),
        buildSpeed: ToleranceBuildSpeed.oneWeek,
        kDown: 0.028,
        crossToleranceGroup: 'benzodiazepines',
      ),
    );
  }
  if (ddi == 'psychedelic' || cat == 'psychedelic') {
    return const ToleranceProfile(
      halfDays: 5.5,
      zeroDays: 14.0,
      halfRangeDays: (5, 7),
      zeroRangeDays: (10, 14),
      buildSpeed: ToleranceBuildSpeed.immediate,
      kDown: 0.33,
      crossToleranceGroup: 'psychedelics',
    );
  }
  if (ddi == 'mdma_empathogen' || cat == 'empathogen') {
    return const ToleranceProfile(
      halfDays: 10.5,
      zeroDays: 28.0,
      halfRangeDays: (7, 14),
      zeroRangeDays: (21, 28),
      buildSpeed: ToleranceBuildSpeed.rapidRepeated,
      kDown: 0.22,
      crossToleranceGroup: 'empathogens',
    );
  }
  if (ddi == 'opioid' || ddi == 'tramadol' || cat == 'opioid') {
    return scaleForHalfLife(
      const ToleranceProfile(
        halfDays: 5.0,
        zeroDays: 10.5,
        halfRangeDays: (3, 7),
        zeroRangeDays: (7, 14),
        buildSpeed: ToleranceBuildSpeed.fewDays,
        kDown: 0.045,
        crossToleranceGroup: 'opioids',
      ),
    );
  }
  if (ddi == 'caffeine') {
    return _kCuratedProfiles['journal_caffeine'];
  }
  if (ddi == 'stimulant' || cat == 'stimulant') {
    return scaleForHalfLife(
      const ToleranceProfile(
        halfDays: 5.0,
        zeroDays: 10.5,
        halfRangeDays: (3, 7),
        zeroRangeDays: (7, 14),
        buildSpeed: ToleranceBuildSpeed.prolonged,
        kDown: 0.036,
        crossToleranceGroup: 'stimulants',
      ),
    );
  }
  if (ddi == 'cannabis' || cat == 'cannabinoid') {
    return scaleForHalfLife(
      const ToleranceProfile(
        halfDays: 5.0,
        zeroDays: 14.0,
        halfRangeDays: (3, 7),
        zeroRangeDays: (7, 14),
        buildSpeed: ToleranceBuildSpeed.prolonged,
        kDown: 0.038,
        crossToleranceGroup: 'cannabinoids',
      ),
    );
  }
  if (cat == 'antipsychotic') {
    return scaleForHalfLife(
      const ToleranceProfile(
        halfDays: 5.0,
        zeroDays: 12.0,
        halfRangeDays: (3, 7),
        zeroRangeDays: (7, 14),
        buildSpeed: ToleranceBuildSpeed.oneWeek,
        kDown: 0.024,
        crossToleranceGroup: 'antipsychotics',
      ),
    );
  }
  if (ddi == 'gabapentinoid') {
    return scaleForHalfLife(
      const ToleranceProfile(
        halfDays: 4.0,
        zeroDays: 10.0,
        halfRangeDays: (3, 5),
        zeroRangeDays: (7, 14),
        buildSpeed: ToleranceBuildSpeed.fewDays,
        kDown: 0.045,
        crossToleranceGroup: 'gabapentinoids',
      ),
    );
  }
  if (ddi == 'sedating_antidepressant' || cat == 'antidepressant') {
    return scaleForHalfLife(
      const ToleranceProfile(
        halfDays: 7.0,
        zeroDays: 14.0,
        halfRangeDays: (5, 7),
        zeroRangeDays: (14, 21),
        buildSpeed: ToleranceBuildSpeed.oneWeek,
        kDown: 0.022,
        crossToleranceGroup: 'antidepressants',
      ),
    );
  }
  if (ddi == 'alcohol' || ddi == 'alcohol_ghb' || cat == 'depressant') {
    return scaleForHalfLife(
      const ToleranceProfile(
        halfDays: 5.0,
        zeroDays: 10.5,
        halfRangeDays: (3, 7),
        zeroRangeDays: (7, 14),
        buildSpeed: ToleranceBuildSpeed.fewDays,
        kDown: 0.036,
        crossToleranceGroup: 'gabaergics',
      ),
    );
  }
  if (cat == 'deliriant') {
    return scaleForHalfLife(
      const ToleranceProfile(
        halfDays: 4.0,
        zeroDays: 10.0,
        halfRangeDays: (3, 5),
        zeroRangeDays: (7, 14),
        buildSpeed: ToleranceBuildSpeed.fewDays,
        kDown: 0.048,
        crossToleranceGroup: 'deliriants',
      ),
    );
  }
  return scaleForHalfLife(
    const ToleranceProfile(
      halfDays: 4.0,
      zeroDays: 10.0,
      halfRangeDays: (3, 7),
      zeroRangeDays: (7, 14),
      buildSpeed: ToleranceBuildSpeed.prolonged,
      kDown: 0.034,
    ),
  );
}

List<(double, double)> _mergeIntervals(List<(double, double)> raw) {
  if (raw.isEmpty) return const [];
  final sorted = [...raw]..sort((a, b) => a.$1.compareTo(b.$1));
  final out = <(double, double)>[sorted.first];
  for (var i = 1; i < sorted.length; i++) {
    final cur = sorted[i];
    final last = out.last;
    if (cur.$1 <= last.$2 + 1e-6) {
      out[out.length - 1] = (last.$1, math.max(last.$2, cur.$2));
    } else {
      out.add(cur);
    }
  }
  return out;
}

List<(double, double)> _subtractIntervals(
  List<(double, double)> base,
  List<(double, double)> cutouts,
) {
  if (base.isEmpty) return const [];
  if (cutouts.isEmpty) return base;
  final result = <(double, double)>[];
  for (final b in base) {
    var curStart = b.$1;
    final bEnd = b.$2;
    for (final c in cutouts) {
      if (c.$2 <= curStart) continue;
      if (c.$1 >= bEnd) break;
      if (c.$1 > curStart) {
        result.add((curStart, math.min(bEnd, c.$1)));
      }
      curStart = math.max(curStart, c.$2);
      if (curStart >= bEnd) break;
    }
    if (curStart < bEnd) {
      result.add((curStart, bEnd));
    }
  }
  return result;
}

SimulationOutput? _matchPkSeries(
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

EffectSeries? _matchEffectSeries(
  DrugRecord drug,
  List<EffectSeries>? effectSeries,
) {
  if (effectSeries == null || effectSeries.isEmpty) return null;
  for (final s in effectSeries) {
    if (s.drugId == drug.drugId && s.timeH.isNotEmpty) return s;
  }
  return null;
}

/// Fixed reference adult body weight (kg) used when converting a population
/// `common` dose (e.g. `mg`, `µg`, `g`) into a plasma reference `EC50`.
///
/// Using a fixed reference weight prevents body weight from cancelling out
/// in `C(t) / EC50` when the user logs an absolute mass dose: lighter patients
/// reach higher `C(t)` against the same receptor `EC50` than heavier patients.
const double kEc50ReferenceWeightKg = 70.0;

bool _isWeightNormalizedDoseUnit(String unit) {
  final u = unit.trim().toLowerCase().replaceAll('μ', 'µ');
  return u.endsWith('/kg');
}

/// Estimates baseline naive `EC50` in [pk]'s display units by computing the
/// analytical single-dose peak concentration of a standard `common` dose for
/// a 70 kg reference adult.
///
/// Using a fixed plasma concentration `EC50` guarantees that:
/// - A single common dose at the 70 kg reference weight peaks near `E = 50%`
/// - Absolute mass doses (`mg`/`g`) produce stronger `C(t) / EC50` in lighter
///   individuals and weaker `C(t) / EC50` in heavier individuals (no weight
///   cancellation)
/// - `EC50` stays invariant regardless of how large or stacked the user's doses are
/// - Both the receptor downregulation ODE and the subjective effect Hill curve
///   share the exact same concentration reference scale.
///
/// For `scope: 'daily'` tiers the anchor is the steady-state average
/// concentration at the common daily dose, not a single-dose peak
/// (see [Ec50Anchor.dailySteadyStateAverage]).

/// How an [estimateSubstanceEc50Detailed] anchor was derived.
enum Ec50Anchor {
  /// Peak concentration of a single `common` dose (`scope: 'single'`).
  singleCommonPeak,

  /// Steady-state average concentration at a `common` **daily** dose
  /// (`scope: 'daily'`): `Css,avg = F * (daily dose / 24 h) / CL`.
  /// A daily `common` must not be anchored as if the whole day's dose
  /// were taken at once.
  dailySteadyStateAverage,

  /// No usable tier anchor (missing tiers, or a tier unit without a
  /// mass equivalent such as IU without potency / seeds / µg/h):
  /// fell back to a fraction of the observed PK peak.
  pkPeakFallback,
}

/// [estimateSubstanceEc50] plus the anchor provenance, so consumers can
/// tell a daily-scope steady-state anchor from a single-dose peak.
({double ec50, Ec50Anchor anchor}) estimateSubstanceEc50Detailed({
  required DrugRecord drug,
  required SimulationOutput pk,
  required double weightKg,
}) {
  var pkPeak = 0.0;
  for (final v in pk.effectiveConcentrations) {
    if (v > pkPeak) pkPeak = v;
  }

  final tiers = getDosageTiers(drug);
  final commonAmt = (tiers != null && tiers.common > 0)
      ? tiers.common
      : (drug.parameters['common_dose_mg'] ?? 0.0);
  final commonUnit = (tiers != null && tiers.common > 0) ? tiers.unit : 'mg';

  if (commonAmt > 0 && weightKg > 0) {
    final displayUnit = pk.displayUnit.isNotEmpty ? pk.displayUnit : 'mg/L';
    final density = drug.parameters['density_g_per_ml'] ?? 1.0;
    final refWeightKg = _isWeightNormalizedDoseUnit(commonUnit)
        ? weightKg
        : kEc50ReferenceWeightKg;
    final commonMg = tryDoseToMg(
      commonAmt,
      commonUnit,
      densityGPerMl: density,
      weightKg: refWeightKg,
      iuPotencyMgPerIu: drug.parameters['iu_potency_mg_per_iu'],
    );
    double estDisplay;
    if (commonMg == null) {
      // Tier unit has no mass equivalent with the context available
      // (IU without potency, seeds, µg/h rate): no tier anchor.
      estDisplay = 0.0;
    } else if (drug.modelType == ModelType.widmarkBac) {
      final rawR = drug.parameters['widmark_r'];
      final widmarkR = (rawR != null && rawR > 0) ? rawR : 0.615;
      final vdDl = widmarkR * refWeightKg * 10.0;
      final estMgDl = vdDl > 0 ? (0.88 * commonMg / vdDl) : 50.0;
      estDisplay = convertConcentration(
        estMgDl,
        'mg/dL',
        displayUnit,
        drug.molecularWeight,
      );
    } else {
      // True Vd: restore (Vd/F)*F when the stated value is apparent,
      // matching the simulation scale (see VdBasis).
      final vd = drug.effectiveVdPerKg() ?? 1.0;
      final vdMl = vd * refWeightKg * 1000.0;
      final rawBio = drug.parameters['bioavailability'];
      final f = (rawBio != null && rawBio.isFinite && rawBio > 0)
          ? rawBio
          : 0.85;
      final rawKa = drug.parameters['ka'];
      final ka = (rawKa != null && rawKa.isFinite && rawKa > 0) ? rawKa : 1.5;
      final hl = drug.parameters['half_life'];
      final rawKc = drug.parameters['k_clear'];
      // Match one_comp.dart priority: half_life takes precedence over k_clear.
      final ke = (hl != null && hl.isFinite && hl > 0)
          ? math.ln2 / hl
          : ((rawKc != null && rawKc.isFinite && rawKc > 0) ? rawKc : 0.12);
      final rawEq = drug.parameters['equivalence_factor'];
      final eqFactor = (rawEq != null && rawEq.isFinite && rawEq > 0)
          ? rawEq
          : 1.0;
      final unitFactor = mgPerMlToUnitFactor(displayUnit, drug.molecularWeight);
      if (tiers != null && tiers.scope == 'daily' && ke > 0 && vdMl > 0) {
        // Daily-scope common is a 24 h total: anchor EC50 to the
        // steady-state average concentration it produces,
        // Css,avg = F * (dose/24h) / CL with CL = ke * Vd, instead of
        // the peak of the whole day's dose taken at once.
        estDisplay =
            (commonMg * eqFactor * f / (24.0 * ke * vdMl)) * unitFactor;
      } else {
        double peakFrac = 0.85;
        if (ka > 0 && ke > 0) {
          if ((ka - ke).abs() > 1e-4) {
            final tMax = math.log(ka / ke) / (ka - ke);
            peakFrac = math.exp(-ke * tMax).clamp(1e-4, 1.0);
          } else {
            peakFrac = math.exp(-1.0);
          }
        }
        estDisplay = vdMl > 0
            ? (commonMg * eqFactor * f * peakFrac / vdMl) * unitFactor
            : 0.0;
      }
    }
    if (estDisplay.isFinite && estDisplay > 1e-9) {
      return (
        ec50: estDisplay,
        anchor: (tiers != null && tiers.scope == 'daily')
            ? Ec50Anchor.dailySteadyStateAverage
            : Ec50Anchor.singleCommonPeak,
      );
    }
  }
  return (
    ec50: pkPeak > 1e-9 ? pkPeak * 0.55 : 1.0,
    anchor: Ec50Anchor.pkPeakFallback,
  );
}

double estimateSubstanceEc50({
  required DrugRecord drug,
  required SimulationOutput pk,
  required double weightKg,
}) => estimateSubstanceEc50Detailed(
  drug: drug,
  pk: pk,
  weightKg: weightKg,
).ec50;

double _interpSeries(List<double> xs, List<double> ys, double x) {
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

double _evalStimulusAt({
  required double timeH,
  required DrugRecord drug,
  required ToleranceProfile profile,
  required List<DoseRecord> drugDoses,
  SimulationOutput? pk,
  double? pkEc50,
  EffectSeries? effect,
}) {
  // 1. Saturated PK receptor occupancy S(t) = C(t) / (C(t) + EC50) in [0, 1)
  if (pk != null && pkEc50 != null && pkEc50 > 1e-9) {
    final c = _interpSeries(pk.timeH, pk.effectiveConcentrations, timeH);
    if (c <= 1e-9) return 0.0;
    final n = profile.hillN;
    if ((n - 1.0).abs() <= 1e-6) {
      return (c / (c + pkEc50)).clamp(0.0, 1.0);
    }
    final ratio = c / pkEc50;
    final rn = math.pow(ratio, n).toDouble();
    return (rn / (rn + 1.0)).clamp(0.0, 1.0);
  }

  // 2. Effect-curve fallback (tracks PD duration when PK model is unavailable)
  if (effect != null && effect.timeH.isNotEmpty) {
    final raw = effect.rawIntensity.isNotEmpty
        ? effect.rawIntensity
        : effect.intensity;
    return _interpSeries(effect.timeH, raw, timeH).clamp(0.0, 1.0);
  }

  // 3. Analytical dose-pulse fallback when called without precomputed PK/PD
  final halfLifeH = (drug.parameters['half_life'] ?? 6.0).clamp(1.0, 48.0);
  final tPeakH = math.min(3.0, math.max(0.5, halfLifeH * 0.4));
  var survival = 1.0;
  for (final d in drugDoses) {
    final dt = timeH - d.timestamp;
    if (dt < 0 || dt > halfLifeH * 8.0) continue;
    final pulse = (dt / tPeakH) * math.exp(1.0 - dt / tPeakH);
    final contrib = (0.78 * pulse).clamp(0.0, 0.95);
    survival *= 1.0 - contrib;
  }
  return (1.0 - survival).clamp(0.0, 1.0);
}

/// Fixed biological receptor-pool recovery half-lives (days) decoupled from
/// individual drug PK elimination half-lives.
///
/// Using an intrinsic pool turnover rate prevents future doses from
/// retroactively altering past tolerance trajectories and avoids double-counting
/// long PK half-lives (already reflected in sustained receptor drive `S(t)`).
const Map<String, double> _kPoolRecoveryHalfDays = {
  'dissociatives': 5.0,
  'antipsychotics': 5.0,
  'benzodiazepines': 5.5,
  'gabapentinoids': 3.5,
  'opioids': 4.0,
  'psychedelics': 5.0,
  'empathogens': 14.0,
  'xanthines': 3.0,
  'nicotinics': 3.0,
  'gabaergics': 5.0,
  'cannabinoids': 5.0,
  'stimulants': 4.5,
  'antidepressants': 7.0,
  'deliriants': 4.0,
};

/// Partial bidirectional cross-tolerance drive weights between distinct
/// cross-tolerance pools sharing overlapping receptor mechanisms (e.g. ethanol
/// and benzodiazepines acting as positive allosteric modulators on GABA_A).
const Map<String, Map<String, double>> _kPartialCrossToleranceWeights = {
  'benzodiazepines': {'gabaergics': 0.45},
  'gabaergics': {'benzodiazepines': 0.45},
};

double _resolveCausalPoolKRec(String? crossGroup, ToleranceProfile fallback) {
  if (crossGroup != null && crossGroup.isNotEmpty) {
    final poolHalfDays = _kPoolRecoveryHalfDays[crossGroup];
    if (poolHalfDays != null && poolHalfDays > 0) {
      return math.ln2 / (poolHalfDays * 24.0);
    }
  }
  return fallback.kRec;
}

List<double> _buildOdeGrid({
  required double startH,
  required double endH,
  required List<double> anchorTimes,
}) {
  final span = math.max(12.0, endH - startH);
  // Keep steps <= 0.5h for short spans and bounded <= 720 points for multi-month spans
  final baseStep = math.max(0.5, span / 640.0);
  final points = <double>[];
  for (var t = startH; t < endH; t += baseStep) {
    points.add(t);
  }
  points.add(endH);

  // Inject dose anchor points + fixed local post-dose offsets so acute peaks
  // and washout curves remain accurate and stable across multi-month spans.
  const localOffsets = [
    0.0,
    0.5,
    1.0,
    2.0,
    4.0,
    6.0,
    10.0,
    16.0,
    24.0,
    36.0,
    48.0,
    72.0,
  ];
  for (final a in anchorTimes) {
    for (final off in localOffsets) {
      final t = a + off;
      if (t >= startH && t <= endH) points.add(t);
    }
  }
  points.sort();

  // Deduplicate close timestamps (< 1e-3 h)
  final clean = <double>[points.first];
  for (var i = 1; i < points.length; i++) {
    if (points[i] - clean.last > 1e-3) {
      clean.add(points[i]);
    }
  }
  return clean;
}

/// Computes both Journal-style tolerance bars and continuous PK/PD receptor
/// downregulation ODE curves `1 - R(t)` across all tolerance-tracked substances.
///
/// The ODE is integrated via exact piecewise-constant exponential Euler:
///   dR/dt = kRec * (1 - R(t)) - kDown * S(t) * R(t)
/// ensuring unconditional stability in `R(t) in (0, 1]` for single, repeated,
/// and chronic stacked dosing.
List<SubstanceToleranceState> computeToleranceStates({
  required List<DoseRecord> doses,
  required DrugRecord? Function(String drugId) resolveDrug,
  required double referenceTimeH,
  List<SimulationOutput>? pkResults,
  List<EffectSeries>? effectSeries,
  double weightKg = 60.0,
  UserPhysiology? physiology,
  double? upToTimeH,
  double? windowStartH,
  double? windowEndH,
}) {
  final effectiveWeightKg = physiology?.safeWeightKg ?? weightKg;
  final buckets =
      <
        String,
        ({
          DrugRecord drug,
          ToleranceProfile profile,
          List<DoseRecord> doses,
          SimulationOutput? pk,
          double? pkEc50,
          EffectSeries? effect,
        })
      >{};

  var earliestH = double.infinity;
  var latestH = double.negativeInfinity;
  var maxZeroH = 168.0;

  for (final d in doses) {
    if (d.route.toLowerCase() == 'patchremove') continue;
    if (upToTimeH != null && d.timestamp > upToTimeH) continue;
    final drug = resolveDrug(d.drugId);
    final profile = resolveToleranceProfile(drug);
    if (drug == null || profile == null) continue;

    final bucket = buckets.putIfAbsent(drug.drugId, () {
      final pk = _matchPkSeries(drug, pkResults);
      final ec50 = pk != null
          ? estimateSubstanceEc50(
              drug: drug,
              pk: pk,
              weightKg: effectiveWeightKg,
            )
          : null;
      final eff = _matchEffectSeries(drug, effectSeries);
      return (
        drug: drug,
        profile: profile,
        doses: <DoseRecord>[],
        pk: pk,
        pkEc50: ec50,
        effect: eff,
      );
    });
    bucket.doses.add(d);
    if (d.timestamp < earliestH) earliestH = d.timestamp;
    if (d.timestamp > latestH) latestH = d.timestamp;
    if (profile.zeroHours > maxZeroH) maxZeroH = profile.zeroHours;
  }

  if (buckets.isEmpty) return const [];

  final simStartH = earliestH - 1.0;
  final simEndH = math.max(
    math.max(referenceTimeH + maxZeroH, latestH + maxZeroH),
    windowEndH ?? 0.0,
  );
  final anchorTimes = <double>[
    referenceTimeH,
    for (final b in buckets.values)
      for (final d in b.doses) d.timestamp,
  ];
  final grid = _buildOdeGrid(
    startH: simStartH,
    endH: simEndH,
    anchorTimes: anchorTimes,
  );

  // Pre-evaluate dimensionless normalized drive u_j(t) = (C_j / EC50_j)^n for
  // every tracked drug so drugs in the same cross-tolerance target group share
  // ONE unified receptor pool R_target(t) via competitive occupancy:
  //   U_group(t) = Σ w_j * u_j(t),  S_group(t) = U_group(t) / (1 + U_group(t))
  final ownDrive = <String, List<double>>{};
  for (final entry in buckets.values) {
    final uVals = List<double>.filled(grid.length, 0.0);
    for (var i = 0; i < grid.length; i++) {
      final t = grid[i];
      double u;
      if (entry.pk != null && entry.pkEc50 != null && entry.pkEc50! > 1e-9) {
        final c = _interpSeries(
          entry.pk!.timeH,
          entry.pk!.effectiveConcentrations,
          t,
        );
        if (c <= 1e-9) {
          u = 0.0;
        } else {
          final ratio = c / entry.pkEc50!;
          u = (entry.profile.hillN - 1.0).abs() <= 1e-6
              ? ratio
              : math.pow(ratio, entry.profile.hillN).toDouble();
          if (!u.isFinite) u = 1e6;
        }
      } else {
        final s = _evalStimulusAt(
          timeH: t,
          drug: entry.drug,
          profile: entry.profile,
          drugDoses: entry.doses,
          pk: entry.pk,
          pkEc50: entry.pkEc50,
          effect: entry.effect,
        ).clamp(0.0, 0.96);
        u = s > 1e-9 ? s / (1.0 - s) : 0.0;
      }
      uVals[i] = u;
    }
    ownDrive[entry.drug.drugId] = uVals;
  }

  // Group drug IDs by cross-tolerance class
  final byCrossGroup = <String, List<String>>{};
  for (final entry in buckets.values) {
    final g = entry.profile.crossToleranceGroup;
    if (g != null && g.isNotEmpty) {
      byCrossGroup.putIfAbsent(g, () => []).add(entry.drug.drugId);
    }
  }

  // Integrate ONE shared causal receptor ODE per cross-tolerance target group
  // using the pool's fixed biological receptor turnover constant `effKRec` and
  // instantaneous active drive weights (including partial cross-pool coupling
  // such as alcohol <-> benzodiazepines on GABA_A).
  ({List<double> rVals, List<double> tVals, double peakTol, double effKRec})
  integratePool(
    List<({String drugId, double weight})> contributors,
    double effKRec,
  ) {
    final rVals = List<double>.filled(grid.length, 1.0);
    final tVals = List<double>.filled(grid.length, 0.0);

    ({double sumU, double weightedDown}) evalDriveAt(int idx) {
      var sumU = 0.0;
      var weightedDown = 0.0;
      for (final c in contributors) {
        final u = ownDrive[c.drugId]![idx] * c.weight;
        if (u > 0) {
          sumU += u;
          weightedDown += u * buckets[c.drugId]!.profile.kDown;
        }
      }
      return (sumU: sumU, weightedDown: weightedDown);
    }

    var curR = 1.0;
    var peakTol = 0.0;
    var prev = evalDriveAt(0);
    var prevS = prev.sumU > 1e-9
        ? (prev.sumU / (1.0 + prev.sumU)).clamp(0.0, 1.0)
        : 0.0;

    for (var i = 1; i < grid.length; i++) {
      final dt = grid[i] - grid[i - 1];
      final cur = evalDriveAt(i);
      final curS = cur.sumU > 1e-9
          ? (cur.sumU / (1.0 + cur.sumU)).clamp(0.0, 1.0)
          : 0.0;
      if (dt > 0) {
        final sMid = 0.5 * (prevS + curS);
        final uMid = 0.5 * (prev.sumU + cur.sumU);
        final kDownMid = uMid > 1e-12
            ? 0.5 * (prev.weightedDown + cur.weightedDown) / uMid
            : 0.0;
        final lambda = effKRec + kDownMid * sMid;
        final rInf = lambda > 1e-12 ? (effKRec / lambda) : 1.0;
        // Positivity guard floor (0.01 -> max 100x EC50 shift) avoids division
        // blowup while preserving steep psychedelic equilibria (e.g. LSD ~0.017).
        curR = (rInf + (curR - rInf) * math.exp(-lambda * dt)).clamp(0.01, 1.0);
      }
      rVals[i] = curR;
      final tol = (1.0 - curR).clamp(0.0, 1.0);
      tVals[i] = tol;
      if (tol > peakTol) peakTol = tol;
      prev = cur;
      prevS = curS;
    }

    return (rVals: rVals, tVals: tVals, peakTol: peakTol, effKRec: effKRec);
  }

  final sharedGroupPools =
      <
        String,
        ({
          List<double> rVals,
          List<double> tVals,
          double peakTol,
          double effKRec,
        })
      >{};
  for (final gEntry in byCrossGroup.entries) {
    final groupKey = gEntry.key;
    final contributors = <({String drugId, double weight})>[
      for (final id in gEntry.value) (drugId: id, weight: 1.0),
    ];
    final partialMap = _kPartialCrossToleranceWeights[groupKey];
    if (partialMap != null) {
      for (final pEntry in partialMap.entries) {
        final peerIds = byCrossGroup[pEntry.key];
        if (peerIds == null) continue;
        for (final peerId in peerIds) {
          contributors.add((drugId: peerId, weight: pEntry.value));
        }
      }
    }
    final effKRec = _resolveCausalPoolKRec(
      groupKey,
      buckets[gEntry.value.first]!.profile,
    );
    sharedGroupPools[groupKey] = integratePool(contributors, effKRec);
  }

  // Build causal 24 h dose-escalation ratio series & standalone occupancy series
  // for the 3-timescale log-shift tolerance engine (`layered_tolerance.dart`).
  final escalationByDrug = <String, List<double>>{};
  final occByDrug = <String, List<double>>{};
  final classByDrug = <String, ToleranceReceptorClass>{};

  for (final entry in buckets.values) {
    final drug = entry.drug;
    final id = drug.drugId;
    final cls = resolveToleranceReceptorClass(
      drug,
      crossToleranceGroup: entry.profile.crossToleranceGroup,
    );
    classByDrug[id] = cls;

    final uVals = ownDrive[id]!;
    occByDrug[id] = [
      for (final u in uVals) u > 1e-9 ? (u / (1.0 + u)).clamp(0.0, 1.0) : 0.0,
    ];

    final sortedDoses = List<DoseRecord>.from(entry.doses)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    final firstRoute = sortedDoses.isNotEmpty ? sortedDoses.first.route : 'oral';
    final ceilingMg = resolveHeavyEscalationCeilingMg(drug, firstRoute);
    final escSeries = List<double>.filled(grid.length, 0.0);
    if (ceilingMg != null && ceilingMg > 0) {
      var left = 0;
      var right = 0;
      var rollingSum = 0.0;
      for (var i = 0; i < grid.length; i++) {
        final t = grid[i];
        while (right < sortedDoses.length &&
            sortedDoses[right].timestamp <= t) {
          rollingSum += math.max(0.0, sortedDoses[right].doseAmount);
          right++;
        }
        while (left < right && sortedDoses[left].timestamp < t - 24.0) {
          rollingSum = math.max(0.0, rollingSum - sortedDoses[left].doseAmount);
          left++;
        }
        escSeries[i] = rollingSum / ceilingMg;
      }
    }
    escalationByDrug[id] = escSeries;
  }

  // Collect cross-class tolerance modulators (e.g. NMDA antagonists -> opioids).
  final modulatorsByTargetClass =
      <
        ToleranceReceptorClass,
        List<({String name, List<double> occupancyAtGrid, double muFactor})>
      >{};
  for (final entry in buckets.values) {
    final drug = entry.drug;
    final cls = classByDrug[drug.drugId]!;
    final edges = resolveToleranceModulationEdges(drug, cls);
    if (edges.isEmpty) continue;
    final label = drug.zhName?.isNotEmpty == true ? drug.zhName! : drug.name;
    final occ = occByDrug[drug.drugId]!;
    for (final edge in edges) {
      modulatorsByTargetClass
          .putIfAbsent(edge.targetClass, () => [])
          .add((name: label, occupancyAtGrid: occ, muFactor: edge.muFactor));
    }
  }

  final byReceptorClass = <ToleranceReceptorClass, List<String>>{};
  for (final entry in buckets.values) {
    final cls = classByDrug[entry.drug.drugId]!;
    if (cls != ToleranceReceptorClass.unknown) {
      byReceptorClass.putIfAbsent(cls, () => []).add(entry.drug.drugId);
    }
  }

  bool isAlcoholOrGhb(DrugRecord dr) {
    final ddi = (dr.ddiClass ?? '').toLowerCase();
    return dr.modelType == ModelType.widmarkBac ||
        ddi == 'alcohol' ||
        ddi == 'alcohol_ghb' ||
        ddi == 'gaba_b_agonist';
  }

  List<double> scaleDrive(List<double> src, double w) {
    if ((w - 1.0).abs() < 1e-9) return src;
    return [for (final v in src) v * w];
  }

  final sharedLayeredByClass =
      <ToleranceReceptorClass, LayeredToleranceSnapshot>{};
  for (final cEntry in byReceptorClass.entries) {
    final cls = cEntry.key;
    final memberIds = cEntry.value;
    // Only share class-wide parameters when no member has custom layer ceiling
    // overrides and (for GABA) when all members belong to the same subgroup
    // (alcohol/GHB vs benzodiazepines/Z-drugs use 0.50 partial cross-tolerance).
    final anyCustomKinetics = memberIds.any((id) {
      final tm = buckets[id]!.drug.toleranceModel;
      return tm != null &&
          (tm.acuteMax != null ||
              tm.adaptiveMax != null ||
              tm.deepMax != null ||
              tm.synthesisMax != null);
    });
    if (anyCustomKinetics) continue;
    if (cls == ToleranceReceptorClass.gaba) {
      final hasAlc = memberIds.any((id) => isAlcoholOrGhb(buckets[id]!.drug));
      final hasBzd = memberIds.any((id) => !isAlcoholOrGhb(buckets[id]!.drug));
      if (hasAlc && hasBzd) continue;
    }

    final contributors = [
      for (final id in memberIds)
        (
          driveU: ownDrive[id]!,
          intrinsicEfficacy:
              buckets[id]!.drug.toleranceModel?.intrinsicEfficacy ?? 1.0,
          suppressesSynthesis: resolvesSerotoninSynthesisSuppression(
            buckets[id]!.drug,
            cls,
          ),
          escalationAtGrid: escalationByDrug[id]!,
        ),
    ];
    sharedLayeredByClass[cls] = integrateLayeredTolerancePool(
      grid: grid,
      referenceTimeH: referenceTimeH,
      params: layeredClassParameters(cls),
      contributors: contributors,
      modulators: modulatorsByTargetClass[cls] ?? const [],
    );
  }

  /// Searches forward along the integrated tolerance curve [tVals] after
  /// [referenceTimeH] for threshold crossings (`0.5 * currentTol` and `0.02`),
  /// falling back to analytical exponential tail extrapolation only past
  /// `grid.last`.
  ({double? halfTimeH, double? zeroTimeH}) scanWashoutEtas({
    required double currentTol,
    required List<double> tVals,
    required double effKRec,
  }) {
    if (currentTol <= 0.02 || grid.isEmpty || tVals.length != grid.length) {
      return (halfTimeH: null, zeroTimeH: null);
    }

    const zeroThreshold = 0.02;
    final halfThreshold = currentTol * 0.5;
    final seekHalf = currentTol > 0.04;

    double? tHalf;
    double? tZero;

    // Locate first grid index strictly after referenceTimeH.
    var idx = 0;
    while (idx < grid.length && grid[idx] <= referenceTimeH) {
      idx++;
    }

    var prevT = referenceTimeH;
    var prevVal = currentTol;

    for (var i = idx; i < grid.length; i++) {
      final t = grid[i];
      final val = tVals[i];

      if (seekHalf &&
          tHalf == null &&
          val <= halfThreshold &&
          prevVal > halfThreshold) {
        final denom = prevVal - val;
        final frac = denom > 1e-12
            ? ((prevVal - halfThreshold) / denom).clamp(0.0, 1.0)
            : 1.0;
        tHalf = prevT + frac * (t - prevT);
      }

      if (tZero == null && val <= zeroThreshold && prevVal > zeroThreshold) {
        final denom = prevVal - val;
        final frac = denom > 1e-12
            ? ((prevVal - zeroThreshold) / denom).clamp(0.0, 1.0)
            : 1.0;
        tZero = prevT + frac * (t - prevT);
      }

      prevT = t;
      prevVal = val;
      if (tZero != null && (!seekHalf || tHalf != null)) break;
    }

    // Analytical exponential extrapolation strictly beyond simEndH when the
    // curve has not yet crossed the threshold inside the integrated window.
    final tailT = math.max(referenceTimeH, grid.last);
    final tailTol = grid.last >= referenceTimeH ? tVals.last : currentTol;
    if (effKRec > 1e-12) {
      if (seekHalf && tHalf == null && tailTol > halfThreshold) {
        tHalf = tailT + math.log(tailTol / halfThreshold) / effKRec;
      }
      if (tZero == null && tailTol > zeroThreshold) {
        tZero = tailT + math.log(tailTol / zeroThreshold) / effKRec;
      }
    }

    double? estHalf;
    if (seekHalf && tHalf != null && tZero != null && tZero - tHalf >= 12.0) {
      estHalf = tHalf;
    }
    return (halfTimeH: estHalf, zeroTimeH: tZero);
  }

  final out = <SubstanceToleranceState>[];

  for (final entry in buckets.values) {
    final drug = entry.drug;
    final profile = entry.profile;
    final sortedTimes = [for (final d in entry.doses) d.timestamp]..sort();

    // 1. Journal-style horizontal bar segments (merged disjoint full & half)
    final rawFull = <(double, double)>[
      for (final t in sortedTimes) (t, t + profile.halfHours),
    ];
    final rawTotal = <(double, double)>[
      for (final t in sortedTimes) (t, t + profile.zeroHours),
    ];
    final mergedFull = _mergeIntervals(rawFull);
    final mergedTotal = _mergeIntervals(rawTotal);
    final mergedHalf = _subtractIntervals(mergedTotal, mergedFull);

    final segments = <ToleranceBarSegment>[
      for (final f in mergedFull)
        ToleranceBarSegment(
          startH: f.$1,
          endH: f.$2,
          level: ToleranceBarLevel.full,
        ),
      for (final h in mergedHalf)
        ToleranceBarSegment(
          startH: h.$1,
          endH: h.$2,
          level: ToleranceBarLevel.half,
        ),
    ]..sort((a, b) => a.startH.compareTo(b.startH));

    // 2. Shared target receptor downregulation ODE R(t)
    final crossGroup = profile.crossToleranceGroup;
    final crossPeers = <String>[
      if (crossGroup != null && byCrossGroup.containsKey(crossGroup))
        for (final id in byCrossGroup[crossGroup]!)
          if (id != drug.drugId) id,
      if (crossGroup != null &&
          _kPartialCrossToleranceWeights.containsKey(crossGroup))
        for (final peerGroup
            in _kPartialCrossToleranceWeights[crossGroup]!.keys)
          if (byCrossGroup.containsKey(peerGroup))
            for (final id in byCrossGroup[peerGroup]!)
              if (id != drug.drugId) id,
    ];

    final pool =
        (crossGroup != null && sharedGroupPools.containsKey(crossGroup))
        ? sharedGroupPools[crossGroup]!
        : integratePool(
            [(drugId: drug.drugId, weight: 1.0)],
            _resolveCausalPoolKRec(crossGroup, profile),
          );
    final rVals = pool.rVals;
    final tVals = pool.tVals;
    final peakTol = pool.peakTol;
    final effKRec = pool.effKRec;

    final cls = classByDrug[drug.drugId]!;
    final drugIsAlc = isAlcoholOrGhb(drug);
    final layeredSnapshot =
        sharedLayeredByClass[cls] ??
        integrateLayeredTolerancePool(
          grid: grid,
          referenceTimeH: referenceTimeH,
          params: resolveEffectiveLayeredParams(cls, drug.toleranceModel),
          contributors: [
            for (final id in (byReceptorClass[cls] ?? [drug.drugId]))
              () {
                final peerDrug = buckets[id]!.drug;
                final crossW =
                    (cls == ToleranceReceptorClass.gaba &&
                        isAlcoholOrGhb(peerDrug) != drugIsAlc)
                    ? 0.50
                    : 1.0;
                return (
                  driveU: scaleDrive(ownDrive[id]!, crossW),
                  intrinsicEfficacy:
                      peerDrug.toleranceModel?.intrinsicEfficacy ?? 1.0,
                  suppressesSynthesis: resolvesSerotoninSynthesisSuppression(
                    peerDrug,
                    cls,
                  ),
                  escalationAtGrid: escalationByDrug[id]!,
                );
              }(),
          ],
          modulators: modulatorsByTargetClass[cls] ?? const [],
        );

    // Filter to display window if requested
    if (windowStartH != null && windowEndH != null) {
      final segIntersects = segments.any(
        (seg) => seg.endH >= windowStartH && seg.startH <= windowEndH,
      );
      var curveVisible = false;
      for (var i = 0; i < grid.length; i++) {
        if (grid[i] >= windowStartH &&
            grid[i] <= windowEndH &&
            (tVals[i] > 0.02 || layeredSnapshot.shiftFactorSeries[i] > 1.02)) {
          curveVisible = true;
          break;
        }
      }
      if (!segIntersects && !curveVisible) continue;
    }

    final tmpState = SubstanceToleranceState(
      drugId: drug.drugId,
      name: drug.name,
      zhName: drug.zhName,
      groupId: drug.groupId,
      profile: profile,
      segments: segments,
      curveTimeH: grid,
      receptorR: rVals,
      toleranceCurve: tVals,
      currentTolerance: 0.0,
      peakTolerance: peakTol,
      lastDoseTimeH: sortedTimes.last,
      effectiveKRec: effKRec,
      crossTolerantDrugNames: const [],
    );

    final currentTol = tmpState.interpolateTolerance(referenceTimeH);

    // Washout ETA predictions scanned directly from the forward-integrated
    // tolerance curve (capturing residual long-half-life PK before recovery),
    // with analytical exponential fallback strictly past simEndH.
    final etas = scanWashoutEtas(
      currentTol: currentTol,
      tVals: tVals,
      effKRec: effKRec,
    );
    final estHalf = etas.halfTimeH;
    final estZero = etas.zeroTimeH;

    final crossNames = <String>[];
    final seenNames = <String>{};
    for (final peerId in crossPeers) {
      final peerBucket = buckets[peerId];
      if (peerBucket == null) continue;
      // Check if peer was dosed within its tolerance window before referenceTimeH
      final peerRecent = peerBucket.doses.any(
        (d) =>
            d.timestamp <= referenceTimeH &&
            referenceTimeH - d.timestamp <= peerBucket.profile.zeroHours,
      );
      if (peerRecent) {
        final pd = peerBucket.drug;
        final label = pd.zhName?.isNotEmpty == true ? pd.zhName! : pd.name;
        if (seenNames.add(label)) {
          crossNames.add(label);
        }
      }
    }

    out.add(
      SubstanceToleranceState(
        drugId: drug.drugId,
        name: drug.name,
        zhName: drug.zhName,
        groupId: drug.groupId,
        profile: profile,
        segments: segments,
        curveTimeH: grid,
        receptorR: rVals,
        toleranceCurve: tVals,
        currentTolerance: currentTol,
        peakTolerance: peakTol,
        lastDoseTimeH: sortedTimes.last,
        estimatedHalfTimeH: estHalf,
        estimatedZeroTimeH: estZero,
        effectiveKRec: effKRec,
        crossTolerantDrugNames: crossNames,
        layered: layeredSnapshot,
      ),
    );
  }

  out.sort((a, b) => b.lastDoseTimeH.compareTo(a.lastDoseTimeH));
  return out;
}

/// Applies receptor sensitivity `R(t)` to each [EffectSeries] via dynamic
/// `EC50` right-shift (`EC50_eff(t) = EC50 / R(t)` in the Hill equation):
///
///   `E_eff(t) = C_e(t)^n / (C_e(t)^n + (EC50 / R(t))^n)`
///
/// When [useLayeredTolerance] is `true`, derives `R(t) = 1 / S(t)` from
/// [SubstanceToleranceState.interpolateShiftFactor] so subjective effect curves
/// share the exact same single-source causal tolerance track as autonomic/sleep
/// timelines. Defaults to `false` for backward compatibility with legacy 1-ODE
/// callers.
List<EffectSeries> applyToleranceToEffectSeries(
  List<EffectSeries> rawSeries,
  List<SubstanceToleranceState> toleranceStates, {
  bool useLayeredTolerance = false,
}) {
  if (rawSeries.isEmpty || toleranceStates.isEmpty) return rawSeries;
  final byDrugId = <String, SubstanceToleranceState>{
    for (final s in toleranceStates) s.drugId: s,
  };
  return [
    for (final s in rawSeries)
      () {
        final tol = byDrugId[s.drugId];
        final base = s.rawIntensity.isNotEmpty ? s.rawIntensity : s.intensity;
        if (tol == null || s.pdMode == PdMode.occupancy) {
          return EffectSeries(
            drugId: s.drugId,
            name: s.name,
            zhName: s.zhName,
            hasExactDuration: s.hasExactDuration,
            doses: s.doses,
            timeH: s.timeH,
            intensity: base,
            rawIntensity: base,
            receptorR: List<double>.filled(s.timeH.length, 1.0),
            effectSiteConc: s.effectSiteConc,
            normalizedDrive: s.normalizedDrive,
            secondaryDrive: s.secondaryDrive,
            secondaryOccupancy: s.secondaryOccupancy,
            clinicalOnset: s.clinicalOnset,
            ec50: s.ec50,
            hillN: s.hillN,
            isPkCoupled: s.isPkCoupled,
            pdMode: s.pdMode,
            targetGroup: s.targetGroup,
            isMergedTarget: s.isMergedTarget,
            memberDrugIds: s.memberDrugIds,
            memberNames: s.memberNames,
            therapeuticLow: s.therapeuticLow,
            therapeuticHigh: s.therapeuticHigh,
            cautionLevel: s.cautionLevel,
            pkGroupId: s.pkGroupId,
            isPartialAgonist: s.isPartialAgonist,
            isLinearPlasmaWindow: s.isLinearPlasmaWindow,
          );
        }
        final rList = List<double>.generate(
          s.timeH.length,
          (i) => useLayeredTolerance
              ? (1.0 / tol.interpolateShiftFactor(s.timeH[i])).clamp(0.01, 1.0)
              : tol.interpolateReceptorR(s.timeH[i]),
        );
        final useDirectPk =
            s.isPkCoupled &&
            s.ec50 != null &&
            s.ec50! > 1e-9 &&
            s.effectSiteConc.length == s.timeH.length;
        final adj = List<double>.generate(
          base.length,
          (i) => useDirectPk
              ? evalHillEffect(
                  s.effectSiteConc[i],
                  s.ec50!,
                  receptorR: rList[i],
                  hillN: s.hillN,
                )
              : applyHillEc50Tolerance(base[i], rList[i], hillN: s.hillN),
        );
        return EffectSeries(
          drugId: s.drugId,
          name: s.name,
          zhName: s.zhName,
          hasExactDuration: s.hasExactDuration,
          doses: s.doses,
          timeH: s.timeH,
          intensity: adj,
          rawIntensity: base,
          receptorR: rList,
          effectSiteConc: s.effectSiteConc,
          normalizedDrive: s.normalizedDrive,
          secondaryDrive: s.secondaryDrive,
          secondaryOccupancy: s.secondaryOccupancy,
          clinicalOnset: s.clinicalOnset,
          ec50: s.ec50,
          hillN: s.hillN,
          isPkCoupled: s.isPkCoupled,
          pdMode: s.pdMode,
          targetGroup: s.targetGroup,
          isMergedTarget: s.isMergedTarget,
          memberDrugIds: s.memberDrugIds,
          memberNames: s.memberNames,
          therapeuticLow: s.therapeuticLow,
          therapeuticHigh: s.therapeuticHigh,
          cautionLevel: s.cautionLevel,
          pkGroupId: s.pkGroupId,
          isPartialAgonist: s.isPartialAgonist,
          isLinearPlasmaWindow: s.isLinearPlasmaWindow,
        );
      }(),
  ];
}
