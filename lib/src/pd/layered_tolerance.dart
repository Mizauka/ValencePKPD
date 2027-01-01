import 'dart:math' as math;

import '../types.dart';
import 'dosage_tiers.dart';

/// Differential safety endpoint kind (`spec/10` §10.11, `spec/30` §30.18).
enum SafetyEndpointKind {
  /// Opioid respiratory depression: tolerizes shallower and recovers faster
  /// than analgesia/euphoria, creating the post-break overdose vulnerability gap.
  respiratory('respiratory'),

  /// Stimulant cardiovascular/pressor response: acute pressor spike does not
  /// tolerize while subjective high shifts right, driving redose pressor risk.
  cardiovascular('cardiovascular'),

  /// GABAergic cognitive & psychomotor impairment: sedation tolerizes within
  /// ~2 weeks while memory/coordination impairment stays un-toleranced (`S = 1`).
  cognitiveImpairment('cognitive_impairment');

  const SafetyEndpointKind(this.id);
  final String id;
}

/// Parallel log-shift kinetics for a class's safety endpoint.
class SafetyEndpointParams {
  const SafetyEndpointParams({
    required this.kind,
    required this.acuteShiftMax,
    required this.tauAcuteH,
    required this.adaptiveShiftMax,
    required this.tauAdaptiveH,
  });

  final SafetyEndpointKind kind;
  final double acuteShiftMax;
  final double tauAcuteH;
  final double adaptiveShiftMax;
  final double tauAdaptiveH;
}

/// Differential sub-effect axis for GABAergic / effect-selective classes
/// (Vinkers & Olivier 2012).
enum ToleranceEffectAxis {
  sedation('sedation'),
  anxiolysis('anxiolysis'),
  anticonvulsant('anticonvulsant'),
  myorelaxation('myorelaxation'),
  memory('memory'),
  coordination('coordination');

  const ToleranceEffectAxis(this.id);
  final String id;
}

class EffectEndpointParams {
  const EffectEndpointParams({
    required this.axis,
    required this.adaptiveShiftMax,
    required this.tauAdaptiveH,
  });

  final ToleranceEffectAxis axis;
  final double adaptiveShiftMax;
  final double tauAdaptiveH;
}

/// Heuristic 3-timescale log-shift tolerance parameters for one
/// [ToleranceReceptorClass] (adapted from Piru `0cbcb99` `ReceptorClasses.swift`
/// under GPL-3.0; qualitative time-course defaults rather than clinical dosing rules).
class LayeredClassParams {
  const LayeredClassParams({
    required this.receptorClass,
    required this.acuteShiftMax,
    required this.tauAcuteH,
    required this.adaptiveShiftMax,
    required this.tauAdaptiveH,
    required this.deepShiftMax,
    required this.tauDeepH,
    this.synthesisShiftMax = 0.0,
    this.tauSynthesisH = 14.0 * 24.0,
    this.gaugeOccupancyCap,
    this.safetyEndpoint,
    this.effectEndpoints = const [],
  });

  final ToleranceReceptorClass receptorClass;
  final double acuteShiftMax;
  final double tauAcuteH;
  final double adaptiveShiftMax;
  final double tauAdaptiveH;
  final double deepShiftMax;
  final double tauDeepH;
  final double synthesisShiftMax;
  final double tauSynthesisH;

  /// Optional occupancy cap (`0.5` for monoamine releasers/reuptake inhibitors
  /// and gabapentinoids) when mapping `shiftFactor` to felt response fraction.
  final double? gaugeOccupancyCap;
  final SafetyEndpointParams? safetyEndpoint;
  final List<EffectEndpointParams> effectEndpoints;
}

const double kDeepMagnitudeThreshold = 0.5;
const double kDeepMagnitudeWidth = 1.0;
const double kDeepChronicityThreshold = 0.20;
const double kDeepChronicityWidth = 0.25;
const double kTauChronicExposureH = 21.0 * 24.0;

/// C1 cubic Hermite smoothstep in `[0, 1]` over `[threshold, threshold + width]`.
double smoothstepGate(
  double x, {
  required double threshold,
  required double width,
}) {
  if (!x.isFinite) return 0.0;
  final safeWidth = math.max(1e-6, width);
  final u = ((x - threshold) / safeWidth).clamp(0.0, 1.0);
  return u * u * (3.0 - 2.0 * u);
}

/// Exact closed-form leaky-integrator step for one log-space tolerance layer:
///   `ds/dt = (shiftMax * occupancy * drive - s) / tau`
double stepLogShiftLayer({
  required double current,
  required double shiftMax,
  required double occupancy,
  required double drive,
  required double dtH,
  required double tauH,
}) {
  if (dtH <= 0 || tauH <= 0 || !dtH.isFinite || !tauH.isFinite) return current;
  final target =
      math.max(0.0, shiftMax) *
      occupancy.clamp(0.0, 1.0) *
      math.max(0.0, drive);
  return target + (current - target) * math.exp(-dtH / tauH);
}

