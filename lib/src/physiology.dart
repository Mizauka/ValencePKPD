import 'dart:math' as math;

import 'pk/math.dart';
import 'types.dart';

/// Reference adult neutral body fat fraction (25.0%, midpoint of typical
/// ~17%–33% adult distribution), ensuring exact identity continuity with
/// weight-only PK scaling and the neutral Widmark `r = 0.615` constant.
const double kReferenceBodyFatFraction = 0.25;

/// Reference adult pharmacokinetic anchor age (30.0 yr) where all age-related
/// body-composition, clearance, hydration, and SHBG modifiers equal 1.0.
const double kReferenceAgeYears = 30.0;

/// Default serum albumin concentration (g/L) used for Vermeulen free hormone
/// equilibrium calculations when no lab albumin is provided.
const double kDefaultAlbuminGL = 43.0;

/// Resolved drug-level body-composition & age-clearance distribution profile.
class DrugBodyCompositionProfile {
  const DrugBodyCompositionProfile({
    required this.mode,
    required this.adiposePartitionWeight,
    this.logP,
    this.renalClearanceFraction = 0.20,
    this.phase2Conjugated = false,
  });

  /// Neutral total-body-weight profile (identical to legacy `weightKg` scaling).
  static const DrugBodyCompositionProfile totalWeightDefault =
      DrugBodyCompositionProfile(
        mode: BodyCompositionScalingMode.totalWeight,
        adiposePartitionWeight: kReferenceBodyFatFraction,
        renalClearanceFraction: 0.20,
        phase2Conjugated: false,
      );

  final BodyCompositionScalingMode mode;

  /// Effective adipose distribution fraction in `[0.0, 1.0]`:
  /// - `0.0`: purely aqueous / lean mass distribution
  /// - `0.25` (`kReferenceBodyFatFraction`): identical to Total Body Weight
  /// - `> 0.25`: preferential adipose tissue distribution (lipophilic drugs)
  final double adiposePartitionWeight;

  /// Optional octanol-water partition coefficient (`logP`) metadata.
  final double? logP;

  /// Approximate fraction of systemic clearance mediated by renal excretion
  /// (`[0.0, 1.0]`), governing sensitivity to age-related GFR decline.
  final double renalClearanceFraction;

  /// True when hepatic elimination relies predominantly on Phase II
  /// glucuronidation/conjugation (e.g. lorazepam, oxazepam, temazepam,
  /// lamotrigine), which is relatively preserved in older age compared with
  /// Phase I CYP oxidation.
  final bool phase2Conjugated;
}

({double renalFraction, bool phase2Conjugated}) _resolveClearancePathway(
  DrugRecord drug,
) {
  final idLow = drug.drugId.toLowerCase();
  final nameLow = drug.name.toLowerCase();
  final groupUp = drug.groupId.trim().toUpperCase();
  final ddiLow = (drug.ddiClass ?? '').toLowerCase();
  final catLow = (drug.category ?? '').toLowerCase();

  final phase2Conjugated =
      idLow.contains('lorazepam') ||
      nameLow.contains('lorazepam') ||
      idLow.contains('oxazepam') ||
      nameLow.contains('oxazepam') ||
      idLow.contains('temazepam') ||
      nameLow.contains('temazepam') ||
      idLow.contains('lamotrigine') ||
      nameLow.contains('lamotrigine') ||
      idLow.contains('morphine') ||
      nameLow.contains('morphine') ||
      idLow.contains('acetaminophen') ||
      idLow.contains('paracetamol');

  final rawRenal = drug.parameters['renal_clearance_fraction'];
  if (rawRenal != null && rawRenal.isFinite) {
    return (
      renalFraction: rawRenal.clamp(0.0, 1.0),
      phase2Conjugated: phase2Conjugated,
    );
  }

  if (idLow.contains('lithium') ||
      nameLow.contains('lithium') ||
      ddiLow == 'gabapentinoid' ||
      idLow.contains('gabapentin') ||
      idLow.contains('pregabalin') ||
      idLow.contains('metformin') ||
      idLow.contains('amisulpride') ||
      idLow.contains('sulpiride') ||
      idLow.contains('paliperidone') ||
      idLow.contains('memantine') ||
      idLow.contains('topiramate') ||
      idLow.contains('levetiracetam') ||
      idLow.contains('acamprosate') ||
      idLow.contains('atenolol') ||
      idLow.contains('digoxin')) {
    return (renalFraction: 0.90, phase2Conjugated: phase2Conjugated);
  }

  if (idLow.contains('amphetamine') ||
      nameLow.contains('amphetamine') ||
      idLow.contains('lisdexamfetamine') ||
      idLow.contains('venlafaxine') ||
      idLow.contains('desvenlafaxine') ||
      idLow.contains('milnacipran') ||
      idLow.contains('bupropion')) {
    return (renalFraction: 0.40, phase2Conjugated: phase2Conjugated);
  }

  if (drug.modelType == ModelType.widmarkBac ||
      ddiLow == 'alcohol' ||
      idLow.contains('alcohol') ||
      idLow.contains('ethanol')) {
    return (renalFraction: 0.05, phase2Conjugated: false);
  }

  if (groupUp == 'E2' ||
      groupUp == 'P4' ||
      groupUp == 'T' ||
      groupUp == 'CPA' ||
      groupUp == 'BICA' ||
      drug.source == DrugSource.hrt ||
      catLow == 'endocrine' ||
      ddiLow == 'benzodiazepine' ||
      catLow.contains('benzodiazepine') ||
      ddiLow == 'cannabis' ||
      catLow.contains('cannabinoid') ||
      catLow.contains('antipsychotic')) {
    return (renalFraction: 0.10, phase2Conjugated: phase2Conjugated);
  }

  return (renalFraction: 0.20, phase2Conjugated: phase2Conjugated);
}

