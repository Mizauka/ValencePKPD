import 'dart:math' as math;

import 'pk/math.dart';
import 'types.dart';

/// Reference adult neutral body fat fraction (25.0%, midpoint of typical
/// ~17%–33% adult distribution), ensuring exact identity continuity with
/// weight-only PK scaling and the neutral Widmark `r = 0.615` constant.
const double kReferenceBodyFatFraction = 0.25;

/// Default serum albumin concentration (g/L) used for Vermeulen free hormone
/// equilibrium calculations when no lab albumin is provided.
const double kDefaultAlbuminGL = 43.0;

/// Resolved drug-level body-composition distribution parameters.
class DrugBodyCompositionProfile {
  const DrugBodyCompositionProfile({
    required this.mode,
    required this.adiposePartitionWeight,
    this.logP,
  });

  /// Neutral total-body-weight profile (identical to legacy `weightKg` scaling).
  static const DrugBodyCompositionProfile totalWeightDefault =
      DrugBodyCompositionProfile(
        mode: BodyCompositionScalingMode.totalWeight,
        adiposePartitionWeight: kReferenceBodyFatFraction,
      );

  final BodyCompositionScalingMode mode;

  /// Effective adipose distribution fraction in `[0.0, 1.0]`:
  /// - `0.0`: purely aqueous / lean mass distribution
  /// - `0.25` (`kReferenceBodyFatFraction`): identical to Total Body Weight
  /// - `> 0.25`: preferential adipose tissue distribution (lipophilic drugs)
  final double adiposePartitionWeight;

  /// Optional octanol-water partition coefficient (`logP`) metadata.
  final double? logP;
}

/// Resolves the body-composition distribution profile for [drug].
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
    return const DrugBodyCompositionProfile(
      mode: BodyCompositionScalingMode.totalBodyWater,
      adiposePartitionWeight: 0.0,
    );
  }

  if (ddiLow == 'gabapentinoid' ||
      ddiLow == 'caffeine' ||
      ddiLow == 'alcohol_ghb' ||
      idLow.contains('gabapentin') ||
      idLow.contains('pregabalin') ||
      idLow.contains('caffeine') ||
      idLow.contains('metformin')) {
    return const DrugBodyCompositionProfile(
      mode: BodyCompositionScalingMode.leanBodyMass,
      adiposePartitionWeight: 0.05,
    );
  }

  if (ddiLow == 'cannabis' ||
      catLow.contains('cannabinoid') ||
      ddiLow == 'benzodiazepine' ||
      catLow.contains('benzodiazepine') ||
      catLow.contains('antipsychotic')) {
    return const DrugBodyCompositionProfile(
      mode: BodyCompositionScalingMode.lipophilicComposite,
      adiposePartitionWeight: 0.58,
    );
  }

  if (groupUp == 'E2' ||
      groupUp == 'P4' ||
      groupUp == 'T' ||
      groupUp == 'CPA' ||
      groupUp == 'BICA' ||
      drug.source == DrugSource.hrt ||
      catLow == 'endocrine') {
    return const DrugBodyCompositionProfile(
      mode: BodyCompositionScalingMode.lipophilicComposite,
      adiposePartitionWeight: 0.45,
    );
  }

  // Moderate small-molecule default: slightly lipophilic yet conservative.
  return const DrugBodyCompositionProfile(
    mode: BodyCompositionScalingMode.lipophilicComposite,
    adiposePartitionWeight: 0.32,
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

  /// Reserved age hook in years (`[10, 120]`) for future renal/SHBG refinement.
  final double? ageYears;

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
  /// Janmahasatian et al. (2005) FFM from BMI. Returns `null` when no body
  /// composition inputs exist.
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
      final neutral = 0.5 * (ffmMale + ffmFemale);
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
  /// accounting for both optional allometric clearance scaling and
  /// body-composition `CL / Vd` decoupling (e.g. prolonged lipophilic `t1/2`
  /// at higher adiposity).
  ///
  /// Reduces identically to `allometricWeight ? allometricClearanceFactor(W) : 1.0`
  /// when body composition is absent or `profile.mode == totalWeight`.
  double effectiveEliminationRateFactor(
    DrugBodyCompositionProfile profile, {
    required bool allometricWeight,
    double refWeightKg = 70.0,
  }) {
    final w = safeWeightKg;
    if (!hasBodyComposition ||
        profile.mode == BodyCompositionScalingMode.totalWeight) {
      return allometricWeight
          ? allometricClearanceFactor(w, refWeightKg)
          : 1.0;
    }
    final wVd = effectiveVdWeightKg(profile);
    final wCl = effectiveClearanceWeightKg();
    final clToVdRatio = (wCl / wVd).clamp(0.45, 2.0);
    if (allometricWeight) {
      return allometricClearanceFactor(wCl, refWeightKg) * clToVdRatio;
    }
    return clToVdRatio;
  }

  /// Effective Widmark ethanol distribution factor `r` scaled by Lean Body Mass
  /// (Total Body Water) fraction. Returns [baseR] unchanged when body
  /// composition is absent.
  double effectiveWidmarkR({double baseR = 0.615}) {
    final safeBase = (baseR.isFinite && baseR > 0) ? baseR : 0.615;
    if (!hasBodyComposition) return safeBase;
    final lbm = leanBodyMassKg;
    if (lbm == null) return safeBase;
    const lbmRef = 1.0 - kReferenceBodyFatFraction;
    return (safeBase * (lbm / safeWeightKg) / lbmRef).clamp(0.42, 0.82);
  }

  UserPhysiology copyWith({
    double? weightKg,
    Object? heightCm = _kUnset,
    Object? bodyFatPercent = _kUnset,
    Object? leanBodyMassKgOverride = _kUnset,
    double? albuminGL,
    Object? baselineShbgNmolL = _kUnset,
    Object? ageYears = _kUnset,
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
    Object.hashAllUnordered(
      cypPhenotypes.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );
}