/// Gaddum competitive receptor occupancy across multiple ligands sharing a
/// target:
///   `Occ = (sum_i C_i / K_i) / (1 + sum_i C_i / K_i)`
double gaddumCompetitiveOccupancy(Iterable<double> normalizedRatios) {
  var sum = 0.0;
  for (final r in normalizedRatios) {
    if (r.isFinite && r > 0) sum += r;
  }
  if (sum <= 0) return 0.0;
  return (sum / (1.0 + sum)).clamp(0.0, 1.0);
}

/// Gaddum competitive efficacy-weighted receptor drive
/// `sum_i (eps_i * r_i) / (1 + sum_i r_i)` where `r_i = C_i / EC50_i` and
/// `eps_i in [0, 1]` (`0` = pure competitive antagonist such as naloxone,
/// `0.35` = high-affinity partial agonist such as buprenorphine, `1.0` = full
/// agonist).
double gaddumCompetitiveEfficacyDrive(
  Iterable<({double ratio, double intrinsicEfficacy})> ligands,
) {
  var sumRatio = 0.0;
  var sumEff = 0.0;
  for (final l in ligands) {
    if (!l.ratio.isFinite || l.ratio <= 0) continue;
    final eps = l.intrinsicEfficacy.isFinite
        ? l.intrinsicEfficacy.clamp(0.0, 1.0)
        : 1.0;
    sumRatio += l.ratio;
    sumEff += eps * l.ratio;
  }
  if (sumRatio <= 0) return 0.0;
  return (sumEff / (1.0 + sumRatio)).clamp(0.0, 1.0);
}

/// Remaining fractional response at usual-dose representative occupancy under
/// right-shift `S = exp(lnShift) >= 1`:
///   `response = [O_rep / (O_rep + S*(1 - O_rep))] / O_rep = 1 / (O_rep + S*(1 - O_rep))`
double layeredResponseFraction({
  required double shiftFactor,
  double representativeOccupancy = 0.5,
  double? occupancyCap,
}) {
  final s = shiftFactor.isFinite ? math.max(1.0, shiftFactor) : 1.0;
  var oRep = representativeOccupancy.clamp(0.05, 0.95);
  if (occupancyCap != null && occupancyCap > 0) {
    oRep = math.min(oRep, occupancyCap);
  }
  return (1.0 / (oRep + s * (1.0 - oRep))).clamp(0.01, 1.0);
}