/// Resolves the body-composition & clearance-pathway profile for [drug].
///
/// Precedence:
/// 1. Explicit `drug.vdScalingMode` / `parameters['adipose_partition_weight']`
/// 2. Explicit `drug.logP` / `parameters['log_p']`
/// 3. Pharmacological class & model heuristics (Widmark/lithium -> TBW,
///    steroidal HRT -> moderately lipophilic, BZD/cannabinoid/antipsychotic ->
///    lipophilic, polar CNS/gabapentinoid/xanthine -> lean mass).
DrugBodyCompositionProfile resolveDrugBodyCompositionProfile(DrugRecord drug) {
  final rawAdipose = drug.parameters['adipose_partition_weight'];
  final rawLogP = drug.logP ?? drug.parameters['log_p'];
  final explicitMode = drug.vdScalingMode;
  final pathway = _resolveClearancePathway(drug);

  double? adiposeFromLogP(double? logP) {
    if (logP == null || !logP.isFinite) return null;
    // Smooth linear-clamped mapping:
    // logP <= -0.5 -> 0.0 (hydrophilic), logP ~ 1.4 -> 0.25 (neutral),
    // logP ~ 3.8 (E2/diazepam) -> 0.56, logP >= 5.5 -> 0.78 (strongly lipophilic).
    return ((logP + 0.5) * 0.13).clamp(0.0, 0.78);
  }

  if (explicitMode != null && explicitMode != BodyCompositionScalingMode.auto) {
    final fallbackWeight = switch (explicitMode) {
      BodyCompositionScalingMode.totalWeight => kReferenceBodyFatFraction,
      BodyCompositionScalingMode.totalBodyWater => 0.0,
      BodyCompositionScalingMode.leanBodyMass => 0.05,
      BodyCompositionScalingMode.lipophilicComposite =>
        adiposeFromLogP(rawLogP) ?? 0.52,
      BodyCompositionScalingMode.auto => kReferenceBodyFatFraction,
    };
    final weight = (rawAdipose != null && rawAdipose.isFinite)
        ? rawAdipose.clamp(0.0, 1.0)
        : fallbackWeight;
    return DrugBodyCompositionProfile(
      mode: explicitMode,
      adiposePartitionWeight: weight,
      logP: rawLogP,
      renalClearanceFraction: pathway.renalFraction,
      phase2Conjugated: pathway.phase2Conjugated,
    );
  }

  if (rawAdipose != null && rawAdipose.isFinite) {
    final w = rawAdipose.clamp(0.0, 1.0);
    final inferredMode = w <= 0.02
        ? BodyCompositionScalingMode.totalBodyWater
        : (w <= 0.12
              ? BodyCompositionScalingMode.leanBodyMass
              : BodyCompositionScalingMode.lipophilicComposite);
    return DrugBodyCompositionProfile(
      mode: inferredMode,
      adiposePartitionWeight: w,
      logP: rawLogP,
      renalClearanceFraction: pathway.renalFraction,
      phase2Conjugated: pathway.phase2Conjugated,
    );
  }

  final fromLogP = adiposeFromLogP(rawLogP);
  if (fromLogP != null) {
    final inferredMode = fromLogP <= 0.05
        ? BodyCompositionScalingMode.totalBodyWater
        : (fromLogP <= 0.15
              ? BodyCompositionScalingMode.leanBodyMass
              : BodyCompositionScalingMode.lipophilicComposite);
    return DrugBodyCompositionProfile(
      mode: inferredMode,
      adiposePartitionWeight: fromLogP,
      logP: rawLogP,
      renalClearanceFraction: pathway.renalFraction,
      phase2Conjugated: pathway.phase2Conjugated,
    );
  }

  final idLow = drug.drugId.toLowerCase();
  final nameLow = drug.name.toLowerCase();
  final groupUp = drug.groupId.trim().toUpperCase();
  final ddiLow = (drug.ddiClass ?? '').toLowerCase();
  final catLow = (drug.category ?? '').toLowerCase();

  if (drug.modelType == ModelType.widmarkBac ||
      ddiLow == 'alcohol' ||
      idLow.contains('alcohol') ||
      idLow.contains('ethanol') ||
      idLow.contains('lithium') ||
      nameLow.contains('lithium')) {
    return DrugBodyCompositionProfile(
      mode: BodyCompositionScalingMode.totalBodyWater,
      adiposePartitionWeight: 0.0,
      renalClearanceFraction: pathway.renalFraction,
      phase2Conjugated: pathway.phase2Conjugated,
    );
  }

  if (ddiLow == 'gabapentinoid' ||
      ddiLow == 'caffeine' ||
      ddiLow == 'alcohol_ghb' ||
      idLow.contains('gabapentin') ||
      idLow.contains('pregabalin') ||
      idLow.contains('caffeine') ||
      idLow.contains('metformin')) {
    return DrugBodyCompositionProfile(
      mode: BodyCompositionScalingMode.leanBodyMass,
      adiposePartitionWeight: 0.05,
      renalClearanceFraction: pathway.renalFraction,
      phase2Conjugated: pathway.phase2Conjugated,
    );
  }

  if (ddiLow == 'cannabis' ||
      catLow.contains('cannabinoid') ||
      ddiLow == 'benzodiazepine' ||
      catLow.contains('benzodiazepine') ||
      catLow.contains('antipsychotic')) {
    return DrugBodyCompositionProfile(
      mode: BodyCompositionScalingMode.lipophilicComposite,
      adiposePartitionWeight: 0.58,
      renalClearanceFraction: pathway.renalFraction,
      phase2Conjugated: pathway.phase2Conjugated,
    );
  }

  if (groupUp == 'E2' ||
      groupUp == 'P4' ||
      groupUp == 'T' ||
      groupUp == 'CPA' ||
      groupUp == 'BICA' ||
      drug.source == DrugSource.hrt ||
      catLow == 'endocrine') {
    return DrugBodyCompositionProfile(
      mode: BodyCompositionScalingMode.lipophilicComposite,
      adiposePartitionWeight: 0.45,
      renalClearanceFraction: pathway.renalFraction,
      phase2Conjugated: pathway.phase2Conjugated,
    );
  }

  // Moderate small-molecule default: slightly lipophilic yet conservative.
  return DrugBodyCompositionProfile(
    mode: BodyCompositionScalingMode.lipophilicComposite,
    adiposePartitionWeight: 0.32,
    renalClearanceFraction: pathway.renalFraction,
    phase2Conjugated: pathway.phase2Conjugated,
  );
}

const Object _kUnset = Object();

/// Immutable, isolate-sendable physiological & body-composition profile used
/// across PK simulation, PD/tolerance scaling, and E2 HRT SHBG prediction.
///
/// When only [weightKg] is provided (`heightCm`, `bodyFatPercent`, and
/// `leanBodyMassKgOverride` are all `null`), [hasBodyComposition] is `false`
/// and every scaling helper degrades identically to legacy weight-only math.
class UserPhysiology {
  const UserPhysiology({
    this.weightKg = 60.0,
    this.heightCm,
    this.bodyFatPercent,
    this.leanBodyMassKgOverride,
    this.albuminGL = kDefaultAlbuminGL,
    this.baselineShbgNmolL,
    this.ageYears,
    this.ageBracket,
    this.cypPhenotypes = const {},
  });

  factory UserPhysiology.fromWeight(double weightKg) =>
      UserPhysiology(weightKg: weightKg);

  final double weightKg;

  /// Standing height in centimeters (`[80, 260]`). Used to compute BMI, BSA,
  /// and neutral Janmahasatian Fat-Free Mass when body fat % is omitted.
  final double? heightCm;

  /// Direct body fat percentage in `%` (e.g., `22.5` for 22.5%, valid `[3, 70]`).
  /// Takes precedence over BMI-derived estimation when present.
  final double? bodyFatPercent;