/// Heuristic receptor-class tolerance defaults adapted from Piru `0cbcb99`
/// (`ReceptorClasses.swift`, GPL-3.0). Time-scales and shift ceilings are
/// qualitative mechanistic defaults bounded to clinically plausible ranges.
LayeredClassParams layeredClassParameters(ToleranceReceptorClass cls) {
  const day = 24.0;
  const month = 30.0 * day;
  return switch (cls) {
    // 5-HT2A tachyphylaxis: max steady-state right-shift exp(0.9 + 1.9) ~= 16.4x.
    ToleranceReceptorClass.psychedelic5ht2a => const LayeredClassParams(
      receptorClass: ToleranceReceptorClass.psychedelic5ht2a,
      acuteShiftMax: 0.9,
      tauAcuteH: 18.0,
      adaptiveShiftMax: 1.9,
      tauAdaptiveH: 3.5 * day,
      deepShiftMax: 0.0,
      tauDeepH: 3.0 * month,
    ),
    // Mu-opioid: max chronic right-shift exp(0.25 + 1.45 + 0.80) ~= 12.2x;
    // respiratory safety endpoint max exp(0.12 + 0.85) ~= 2.64x (shallower and
    // faster-recovering than analgesia/euphoria), preserving the chronic &
    // post-break overdose vulnerability gap without unbounded overshoot.
    ToleranceReceptorClass.muOpioid => const LayeredClassParams(
      receptorClass: ToleranceReceptorClass.muOpioid,
      acuteShiftMax: 0.25,
      tauAcuteH: 4.0,
      adaptiveShiftMax: 1.45,
      tauAdaptiveH: 20.0 * day,
      deepShiftMax: 0.80,
      tauDeepH: 3.0 * month,
      safetyEndpoint: SafetyEndpointParams(
        kind: SafetyEndpointKind.respiratory,
        acuteShiftMax: 0.12,
        tauAcuteH: 4.0,
        adaptiveShiftMax: 0.85,
        tauAdaptiveH: 10.0 * day,
      ),
    ),
    // Catecholamine stimulant: max chronic right-shift exp(0.65 + 0.35 + 1.05) ~= 7.8x.
    ToleranceReceptorClass.catecholamineStimulant => const LayeredClassParams(
      receptorClass: ToleranceReceptorClass.catecholamineStimulant,
      acuteShiftMax: 0.65,
      tauAcuteH: 9.0,
      adaptiveShiftMax: 0.35,
      tauAdaptiveH: 12.0 * day,
      deepShiftMax: 1.05,
      tauDeepH: 9.0 * month,
      gaugeOccupancyCap: 0.5,
      safetyEndpoint: SafetyEndpointParams(
        kind: SafetyEndpointKind.cardiovascular,
        acuteShiftMax: 0.0,
        tauAcuteH: 4.0,
        adaptiveShiftMax: 0.55,
        tauAdaptiveH: 12.0 * day,
      ),
    ),
    ToleranceReceptorClass.serotonergicReleaser => const LayeredClassParams(
      receptorClass: ToleranceReceptorClass.serotonergicReleaser,
      acuteShiftMax: 0.5,
      tauAcuteH: 12.0,
      adaptiveShiftMax: 1.0,
      tauAdaptiveH: 4.0 * day,
      deepShiftMax: 0.0,
      tauDeepH: 3.0 * month,
      synthesisShiftMax: 1.0,
      tauSynthesisH: 14.0 * day,
      gaugeOccupancyCap: 0.5,
    ),
    ToleranceReceptorClass.gaba => const LayeredClassParams(
      receptorClass: ToleranceReceptorClass.gaba,
      acuteShiftMax: 0.4,
      tauAcuteH: 6.0,
      adaptiveShiftMax: 1.9,
      tauAdaptiveH: 14.0 * day,
      deepShiftMax: 0.0,
      tauDeepH: 3.0 * month,
      // Sedation tolerizes rapidly while cognitive/psychomotor impairment
      // develops only slight slow tolerance (`exp(0.20) ~= 1.22x`).
      safetyEndpoint: SafetyEndpointParams(
        kind: SafetyEndpointKind.cognitiveImpairment,
        acuteShiftMax: 0.0,
        tauAcuteH: 6.0,
        adaptiveShiftMax: 0.20,
        tauAdaptiveH: 28.0 * day,
      ),
      effectEndpoints: [
        EffectEndpointParams(
          axis: ToleranceEffectAxis.anxiolysis,
          adaptiveShiftMax: 0.0,
          tauAdaptiveH: 14.0 * day,
        ),
        EffectEndpointParams(
          axis: ToleranceEffectAxis.anticonvulsant,
          adaptiveShiftMax: 0.4,
          tauAdaptiveH: 2.0 * month,
        ),
        EffectEndpointParams(
          axis: ToleranceEffectAxis.myorelaxation,
          adaptiveShiftMax: 0.5,
          tauAdaptiveH: 14.0 * day,
        ),
        EffectEndpointParams(
          axis: ToleranceEffectAxis.memory,
          adaptiveShiftMax: 0.20,
          tauAdaptiveH: 28.0 * day,
        ),
        EffectEndpointParams(
          axis: ToleranceEffectAxis.coordination,
          adaptiveShiftMax: 0.20,
          tauAdaptiveH: 28.0 * day,
        ),
      ],
    ),
    ToleranceReceptorClass.alpha2Delta => const LayeredClassParams(
      receptorClass: ToleranceReceptorClass.alpha2Delta,
      acuteShiftMax: 0.3,
      tauAcuteH: 6.0,
      adaptiveShiftMax: 0.8,
      tauAdaptiveH: 10.0 * day,
      deepShiftMax: 0.0,
      tauDeepH: 3.0 * month,
      gaugeOccupancyCap: 0.5,
    ),
    ToleranceReceptorClass.nmdaAntagonist => const LayeredClassParams(
      receptorClass: ToleranceReceptorClass.nmdaAntagonist,
      acuteShiftMax: 0.4,
      tauAcuteH: 4.0,
      adaptiveShiftMax: 1.0,
      tauAdaptiveH: 3.0 * day,
      deepShiftMax: 0.0,
      tauDeepH: 3.0 * month,
    ),
    ToleranceReceptorClass.cannabinoidCb1 => const LayeredClassParams(
      receptorClass: ToleranceReceptorClass.cannabinoidCb1,
      acuteShiftMax: 0.3,
      tauAcuteH: 6.0,
      adaptiveShiftMax: 1.2,
      tauAdaptiveH: 4.0 * day,
      deepShiftMax: 0.0,
      tauDeepH: 3.0 * month,
    ),
    ToleranceReceptorClass.adenosine => const LayeredClassParams(
      receptorClass: ToleranceReceptorClass.adenosine,
      acuteShiftMax: 0.0,
      tauAcuteH: 4.0,
      adaptiveShiftMax: 1.0,
      tauAdaptiveH: 5.0 * day,
      deepShiftMax: 0.0,
      tauDeepH: 3.0 * month,
    ),
    ToleranceReceptorClass.nicotinic => const LayeredClassParams(
      receptorClass: ToleranceReceptorClass.nicotinic,
      acuteShiftMax: 0.8,
      tauAcuteH: 2.0,
      adaptiveShiftMax: 0.4,
      tauAdaptiveH: 1.0 * day,
      deepShiftMax: 0.0,
      tauDeepH: 3.0 * month,
    ),
    ToleranceReceptorClass.alpha2Agonist => const LayeredClassParams(
      receptorClass: ToleranceReceptorClass.alpha2Agonist,
      acuteShiftMax: 0.0,
      tauAcuteH: 4.0,
      adaptiveShiftMax: 0.2,
      tauAdaptiveH: 7.0 * day,
      deepShiftMax: 0.0,
      tauDeepH: 3.0 * month,
    ),
    ToleranceReceptorClass.betaBlocker => const LayeredClassParams(
      receptorClass: ToleranceReceptorClass.betaBlocker,
      acuteShiftMax: 0.0,
      tauAcuteH: 4.0,
      adaptiveShiftMax: 0.15,
      tauAdaptiveH: 7.0 * day,
      deepShiftMax: 0.0,
      tauDeepH: 3.0 * month,
    ),
    ToleranceReceptorClass.unknown => const LayeredClassParams(
      receptorClass: ToleranceReceptorClass.unknown,
      acuteShiftMax: 0.0,
      tauAcuteH: 4.0,
      adaptiveShiftMax: 0.0,
      tauAdaptiveH: 7.0 * day,
      deepShiftMax: 0.0,
      tauDeepH: 3.0 * month,
    ),
  };
}