  /// Reserved direct Lean Body Mass / Fat-Free Mass override in kg (`[15, 200]`),
  /// e.g. from DEXA or BIA measurement.
  final double? leanBodyMassKgOverride;

  /// Serum albumin concentration in `g/L` (default `43.0`, valid `[15, 65]`),
  /// used by Vermeulen free / bioavailable hormone calculations.
  final double albuminGL;

  /// Optional user off-HRT / baseline SHBG concentration in `nmol/L` (`[5, 300]`).
  final double? baselineShbgNmolL;

  /// Optional exact age in years (`[10, 120]`). Takes precedence over
  /// [ageBracket] when both are supplied.
  final double? ageYears;

  /// Optional objective human developmental age bracket (§10.10, §20.11).
  /// Used when [ageYears] is omitted for privacy-friendly developmental PK/SHBG
  /// adjustment.
  final AgeBracket? ageBracket;

  /// Reserved pharmacogenomic enzyme phenotype hooks for P3 M5
  /// (e.g., `{'CYP2D6': 'IM', 'CYP2C19': 'EM'}`).
  final Map<String, String> cypPhenotypes;

  double get safeWeightKg =>
      (weightKg.isFinite && weightKg > 0) ? weightKg : 60.0;

  double? get validHeightCm =>
      (heightCm != null &&
          heightCm!.isFinite &&
          heightCm! >= 80.0 &&
          heightCm! <= 260.0)
      ? heightCm
      : null;

  double? get validBodyFatPercent =>
      (bodyFatPercent != null &&
          bodyFatPercent!.isFinite &&
          bodyFatPercent! >= 3.0 &&
          bodyFatPercent! <= 70.0)
      ? bodyFatPercent
      : null;

  double? get validLeanBodyMassOverrideKg =>
      (leanBodyMassKgOverride != null &&
          leanBodyMassKgOverride!.isFinite &&
          leanBodyMassKgOverride! >= 15.0 &&
          leanBodyMassKgOverride! <= 200.0)
      ? math.min(leanBodyMassKgOverride!, safeWeightKg * 0.97)
      : null;

  double get validAlbuminGL =>
      (albuminGL.isFinite && albuminGL >= 15.0 && albuminGL <= 65.0)
      ? albuminGL
      : kDefaultAlbuminGL;

  double? get validBaselineShbgNmolL =>
      (baselineShbgNmolL != null &&
          baselineShbgNmolL!.isFinite &&
          baselineShbgNmolL! >= 5.0 &&
          baselineShbgNmolL! <= 300.0)
      ? baselineShbgNmolL
      : null;

  double? get validAgeYears =>
      (ageYears != null &&
          ageYears!.isFinite &&
          ageYears! >= 10.0 &&
          ageYears! <= 120.0)
      ? ageYears
      : null;

  /// Effective continuous age (`yr`), resolving explicit [validAgeYears] first
  /// and falling back to [ageBracket.representativeAgeYears].
  double? get effectiveAgeYears =>
      validAgeYears ?? ageBracket?.representativeAgeYears;

  /// Effective objective developmental stage derived from [validAgeYears] or
  /// directly from [ageBracket].
  AgeBracket? get effectiveAgeBracket => validAgeYears != null
      ? AgeBracket.fromAgeYears(validAgeYears)
      : ageBracket;

  /// True when effective age comes from a developmental bracket rather than an
  /// exact numeric age.
  bool get isAgeFromBracket => validAgeYears == null && ageBracket != null;

  /// Whether either an exact age or a developmental age bracket is active.
  bool get hasAge => effectiveAgeYears != null;

  /// Whether any body-composition input beyond raw weight is available.
  bool get hasBodyComposition =>
      validHeightCm != null ||
      validBodyFatPercent != null ||
      validLeanBodyMassOverrideKg != null;