/// Resolves [ToleranceReceptorClass] from explicit `drug.toleranceModel`,
/// `crossToleranceGroup`, `ddiClass`, or `category`.
ToleranceReceptorClass resolveToleranceReceptorClass(
  DrugRecord drug, {
  String? crossToleranceGroup,
}) {
  final explicit = drug.toleranceModel?.receptorClass;
  if (explicit != null) return explicit;

  final cg = (crossToleranceGroup ?? '').toLowerCase();
  switch (cg) {
    case 'psychedelics':
      return ToleranceReceptorClass.psychedelic5ht2a;
    case 'opioids':
      return ToleranceReceptorClass.muOpioid;
    case 'stimulants':
      return ToleranceReceptorClass.catecholamineStimulant;
    case 'empathogens':
      return ToleranceReceptorClass.serotonergicReleaser;
    case 'benzodiazepines' || 'gabaergics':
      return ToleranceReceptorClass.gaba;
    case 'dissociatives':
      return ToleranceReceptorClass.nmdaAntagonist;
    case 'cannabinoids':
      return ToleranceReceptorClass.cannabinoidCb1;
    case 'xanthines':
      return ToleranceReceptorClass.adenosine;
    case 'nicotinics':
      return ToleranceReceptorClass.nicotinic;
    case 'gabapentinoids':
      return ToleranceReceptorClass.alpha2Delta;
  }

  final ddi = (drug.ddiClass ?? '').toLowerCase();
  final idLow = drug.drugId.toLowerCase();
  final nameLow = drug.name.toLowerCase();
  if (ddi == 'psychedelic') return ToleranceReceptorClass.psychedelic5ht2a;
  if (ddi == 'opioid' || ddi == 'tramadol' || ddi == 'serotonergic_opioid') {
    return ToleranceReceptorClass.muOpioid;
  }
  if (ddi == 'stimulant' || ddi == 'wakefulness_agent') {
    return ToleranceReceptorClass.catecholamineStimulant;
  }
  if (ddi == 'mdma_empathogen') {
    return ToleranceReceptorClass.serotonergicReleaser;
  }
  if (ddi == 'benzodiazepine' ||
      ddi == 'z_drug' ||
      ddi == 'alcohol' ||
      ddi == 'alcohol_ghb' ||
      ddi == 'gaba_b_agonist' ||
      ddi == 'neurosteroid_gaba') {
    return ToleranceReceptorClass.gaba;
  }
  if (ddi == 'dissociative' || ddi == 'dxm') {
    return ToleranceReceptorClass.nmdaAntagonist;
  }
  if (ddi == 'cannabis') return ToleranceReceptorClass.cannabinoidCb1;
  if (ddi == 'caffeine' || ddi == 'mild_stimulant') {
    return ToleranceReceptorClass.adenosine;
  }
  if (ddi == 'gabapentinoid') return ToleranceReceptorClass.alpha2Delta;
  if (idLow.contains('clonidine') ||
      idLow.contains('guanfacine') ||
      nameLow.contains('clonidine') ||
      nameLow.contains('guanfacine')) {
    return ToleranceReceptorClass.alpha2Agonist;
  }
  if (idLow.contains('propranolol') ||
      idLow.contains('metoprolol') ||
      idLow.contains('atenolol') ||
      nameLow.contains('propranolol')) {
    return ToleranceReceptorClass.betaBlocker;
  }
  if (idLow.contains('nicotine') || nameLow.contains('nicotine')) {
    return ToleranceReceptorClass.nicotinic;
  }

  return ToleranceReceptorClass.unknown;
}

/// Default evidence-based tolerance modulation edges when not explicitly
/// overridden on [DrugRecord.toleranceModel] (e.g. NMDA antagonists attenuating
/// opioid and stimulant adaptive tolerance accrual: Trujillo & Akil 1991).
List<ToleranceModulationEdge> resolveToleranceModulationEdges(
  DrugRecord drug,
  ToleranceReceptorClass ownClass,
) {
  final explicit = drug.toleranceModel?.modulates;
  if (explicit != null && explicit.isNotEmpty) return explicit;
  if (ownClass == ToleranceReceptorClass.nmdaAntagonist) {
    return const [
      ToleranceModulationEdge(
        targetClass: ToleranceReceptorClass.muOpioid,
        muFactor: 0.55,
      ),
      ToleranceModulationEdge(
        targetClass: ToleranceReceptorClass.catecholamineStimulant,
        muFactor: 0.65,
      ),
    ];
  }
  return const [];
}

/// Whether [drug] suppresses tryptophan hydroxylase / serotonin synthesis,
/// engaging the 2-week synthesis recovery pool on [ToleranceReceptorClass.serotonergicReleaser].
bool resolvesSerotoninSynthesisSuppression(
  DrugRecord drug,
  ToleranceReceptorClass cls,
) {
  if (drug.toleranceModel != null) {
    return drug.toleranceModel!.suppressesSerotoninSynthesis;
  }
  if (cls != ToleranceReceptorClass.serotonergicReleaser) return false;
  final idLow = drug.drugId.toLowerCase();
  final nameLow = drug.name.toLowerCase();
  return idLow.contains('mdma') ||
      idLow.contains('mda') ||
      nameLow.contains('mdma') ||
      (drug.ddiClass ?? '').toLowerCase() == 'mdma_empathogen';
}

/// Resolves the heavy/therapeutic escalation ceiling (mg) for deep-layer gating.
double? resolveHeavyEscalationCeilingMg(DrugRecord drug, String route) {
  final explicit = drug.toleranceModel?.heavyCeilingMg;
  if (explicit != null && explicit.isFinite && explicit > 0) return explicit;
  final tiers = getDosageTiers(drug, route);
  if (tiers == null) return null;
  if (tiers.maxDaily != null && tiers.maxDaily! > 0) return tiers.maxDaily;
  if (tiers.strong > 0) return tiers.strong;
  return null;
}

/// Merges base [LayeredClassParams] with optional per-drug [ToleranceModelSpec].
LayeredClassParams resolveEffectiveLayeredParams(
  ToleranceReceptorClass cls,
  ToleranceModelSpec? override,
) {
  final base = layeredClassParameters(cls);
  if (override == null) return base;
  return LayeredClassParams(
    receptorClass: cls,
    acuteShiftMax: override.acuteMax ?? base.acuteShiftMax,
    tauAcuteH: override.tauAcuteH ?? base.tauAcuteH,
    adaptiveShiftMax: override.adaptiveMax ?? base.adaptiveShiftMax,
    tauAdaptiveH: override.tauAdaptiveD != null
        ? override.tauAdaptiveD! * 24.0
        : base.tauAdaptiveH,
    deepShiftMax: override.deepMax ?? base.deepShiftMax,
    tauDeepH: override.tauDeepD != null
        ? override.tauDeepD! * 24.0
        : base.tauDeepH,
    synthesisShiftMax: override.synthesisMax ?? base.synthesisShiftMax,
    tauSynthesisH: override.tauSynthesisD != null
        ? override.tauSynthesisD! * 24.0
        : base.tauSynthesisH,
    gaugeOccupancyCap: base.gaugeOccupancyCap,
    safetyEndpoint: base.safetyEndpoint,
    effectEndpoints: base.effectEndpoints,
  );
}