  /// Whether any non-default extended physiological field is populated.
  bool get hasExtendedProfile =>
      hasBodyComposition ||
      (validAlbuminGL - kDefaultAlbuminGL).abs() > 1e-6 ||
      validBaselineShbgNmolL != null ||
      validAgeYears != null ||
      ageBracket != null ||
      cypPhenotypes.isNotEmpty;

  /// Body Mass Index (`kg/m²`), or `null` when height is unset.
  double? get bmi {
    final h = validHeightCm;
    if (h == null) return null;
    final hM = h / 100.0;
    return safeWeightKg / (hM * hM);
  }

  /// Mosteller Body Surface Area (`m²`), or `null` when height is unset.
  double? get bsaM2 {
    final h = validHeightCm;
    if (h == null) return null;
    return math.sqrt(h * safeWeightKg / 3600.0);
  }

  /// Devine neutral midpoint Ideal Body Weight (`kg`), or `null` when height is
  /// unset.
  double? get idealBodyWeightKg {
    final h = validHeightCm;
    if (h == null) return null;
    final inchesOver5Ft = (h / 2.54) - 60.0;
    return math.max(30.0, 47.75 + 2.3 * inchesOver5Ft);
  }

  /// Adjusted Body Weight (`IBW + 0.4 * (W - IBW)` when `W > IBW`, else `W`).
  double? get adjustedBodyWeightKg {
    final ibw = idealBodyWeightKg;
    if (ibw == null) return null;
    return safeWeightKg > ibw ? ibw + 0.4 * (safeWeightKg - ibw) : safeWeightKg;
  }

  /// True when body fat % & LBM are estimated from BMI rather than explicitly
  /// entered by the user.
  bool get isBodyFatEstimated =>
      validBodyFatPercent == null &&
      validLeanBodyMassOverrideKg == null &&
      validHeightCm != null;

  /// Lean Body Mass / Fat-Free Mass (`kg`).
  ///
  /// Uses direct LBM override -> direct body fat % -> sex-neutral midpoint of
  /// Janmahasatian et al. (2005) FFM from BMI (with conservative
  /// Deurenberg-aligned age sarcopenia/adiposity adjustment anchored at 30 yr
  /// when age is provided). Returns `null` when no body-composition inputs exist.
  double? get leanBodyMassKg {
    final ov = validLeanBodyMassOverrideKg;
    if (ov != null) return ov;

    final bf = validBodyFatPercent;
    if (bf != null) {
      return (safeWeightKg * (1.0 - bf / 100.0)).clamp(
        safeWeightKg * 0.25,
        safeWeightKg * 0.97,
      );
    }

    final b = bmi;
    if (b != null) {
      // Sex-neutral midpoint of Janmahasatian (2005) PopPK FFM equations.
      final ffmMale = 9270.0 * safeWeightKg / (6680.0 + 216.0 * b);
      final ffmFemale = 9270.0 * safeWeightKg / (8780.0 + 244.0 * b);
      var neutral = 0.5 * (ffmMale + ffmFemale);
      final age = effectiveAgeYears;
      if (age != null) {
        // Conservative ~0.20% body fat/year shift at constant BMI relative to
        // 30 yr reference adult (Deurenberg 1991 / Gallagher 2000).
        final deltaBf = (0.0020 * (age - kReferenceAgeYears)).clamp(
          -0.04,
          0.10,
        );
        final baseFatFrac = 1.0 - (neutral / safeWeightKg);
        neutral = safeWeightKg * (1.0 - (baseFatFrac + deltaBf));
      }
      return neutral.clamp(safeWeightKg * 0.30, safeWeightKg * 0.95);
    }
    return null;
  }

  /// Adipose / fat mass (`kg`), or `null` when body composition is unset.
  double? get fatMassKg {
    final lbm = leanBodyMassKg;
    if (lbm == null) return null;
    return math.max(0.0, safeWeightKg - lbm);
  }

  /// Effective body fat percentage (`%`), using explicit input or BMI-derived
  /// Janmahasatian estimate.
  double? get effectiveBodyFatPercent {
    final bf = validBodyFatPercent;
    if (bf != null) return bf;
    final lbm = leanBodyMassKg;
    if (lbm == null) return null;
    return ((1.0 - lbm / safeWeightKg) * 100.0).clamp(3.0, 70.0);
  }

  /// Estimated Total Body Water (`L`, Pace-Rathbun 0.73 × LBM).
  double? get totalBodyWaterL {
    final lbm = leanBodyMassKg;
    if (lbm == null) return null;
    return 0.73 * lbm;
  }

  /// Age-dependent renal clearance multiplier anchored at [kReferenceAgeYears]
  /// (`1.0` when age is omitted or `30 yr`). Captures mild adolescent peak GFR
  /// and ~0.95%/yr healthy-aging GFR decline after age 30.
  double ageRenalClearanceFactor() {
    final age = effectiveAgeYears;
    if (age == null) return 1.0;
    if (age <= kReferenceAgeYears) {
      return (1.0 + 0.003 * (kReferenceAgeYears - age)).clamp(1.0, 1.08);
    }
    return math.exp(-0.0095 * (age - kReferenceAgeYears)).clamp(0.40, 1.0);
  }

  /// Age-dependent hepatic clearance multiplier anchored at adult steady-state
  /// (`25–35 yr` -> `1.0`). Reflects higher weight-normalized liver mass in
  /// adolescence and ~0.60%/yr decline in hepatic perfusion / Phase I CYP
  /// capacity after age 35 (with gentler ~0.25%/yr slope for Phase II
  /// glucuronidation-dominated drugs such as lorazepam/oxazepam/lamotrigine).
  double ageHepaticClearanceFactor({bool phase2Conjugated = false}) {
    final age = effectiveAgeYears;
    if (age == null) return 1.0;
    if (age < 25.0) {
      return (1.0 + 0.006 * (25.0 - age)).clamp(1.0, 1.12);
    }
    if (age <= 35.0) return 1.0;
    if (phase2Conjugated) {
      return math.exp(-0.0025 * (age - 35.0)).clamp(0.80, 1.0);
    }
    return math.exp(-0.0060 * (age - 35.0)).clamp(0.60, 1.0);
  }

  /// Blended age clearance multiplier weighted by [profile.renalClearanceFraction].
  /// Returns `1.0` identically when age is omitted or equals `30 yr`.
  double effectiveAgeClearanceFactor(DrugBodyCompositionProfile profile) {
    if (!hasAge) return 1.0;
    final fr = profile.renalClearanceFraction.clamp(0.0, 1.0);
    final renal = ageRenalClearanceFactor();
    final hepatic = ageHepaticClearanceFactor(
      phase2Conjugated: profile.phase2Conjugated,
    );
    return (fr * renal + (1.0 - fr) * hepatic).clamp(0.40, 1.15);
  }

  /// Effective distribution weight (`kg`) for scaling a drug's `Vd = vdPerKg * W_vd`.
  ///
  /// At `bodyFat == 25%` (`kReferenceBodyFatFraction`) or when body composition
  /// is omitted, equals [safeWeightKg] identically.
  double effectiveVdWeightKg(DrugBodyCompositionProfile profile) {
    final w = safeWeightKg;
    if (!hasBodyComposition ||
        profile.mode == BodyCompositionScalingMode.totalWeight) {
      return w;
    }
    final lbm = leanBodyMassKg;
    final fm = fatMassKg;
    if (lbm == null || fm == null) return w;

    const fatRef = kReferenceBodyFatFraction;
    const lbmRef = 1.0 - kReferenceBodyFatFraction;
    final wFat = switch (profile.mode) {
      BodyCompositionScalingMode.totalBodyWater => 0.0,
      BodyCompositionScalingMode.leanBodyMass =>
        profile.adiposePartitionWeight.clamp(0.0, 0.15),
      BodyCompositionScalingMode.lipophilicComposite ||
      BodyCompositionScalingMode.auto =>
        profile.adiposePartitionWeight.clamp(0.0, 1.0),
      BodyCompositionScalingMode.totalWeight => fatRef,
    };

    final raw = (1.0 - wFat) * (lbm / lbmRef) + wFat * (fm / fatRef);
    return raw.clamp(w * 0.45, w * 2.50);
  }

  /// Effective metabolic/renal clearance weight (`kg`) anchored predominantly
  /// to Lean Body Mass (Janmahasatian / Green & Duffull 2004).
  ///
  /// Equals [safeWeightKg] identically at `bodyFat == 25%` or when body
  /// composition is omitted.
  double effectiveClearanceWeightKg() {
    final w = safeWeightKg;
    if (!hasBodyComposition) return w;
    final lbm = leanBodyMassKg;
    if (lbm == null) return w;
    const lbmRef = 1.0 - kReferenceBodyFatFraction;
    final raw = 0.85 * (lbm / lbmRef) + 0.15 * w;
    return raw.clamp(w * 0.55, w * 1.50);
  }