/// Snapshot & trajectory of the 3-timescale log-shift tolerance engine for one
/// receptor class / substance (`ln S(t) = sAcute + sAdaptive + sDeep + sSynthesis`).
class LayeredToleranceSnapshot {
  const LayeredToleranceSnapshot({
    required this.receptorClass,
    required this.timeH,
    required this.sAcuteSeries,
    required this.sAdaptiveSeries,
    required this.sDeepSeries,
    required this.sSynthesisSeries,
    required this.shiftFactorSeries,
    required this.safetyShiftSeries,
    required this.chronicExposureSeries,
    required this.sAcuteNow,
    required this.sAdaptiveNow,
    required this.sDeepNow,
    required this.sSynthesisNow,
    required this.chronicExposureNow,
    this.safetyEndpointKind,
    this.safetyShiftNow,
    this.effectShiftsNow = const {},
    this.activeModulatorNames = const [],
  });

  final ToleranceReceptorClass receptorClass;
  final List<double> timeH;
  final List<double> sAcuteSeries;
  final List<double> sAdaptiveSeries;
  final List<double> sDeepSeries;
  final List<double> sSynthesisSeries;
  final List<double> shiftFactorSeries;
  final List<double>? safetyShiftSeries;
  final List<double> chronicExposureSeries;

  final double sAcuteNow;
  final double sAdaptiveNow;
  final double sDeepNow;
  final double sSynthesisNow;
  final double chronicExposureNow;
  final SafetyEndpointKind? safetyEndpointKind;
  final double? safetyShiftNow;
  final Map<ToleranceEffectAxis, double> effectShiftsNow;
  final List<String> activeModulatorNames;

  double get totalLnShiftNow =>
      sAcuteNow + sAdaptiveNow + sDeepNow + sSynthesisNow;

  /// Desired-effect `EC50` right-shift multiplier `S(t_now) = exp(ln S) >= 1.0`.
  double get shiftFactorNow =>
      math.exp(totalLnShiftNow).clamp(1.0, 100.0);

  /// Ratio `shiftFactorNow / safetyShiftNow` (`> 1.0` indicates the safety
  /// endpoint is LESS protected than the desired effect — e.g. post-break
  /// opioid respiratory vulnerability or un-toleranced pressor/amnesic load).
  double? get safetyVulnerabilityGap {
    final safe = safetyShiftNow;
    if (safe == null || safe <= 0) return null;
    return shiftFactorNow / safe;
  }