  /// Computes the elimination rate constant multiplier (`k_e = CL / Vd`)
  /// accounting for optional allometric clearance scaling, body-composition
  /// `CL / Vd` decoupling, and age-related renal/hepatic clearance scaling.
  ///
  /// Reduces identically to `allometricWeight ? allometricClearanceFactor(W) : 1.0`
  /// when body composition and age are absent (or at reference `25% BF, 30 yr`).
  double effectiveEliminationRateFactor(
    DrugBodyCompositionProfile profile, {
    required bool allometricWeight,
    double refWeightKg = 70.0,
  }) {
    final w = safeWeightKg;
    final ageCl = effectiveAgeClearanceFactor(profile);
    final double base;
    if (!hasBodyComposition ||
        profile.mode == BodyCompositionScalingMode.totalWeight) {
      base = allometricWeight
          ? allometricClearanceFactor(w, refWeightKg)
          : 1.0;
    } else {
      final wVd = effectiveVdWeightKg(profile);
      final wCl = effectiveClearanceWeightKg();
      final clToVdRatio = (wCl / wVd).clamp(0.45, 2.0);
      base = allometricWeight
          ? allometricClearanceFactor(wCl, refWeightKg) * clToVdRatio
          : clToVdRatio;
    }
    if ((ageCl - 1.0).abs() <= 1e-12) return base;
    return (base * ageCl).clamp(0.30, 2.20);
  }

  /// Effective Widmark ethanol distribution factor `r` scaled by Lean Body Mass
  /// (Total Body Water) fraction, or by direct Watson-aligned age hydration
  /// drift when only weight + age are provided. Returns [baseR] unchanged when
  /// both body composition and age are absent.
  double effectiveWidmarkR({double baseR = 0.615}) {
    final safeBase = (baseR.isFinite && baseR > 0) ? baseR : 0.615;
    if (hasBodyComposition) {
      final lbm = leanBodyMassKg;
      if (lbm == null) return safeBase;
      const lbmRef = 1.0 - kReferenceBodyFatFraction;
      return (safeBase * (lbm / safeWeightKg) / lbmRef).clamp(0.42, 0.82);
    }
    final age = effectiveAgeYears;
    if (age != null) {
      final hydrationFactor = (1.0 - 0.0025 * (age - kReferenceAgeYears))
          .clamp(0.75, 1.12);
      return (safeBase * hydrationFactor).clamp(0.42, 0.82);
    }
    return safeBase;
  }

  UserPhysiology copyWith({
    double? weightKg,
    Object? heightCm = _kUnset,
    Object? bodyFatPercent = _kUnset,
    Object? leanBodyMassKgOverride = _kUnset,
    double? albuminGL,
    Object? baselineShbgNmolL = _kUnset,
    Object? ageYears = _kUnset,
    Object? ageBracket = _kUnset,
    Map<String, String>? cypPhenotypes,
  }) => UserPhysiology(
    weightKg: weightKg ?? this.weightKg,
    heightCm: identical(heightCm, _kUnset) ? this.heightCm : heightCm as double?,
    bodyFatPercent: identical(bodyFatPercent, _kUnset)
        ? this.bodyFatPercent
        : bodyFatPercent as double?,
    leanBodyMassKgOverride: identical(leanBodyMassKgOverride, _kUnset)
        ? this.leanBodyMassKgOverride
        : leanBodyMassKgOverride as double?,
    albuminGL: albuminGL ?? this.albuminGL,
    baselineShbgNmolL: identical(baselineShbgNmolL, _kUnset)
        ? this.baselineShbgNmolL
        : baselineShbgNmolL as double?,
    ageYears: identical(ageYears, _kUnset) ? this.ageYears : ageYears as double?,
    ageBracket: identical(ageBracket, _kUnset)
        ? this.ageBracket
        : ageBracket as AgeBracket?,
    cypPhenotypes: cypPhenotypes ?? this.cypPhenotypes,
  );