  static double _interpSeries(
    List<double> xs,
    List<double> ys,
    double t, {
    double decayTauH = 168.0,
  }) {
    final n = math.min(xs.length, ys.length);
    if (n == 0) return 1.0;
    if (t <= xs.first) return ys.first.clamp(1.0, 100.0);
    if (t >= xs[n - 1]) {
      final dt = t - xs[n - 1];
      final lnEnd = math.log(math.max(1.0, ys[n - 1]));
      return math.exp(lnEnd * math.exp(-dt / math.max(1.0, decayTauH)))
          .clamp(1.0, 100.0);
    }
    var lo = 0;
    var hi = n - 1;
    while (lo + 1 < hi) {
      final mid = (lo + hi) >> 1;
      if (xs[mid] <= t) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final span = xs[hi] - xs[lo];
    if (span <= 1e-9) return ys[lo].clamp(1.0, 100.0);
    final f = ((t - xs[lo]) / span).clamp(0.0, 1.0);
    return (ys[lo] + (ys[hi] - ys[lo]) * f).clamp(1.0, 100.0);
  }

  /// Time-resolved desired-effect `EC50` right-shift factor `S(t) >= 1.0` at
  /// epoch hour [t] (causal: never retroactively leaks future tolerance).
  double interpolateShiftFactor(double t) {
    final p = layeredClassParameters(receptorClass);
    return _interpSeries(timeH, shiftFactorSeries, t, decayTauH: p.tauAdaptiveH);
  }

  /// Time-resolved safety-endpoint `EC50` right-shift factor `S_safe(t) >= 1.0`
  /// at epoch hour [t], or `null` when this class has no split safety endpoint.
  double? interpolateSafetyShiftFactor(double t) {
    final series = safetyShiftSeries;
    if (series == null || series.isEmpty) return null;
    final p = layeredClassParameters(receptorClass);
    final tau = p.safetyEndpoint?.tauAdaptiveH ?? p.tauAdaptiveH;
    return _interpSeries(timeH, series, t, decayTauH: tau);
  }
}

/// Integrates a 3-timescale log-shift tolerance trajectory (`sAcute`,
/// `sAdaptive`, `sDeep`, `sSynthesis`) + differential safety endpoint +
/// cross-class tolerance modulation over [grid].
LayeredToleranceSnapshot integrateLayeredTolerancePool({
  required List<double> grid,
  required double referenceTimeH,
  required LayeredClassParams params,
  required List<
    ({
      List<double> driveU,
      double intrinsicEfficacy,
      bool suppressesSynthesis,
      List<double> escalationAtGrid,
    })
  >
  contributors,
  List<({String name, List<double> occupancyAtGrid, double muFactor})>
  modulators = const [],
}) {
  final n = grid.length;
  if (n == 0 || contributors.isEmpty) {
    return LayeredToleranceSnapshot(
      receptorClass: params.receptorClass,
      timeH: grid,
      sAcuteSeries: const [],
      sAdaptiveSeries: const [],
      sDeepSeries: const [],
      sSynthesisSeries: const [],
      shiftFactorSeries: const [],
      safetyShiftSeries: null,
      chronicExposureSeries: const [],
      sAcuteNow: 0.0,
      sAdaptiveNow: 0.0,
      sDeepNow: 0.0,
      sSynthesisNow: 0.0,
      chronicExposureNow: 0.0,
      safetyEndpointKind: params.safetyEndpoint?.kind,
      safetyShiftNow: params.safetyEndpoint != null ? 1.0 : null,
    );
  }

  final sAcuteArr = List<double>.filled(n, 0.0);
  final sAdaptiveArr = List<double>.filled(n, 0.0);
  final sDeepArr = List<double>.filled(n, 0.0);
  final sSynthArr = List<double>.filled(n, 0.0);
  final shiftArr = List<double>.filled(n, 1.0);
  final chronicArr = List<double>.filled(n, 0.0);
  final safetyEp = params.safetyEndpoint;
  final safetyArr = safetyEp != null ? List<double>.filled(n, 1.0) : null;
  final effectEps = params.effectEndpoints;
  final sEffects = List<double>.filled(effectEps.length, 0.0);
  final effectAtRef = List<double>.filled(effectEps.length, 0.0);

  var sAcute = 0.0;
  var sAdaptive = 0.0;
  var sDeep = 0.0;
  var sSynth = 0.0;
  var chronic = 0.0;
  var sAcuteSafe = 0.0;
  var sAdaptSafe = 0.0;

  ({
    double agonistOcc,
    bool anySynth,
    double maxEsc,
    double mu,
  })
  evalPoint(int i) {
    var sumU = 0.0;
    var sumEffU = 0.0;
    var anySynth = false;
    var maxEsc = 0.0;
    for (final c in contributors) {
      final u = c.driveU[i];
      if (u > 1e-9) {
        final eps = c.intrinsicEfficacy.isFinite
            ? c.intrinsicEfficacy.clamp(0.0, 1.0)
            : 1.0;
        sumU += u;
        sumEffU += u * eps;
        if (eps > 0 && c.suppressesSynthesis) anySynth = true;
        if (eps > 0) {
          final esc = c.escalationAtGrid[i];
          if (esc > maxEsc) maxEsc = esc;
        }
      }
    }
    // Gaddum competitive efficacy-weighted receptor activation:
    // pure antagonists (eps == 0, e.g. naloxone) occupy the denominator
    // without generating agonist signaling (agonistOcc == 0) and attenuate
    // co-administered agonist tolerance drive.
    final agonistOcc =
        sumU > 0 ? (sumEffU / (1.0 + sumU)).clamp(0.0, 1.0) : 0.0;

    var mu = 1.0;
    for (final mod in modulators) {
      final presence = mod.occupancyAtGrid[i].clamp(0.0, 1.0);
      if (presence > 1e-4) {
        mu *= 1.0 - (1.0 - mod.muFactor) * presence;
      }
    }
    return (
      agonistOcc: agonistOcc,
      anySynth: anySynth,
      maxEsc: maxEsc,
      mu: mu.clamp(0.0, 2.0),
    );
  }

  var prev = evalPoint(0);
  var capturedRef = false;
  for (var i = 1; i < n; i++) {
    final dt = grid[i] - grid[i - 1];
    final cur = evalPoint(i);
    if (dt > 0) {
      final occMid = 0.5 * (prev.agonistOcc + cur.agonistOcc);
      final muMid = 0.5 * (prev.mu + cur.mu);
      final escMid = math.max(prev.maxEsc, cur.maxEsc);
      final synthActive = prev.anySynth || cur.anySynth;

      chronic = stepLogShiftLayer(
        current: chronic,
        shiftMax: 1.0,
        occupancy: occMid,
        drive: 1.0,
        dtH: dt,
        tauH: kTauChronicExposureH,
      );

      sAcute = stepLogShiftLayer(
        current: sAcute,
        shiftMax: params.acuteShiftMax,
        occupancy: occMid,
        drive: 1.0,
        dtH: dt,
        tauH: params.tauAcuteH,
      );

      sAdaptive = stepLogShiftLayer(
        current: sAdaptive,
        shiftMax: params.adaptiveShiftMax,
        occupancy: occMid,
        drive: muMid,
        dtH: dt,
        tauH: params.tauAdaptiveH,
      );

      final magGate = smoothstepGate(
        escMid,
        threshold: kDeepMagnitudeThreshold,
        width: kDeepMagnitudeWidth,
      );
      final chronGate = smoothstepGate(
        chronic,
        threshold: kDeepChronicityThreshold,
        width: kDeepChronicityWidth,
      );
      sDeep = stepLogShiftLayer(
        current: sDeep,
        shiftMax: params.deepShiftMax,
        occupancy: occMid,
        drive: magGate * chronGate,
        dtH: dt,
        tauH: params.tauDeepH,
      );

      sSynth = stepLogShiftLayer(
        current: sSynth,
        shiftMax: params.synthesisShiftMax,
        occupancy: occMid,
        drive: synthActive ? 1.0 : 0.0,
        dtH: dt,
        tauH: params.tauSynthesisH,
      );

      if (safetyEp != null) {
        sAcuteSafe = stepLogShiftLayer(
          current: sAcuteSafe,
          shiftMax: safetyEp.acuteShiftMax,
          occupancy: occMid,
          drive: 1.0,
          dtH: dt,
          tauH: safetyEp.tauAcuteH,
        );
        sAdaptSafe = stepLogShiftLayer(
          current: sAdaptSafe,
          shiftMax: safetyEp.adaptiveShiftMax,
          occupancy: occMid,
          drive: muMid,
          dtH: dt,
          tauH: safetyEp.tauAdaptiveH,
        );
      }

      for (var k = 0; k < effectEps.length; k++) {
        sEffects[k] = stepLogShiftLayer(
          current: sEffects[k],
          shiftMax: effectEps[k].adaptiveShiftMax,
          occupancy: occMid,
          drive: muMid,
          dtH: dt,
          tauH: effectEps[k].tauAdaptiveH,
        );
      }
    }

    sAcuteArr[i] = sAcute;
    sAdaptiveArr[i] = sAdaptive;
    sDeepArr[i] = sDeep;
    sSynthArr[i] = sSynth;
    chronicArr[i] = chronic;
    shiftArr[i] = math
        .exp(sAcute + sAdaptive + sDeep + sSynth)
        .clamp(1.0, 100.0);
    if (safetyArr != null) {
      safetyArr[i] = math.exp(sAcuteSafe + sAdaptSafe).clamp(1.0, 100.0);
    }

    if (!capturedRef && grid[i] >= referenceTimeH) {
      capturedRef = true;
      for (var k = 0; k < effectEps.length; k++) {
        effectAtRef[k] = sEffects[k];
      }
    }
    prev = cur;
  }
  if (!capturedRef) {
    for (var k = 0; k < effectEps.length; k++) {
      effectAtRef[k] = sEffects[k];
    }
  }

  double interp(List<double> ys) {
    if (ys.isEmpty) return 0.0;
    if (referenceTimeH <= grid.first) return ys.first;
    if (referenceTimeH >= grid.last) return ys.last;
    var lo = 0;
    var hi = n - 1;
    while (lo + 1 < hi) {
      final mid = (lo + hi) >> 1;
      if (grid[mid] <= referenceTimeH) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final span = grid[hi] - grid[lo];
    if (span <= 1e-9) return ys[lo];
    final f = ((referenceTimeH - grid[lo]) / span).clamp(0.0, 1.0);
    return ys[lo] + (ys[hi] - ys[lo]) * f;
  }

  final activeMods = <String>[];
  for (final mod in modulators) {
    final occRef = interp(mod.occupancyAtGrid);
    if (occRef > 0.02 && !activeMods.contains(mod.name)) {
      activeMods.add(mod.name);
    }
  }

  final effectMap = <ToleranceEffectAxis, double>{
    for (var k = 0; k < effectEps.length; k++)
      effectEps[k].axis: math.exp(effectAtRef[k]).clamp(1.0, 100.0),
  };

  return LayeredToleranceSnapshot(
    receptorClass: params.receptorClass,
    timeH: grid,
    sAcuteSeries: sAcuteArr,
    sAdaptiveSeries: sAdaptiveArr,
    sDeepSeries: sDeepArr,
    sSynthesisSeries: sSynthArr,
    shiftFactorSeries: shiftArr,
    safetyShiftSeries: safetyArr,
    chronicExposureSeries: chronicArr,
    sAcuteNow: interp(sAcuteArr),
    sAdaptiveNow: interp(sAdaptiveArr),
    sDeepNow: interp(sDeepArr),
    sSynthesisNow: interp(sSynthArr),
    chronicExposureNow: interp(chronicArr),
    safetyEndpointKind: safetyEp?.kind,
    safetyShiftNow: safetyArr != null ? interp(safetyArr) : null,
    effectShiftsNow: Map.unmodifiable(effectMap),
    activeModulatorNames: List.unmodifiable(activeMods),
  );
}