  Map<String, dynamic> toJson({bool includeWeight = false}) => {
    if (includeWeight) 'weight_kg': safeWeightKg,
    if (validHeightCm != null) 'height_cm': validHeightCm,
    if (validBodyFatPercent != null) 'body_fat_percent': validBodyFatPercent,
    if (validLeanBodyMassOverrideKg != null)
      'lean_body_mass_kg_override': validLeanBodyMassOverrideKg,
    if ((validAlbuminGL - kDefaultAlbuminGL).abs() > 1e-6)
      'albumin_g_l': validAlbuminGL,
    if (validBaselineShbgNmolL != null)
      'baseline_shbg_nmol_l': validBaselineShbgNmolL,
    if (validAgeYears != null) 'age_years': validAgeYears,
    if (ageBracket != null) 'age_bracket': ageBracket!.id,
    if (cypPhenotypes.isNotEmpty) 'cyp_phenotypes': cypPhenotypes,
  };

  factory UserPhysiology.fromJson(
    Map<String, dynamic> json, {
    double fallbackWeightKg = 60.0,
  }) {
    double? readNum(List<String> keys) {
      for (final k in keys) {
        final v = json[k];
        if (v is num && v.isFinite) return v.toDouble();
      }
      return null;
    }

    String? readStr(List<String> keys) {
      for (final k in keys) {
        final v = json[k];
        if (v is String && v.trim().isNotEmpty) return v.trim();
      }
      return null;
    }

    final rawW = readNum(const ['weight_kg', 'weightKg', 'weight']);
    final weight = (rawW != null && rawW > 0) ? rawW : fallbackWeightKg;

    final rawH = readNum(const ['height_cm', 'heightCm']);
    final height = (rawH != null && rawH >= 80.0 && rawH <= 260.0) ? rawH : null;

    final rawBf = readNum(const ['body_fat_percent', 'bodyFatPercent']);
    final bf = (rawBf != null && rawBf >= 3.0 && rawBf <= 70.0) ? rawBf : null;

    final rawLbm = readNum(const [
      'lean_body_mass_kg_override',
      'leanBodyMassKgOverride',
    ]);
    final lbmOv = (rawLbm != null && rawLbm >= 15.0 && rawLbm <= 200.0)
        ? rawLbm
        : null;

    final rawAlb = readNum(const ['albumin_g_l', 'albuminGL']);
    final alb = (rawAlb != null && rawAlb >= 15.0 && rawAlb <= 65.0)
        ? rawAlb
        : kDefaultAlbuminGL;

    final rawShbg = readNum(const ['baseline_shbg_nmol_l', 'baselineShbgNmolL']);
    final shbg = (rawShbg != null && rawShbg >= 5.0 && rawShbg <= 300.0)
        ? rawShbg
        : null;

    final rawAge = readNum(const ['age_years', 'ageYears']);
    final age = (rawAge != null && rawAge >= 10.0 && rawAge <= 120.0)
        ? rawAge
        : null;

    final bracket = AgeBracket.tryFromId(
      readStr(const ['age_bracket', 'ageBracket']),
    );

    final rawCyp = json['cyp_phenotypes'] ?? json['cypPhenotypes'];
    final cyp = <String, String>{};
    if (rawCyp is Map) {
      rawCyp.forEach((k, v) {
        final key = k.toString().trim().toUpperCase();
        final val = v?.toString().trim().toUpperCase() ?? '';
        if (key.isNotEmpty && val.isNotEmpty) {
          cyp[key] = val;
        }
      });
    }

    return UserPhysiology(
      weightKg: weight,
      heightCm: height,
      bodyFatPercent: bf,
      leanBodyMassKgOverride: lbmOv,
      albuminGL: alb,
      baselineShbgNmolL: shbg,
      ageYears: age,
      ageBracket: bracket,
      cypPhenotypes: cyp.isEmpty ? const {} : Map.unmodifiable(cyp),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! UserPhysiology) return false;
    if (weightKg != other.weightKg ||
        heightCm != other.heightCm ||
        bodyFatPercent != other.bodyFatPercent ||
        leanBodyMassKgOverride != other.leanBodyMassKgOverride ||
        albuminGL != other.albuminGL ||
        baselineShbgNmolL != other.baselineShbgNmolL ||
        ageYears != other.ageYears ||
        ageBracket != other.ageBracket ||
        cypPhenotypes.length != other.cypPhenotypes.length) {
      return false;
    }
    for (final entry in cypPhenotypes.entries) {
      if (other.cypPhenotypes[entry.key] != entry.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    weightKg,
    heightCm,
    bodyFatPercent,
    leanBodyMassKgOverride,
    albuminGL,
    baselineShbgNmolL,
    ageYears,
    ageBracket,
    Object.hashAllUnordered(
      cypPhenotypes.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );
}
