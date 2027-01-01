import 'pharmacology_specs.dart';
export 'pharmacology_specs.dart';

enum ModelType {
  oneCompartment('one_compartment'),
  twoCompartment('two_compartment'),
  multiCompartment('multi_compartment'),
  biExponential('bi_exponential'),
  zeroOrderPatch('zero_order_patch'),
  widmarkBac('widmark_bac'),
  trackedOnly('tracked_only');

  const ModelType(this.id);
  final String id;

  static ModelType? tryFromId(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    for (final v in ModelType.values) {
      if (v.id == raw) return v;
    }
    return null;
  }

  static ModelType fromId(String? raw) =>
      tryFromId(raw) ?? ModelType.oneCompartment;
}

enum DrugSource { hrt, journal, custom }

enum JournalGroup {
  common('common'),
  prescription('prescription'),
  chinaClass2('china_class2'),
  chinaClass1('china_class1'),
  blackZone('black_zone');

  const JournalGroup(this.id);
  final String id;

  static JournalGroup? fromId(String? raw) {
    for (final value in JournalGroup.values) {
      if (value.id == raw) return value;
    }
    return null;
  }
}

enum CalibrationModelType {
  ratio('ratio'),
  ouKalman('ou-kalman');

  const CalibrationModelType(this.id);
  final String id;

  static CalibrationModelType fromId(String? raw) => raw == 'ou-kalman'
      ? CalibrationModelType.ouKalman
      : CalibrationModelType.ratio;
}

enum SublingualTier {
  quick('quick'),
  casual('casual'),
  standard('standard'),
  strict('strict');

  const SublingualTier(this.id);
  final String id;

  static SublingualTier? fromId(String? raw) {
    for (final v in SublingualTier.values) {
      if (v.id == raw) return v;
    }
    return null;
  }
}

enum GelSite {
  arm('arm'),
  thigh('thigh'),
  scrotal('scrotal');

  const GelSite(this.id);
  final String id;

  static GelSite? fromId(String? raw) {
    for (final v in GelSite.values) {
      if (v.id == raw) return v;
    }
    return null;
  }
}

class DoseExtras {
  const DoseExtras({
    this.sublingualTier,
    this.sublingualHoldMin,
    this.sublingualTheta,
    this.gelSite,
    this.releaseRateUgDay,
    this.patchWearH,
    this.mealState,
    this.consumptionDurationH,
  });

  final SublingualTier? sublingualTier;
  final double? sublingualHoldMin;
  final double? sublingualTheta;
  final GelSite? gelSite;
  final double? releaseRateUgDay;
  final double? patchWearH;
  final MealState? mealState;
  final double? consumptionDurationH;

  DoseExtras copyWith({
    SublingualTier? sublingualTier,
    double? sublingualHoldMin,
    double? sublingualTheta,
    GelSite? gelSite,
    double? releaseRateUgDay,
    double? patchWearH,
    MealState? mealState,
    double? consumptionDurationH,
  }) => DoseExtras(
    sublingualTier: sublingualTier ?? this.sublingualTier,
    sublingualHoldMin: sublingualHoldMin ?? this.sublingualHoldMin,
    sublingualTheta: sublingualTheta ?? this.sublingualTheta,
    gelSite: gelSite ?? this.gelSite,
    releaseRateUgDay: releaseRateUgDay ?? this.releaseRateUgDay,
    patchWearH: patchWearH ?? this.patchWearH,
    mealState: mealState ?? this.mealState,
    consumptionDurationH: consumptionDurationH ?? this.consumptionDurationH,
  );

  factory DoseExtras.fromJson(Map<String, dynamic> json) {
    final rawDur =
        (json['consumption_duration_h'] as num?)?.toDouble() ??
        (json['consumptionDurationH'] as num?)?.toDouble();
    return DoseExtras(
      sublingualTier: SublingualTier.fromId(
        json['sublingual_tier']?.toString() ??
            json['sublingualTier']?.toString(),
      ),
      sublingualHoldMin: (json['sublingual_hold_min'] as num?)?.toDouble(),
      sublingualTheta:
          (json['sublingual_theta'] as num?)?.toDouble() ??
          (json['sublingualTheta'] as num?)?.toDouble(),
      gelSite: GelSite.fromId(
        json['gel_site']?.toString() ?? json['gelSite']?.toString(),
      ),
      releaseRateUgDay:
          (json['release_rate_ug_day'] as num?)?.toDouble() ??
          (json['releaseRateUGPerDay'] as num?)?.toDouble(),
      patchWearH:
          (json['patch_wear_h'] as num?)?.toDouble() ??
          (json['patchWearH'] as num?)?.toDouble(),
      mealState: MealState.tryFromId(
        json['meal_state']?.toString() ?? json['mealState']?.toString(),
      ),
      consumptionDurationH: (rawDur != null && rawDur.isFinite && rawDur > 0)
          ? rawDur
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
    if (sublingualTier != null) 'sublingual_tier': sublingualTier!.id,
    if (sublingualHoldMin != null) 'sublingual_hold_min': sublingualHoldMin,
    if (sublingualTheta != null) 'sublingual_theta': sublingualTheta,
    if (gelSite != null) 'gel_site': gelSite!.id,
    if (releaseRateUgDay != null) 'release_rate_ug_day': releaseRateUgDay,
    if (patchWearH != null) 'patch_wear_h': patchWearH,
    if (mealState != null) 'meal_state': mealState!.id,
    if (consumptionDurationH != null && consumptionDurationH! > 0)
      'consumption_duration_h': consumptionDurationH,
  };
}

class DurationPhase {
  const DurationPhase({
    this.onsetH,
    this.comeupH,
    this.peakH,
    this.offsetH,
    this.afterH,
    this.totalH,
  });

  final double? onsetH;
  final double? comeupH;
  final double? peakH;
  final double? offsetH;
  final double? afterH;
  final double? totalH;

  factory DurationPhase.fromJson(Map<String, dynamic> json) => DurationPhase(
    onsetH: (json['onset_h'] as num?)?.toDouble(),
    comeupH: (json['comeup_h'] as num?)?.toDouble(),
    peakH: (json['peak_h'] as num?)?.toDouble(),
    offsetH: (json['offset_h'] as num?)?.toDouble(),
    afterH: (json['after_h'] as num?)?.toDouble(),
    totalH: (json['total_h'] as num?)?.toDouble(),
  );

  Map<String, dynamic> toJson() => {
    if (onsetH != null) 'onset_h': onsetH,
    if (comeupH != null) 'comeup_h': comeupH,
    if (peakH != null) 'peak_h': peakH,
    if (offsetH != null) 'offset_h': offsetH,
    if (afterH != null) 'after_h': afterH,
    if (totalH != null) 'total_h': totalH,
  };
}

class RouteInfo {
  const RouteInfo({required this.route, required this.unit});

  final String route;
  final String unit;

  factory RouteInfo.fromJson(
    Map<String, dynamic> json, {
    bool strict = true,
  }) {
    final rawRoute = json['route']?.toString().trim() ?? '';
    if (strict && rawRoute.isEmpty) {
      throw const FormatException('RouteInfo missing required non-empty "route"');
    }
    final rawUnit = json['unit']?.toString().trim() ?? '';
    return RouteInfo(
      route: rawRoute.isNotEmpty ? rawRoute : 'oral',
      unit: rawUnit.isNotEmpty ? rawUnit : 'mg',
    );
  }

  Map<String, dynamic> toJson() => {'route': route, 'unit': unit};
}

/// Pharmacodynamic engine mode governing how a substance is rendered and
/// simulated across the PK chart, Effect chart, and Tolerance engine:
/// - [pkOnly]: Endocrine / HRT molecules (E2, P4, T) — PK chart only with
///   target concentration bands; same-molecule esters merge both curve & card.
/// - [occupancy]: Target-occupancy therapies (SSRIs, SNRIs, TCAs, maintenance
///   antipsychotics, mood stabilizers) — receptor/transporter occupancy
///   `Occ(t) = C / (C + IC50)` with therapeutic window bands (e.g. 70%–85% SERT
///   or 60%–80% D2), zero acute tolerance loss, same-target curves merged while
///   molecule cards remain separate.
/// - [acuteTolerance]: Acute psychoactive agents (BZDs, dissociatives,
///   stimulants, opioids, psychedelics, caffeine) — Hill PD curve with dynamic
///   `EC50 / R(t)` right-shift, shared target tolerance `R(t)`, and same-target
///   curve merging with separate molecule cards.
enum PdMode {
  pkOnly('pk_only'),
  occupancy('occupancy'),
  acuteTolerance('acute_tolerance');

  const PdMode(this.id);
  final String id;

  static PdMode? fromId(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    return switch (raw.trim().toLowerCase()) {
      'pk_only' || 'hrt' => PdMode.pkOnly,
      'occupancy' || 'maintenance' || 'steady_state' || 'chronic' =>
        PdMode.occupancy,
      'acute_tolerance' || 'acute' => PdMode.acuteTolerance,
      _ => null,
    };
  }
}

/// Optional drug-level body-composition volume-of-distribution scaling mode
/// (§30.12). Defaults to [auto] when omitted.
enum BodyCompositionScalingMode {
  auto('auto'),
  totalWeight('total_weight'),
  leanBodyMass('lean_body_mass'),
  totalBodyWater('total_body_water'),
  lipophilicComposite('lipophilic_composite');

  const BodyCompositionScalingMode(this.id);
  final String id;

  static BodyCompositionScalingMode? tryFromId(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    return switch (raw.trim().toLowerCase()) {
      'auto' => BodyCompositionScalingMode.auto,
      'total_weight' || 'totalweight' => BodyCompositionScalingMode.totalWeight,
      'lean_body_mass' || 'leanbodymass' || 'lbm' || 'ffm' =>
        BodyCompositionScalingMode.leanBodyMass,
      'total_body_water' || 'totalbodywater' || 'hydrophilic' || 'tbw' =>
        BodyCompositionScalingMode.totalBodyWater,
      'lipophilic_composite' || 'lipophiliccomposite' || 'lipophilic' =>
        BodyCompositionScalingMode.lipophilicComposite,
      _ => null,
    };
  }
}

/// Basis (definition) of a stated `volume_of_distribution` value
/// (dataset `vd_basis`, drug-level or per-route in `route_params`).
///
/// The engine's concentration formula is `C = F_route * Dose / Vd_true`,
/// where the amount kernels already carry the route bioavailability `F`.
/// The basis decides whether the stated value may be used as `Vd_true`
/// directly:
///
/// - [vss] steady-state volume, [vz] terminal-phase volume, [v1] central
///   volume: all are *true* (F-free) volumes. They differ from each other
///   in a multi-compartment system (`V1 < Vss < Vz`), but the engine has
///   no peripheral-volume split to convert between them, so they are used
///   as stated and the basis is retained for display/diagnostics. Using
///   `Vz`/`Vss` as a one-compartment `Vd` understates the early peak;
///   that is a data-modelling caveat, not something to "correct" blindly.
/// - [vdOverF] apparent volume `Vd/F` from extravascular (usually oral)
///   data: the stated value already has the study route's `F` folded in.
///   Using it as `Vd_true` while the kernel also multiplies by `F_route`
///   would count `F` twice (`C = F*Dose/(Vd/F) = F^2*Dose/Vd`). The
///   engine therefore restores `Vd_true = (Vd/F) * F_study`, where
///   `F_study` is the drug-level `bioavailability` parameter, so that
///   `C = F_route*Dose/Vd_true` and, on the study route itself,
///   `C = Dose/(Vd/F)` exactly as the source data imply.
/// - No `vd_basis` field (all current dataset entries): behaviour is
///   exactly as before — the stated value is used as `Vd_true`.
enum VdBasis {
  vss('vss'),
  vz('vz'),
  v1('v1'),
  vdOverF('vd_over_f');

  const VdBasis(this.id);
  final String id;

  static bool isExplicitUnknown(String? raw) =>
      raw != null && raw.trim().toLowerCase() == 'unknown';

  static VdBasis? tryFromId(String? raw) {
    if (raw == null || raw.trim().isEmpty || isExplicitUnknown(raw)) {
      return null;
    }
    return switch (raw.trim().toLowerCase().replaceAll('-', '_')) {
      'vss' || 'v_ss' || 'steady_state' => VdBasis.vss,
      'vz' || 'v_z' || 'terminal' || 'v_beta' || 'vbeta' => VdBasis.vz,
      'v1' || 'v_1' || 'vc' || 'v_c' || 'central' => VdBasis.v1,
      'vd_over_f' ||
      'vd/f' ||
      'vdf' ||
      'vd_f' ||
      'v1/f' ||
      'vss/f' ||
      'vz/f' ||
      'v_over_f' ||
      'v/f' ||
      'apparent' ||
      'vd_apparent' =>
        VdBasis.vdOverF,
      _ => null,
    };
  }
}

/// Objective human developmental & pharmacokinetic age brackets (§10.10, §20.11).
///
/// Boundaries align with established developmental physiology and clinical
/// pharmacology milestones (Tanner pubertal SHBG transition, epiphyseal &
/// neurodevelopmental maturation, adult PopPK peak/steady-state reference,
/// midlife sarcopenia & GFR inflection, and geriatric organ-reserve decline).
enum AgeBracket {
  /// 10–13 yr: Early puberty / peripubertal transition (Tanner I–III; SHBG
  /// still markedly elevated above adult baseline; higher relative TBW &
  /// weight-normalized hepatic metabolism).
  earlyPuberty(
    id: 'early_puberty',
    minAgeYears: 10,
    maxAgeYears: 13,
    representativeAgeYears: 12.0,
  ),

  /// 14–17 yr: Mid-to-late adolescence (Tanner IV–V; CYP/renal clearance
  /// maturing to adult peak; SHBG converging toward young-adult baseline).
  lateAdolescence(
    id: 'late_adolescence',
    minAgeYears: 14,
    maxAgeYears: 17,
    representativeAgeYears: 16.0,
  ),

  /// 18–25 yr: Young adulthood / somatic peak (epiphyseal fusion complete,
  /// peak GFR and hepatic blood flow, prefrontal myelination completing ~25 yr).
  youngAdult(
    id: 'young_adult',
    minAgeYears: 18,
    maxAgeYears: 25,
    representativeAgeYears: 22.0,
  ),

  /// 26–39 yr: Established / prime adulthood (PopPK adult reference plateau;
  /// reference anchor at 30 yr where all age multipliers equal 1.0).
  primeAdult(
    id: 'prime_adult',
    minAgeYears: 26,
    maxAgeYears: 39,
    representativeAgeYears: 32.0,
  ),

  /// 40–59 yr: Midlife metabolic transition (progressive sarcopenia and
  /// visceral adiposity drift, linear GFR and hepatic blood-flow decline,
  /// gradual upward SHBG drift).
  midlife(
    id: 'midlife',
    minAgeYears: 40,
    maxAgeYears: 59,
    representativeAgeYears: 50.0,
  ),

  /// 60–74 yr: Early geriatric / older adulthood (GFR ~25–35% below young-adult
  /// peak, lower Phase I hepatic clearance and TBW, higher SHBG).
  olderAdult(
    id: 'older_adult',
    minAgeYears: 60,
    maxAgeYears: 74,
    representativeAgeYears: 67.0,
  ),

  /// 75+ yr: Advanced age / late geriatric (markedly reduced renal and hepatic
  /// perfusion reserve, smaller hydrophilic Vd, prolonged lipophilic half-life,
  /// elevated SHBG).
  advancedAge(
    id: 'advanced_age',
    minAgeYears: 75,
    maxAgeYears: null,
    representativeAgeYears: 80.0,
  );

  const AgeBracket({
    required this.id,
    required this.minAgeYears,
    required this.maxAgeYears,
    required this.representativeAgeYears,
  });

  final String id;
  final int minAgeYears;
  final int? maxAgeYears;
  final double representativeAgeYears;

  static AgeBracket? tryFromId(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final norm = raw
        .trim()
        .toLowerCase()
        .replaceAll('-', '_')
        .replaceAll(' ', '_');
    return switch (norm) {
      'early_puberty' || 'earlypuberty' || '10_13' => AgeBracket.earlyPuberty,
      'late_adolescence' || 'lateadolescence' || '14_17' =>
        AgeBracket.lateAdolescence,
      'young_adult' || 'youngadult' || '18_25' => AgeBracket.youngAdult,
      'prime_adult' || 'primeadult' || '26_39' => AgeBracket.primeAdult,
      'midlife' || 'middle_adult' || '40_59' => AgeBracket.midlife,
      'older_adult' || 'olderadult' || 'early_geriatric' || '60_74' =>
        AgeBracket.olderAdult,
      'advanced_age' ||
      'advancedage' ||
      'late_geriatric' ||
      '75_plus' ||
      '75+' => AgeBracket.advancedAge,
      _ => null,
    };
  }

  /// Maps a valid exact age (`[10, 120]`) to its objective developmental stage.
  static AgeBracket? fromAgeYears(double? ageYears) {
    if (ageYears == null ||
        !ageYears.isFinite ||
        ageYears < 10.0 ||
        ageYears > 120.0) {
      return null;
    }
    if (ageYears < 14.0) return AgeBracket.earlyPuberty;
    if (ageYears < 18.0) return AgeBracket.lateAdolescence;
    if (ageYears < 26.0) return AgeBracket.youngAdult;
    if (ageYears < 40.0) return AgeBracket.primeAdult;
    if (ageYears < 60.0) return AgeBracket.midlife;
    if (ageYears < 75.0) return AgeBracket.olderAdult;
    return AgeBracket.advancedAge;
  }
}


class DosageTiers {
  const DosageTiers({
    required this.unit,
    required this.light,
    required this.common,
    required this.strong,
    required this.danger,
    this.maxDaily,
    this.scope = 'single',
    this.maxSingle,
    this.dangerSingle,
    this.source,
    this.estimated = false,
  });

  final String unit;
  final double light;
  final double common;
  final double strong;
  final double danger;
  final double? maxDaily;
  /// 'single' (per-dose tiers) or 'daily' (tiers are daily totals).
  final String scope;
  final double? maxSingle;
  final double? dangerSingle;
  final String? source;
  final bool estimated;

  static DosageTiers? tryFromJson(
    Map<String, dynamic> json, {
    String fallbackUnit = 'mg',
    String fallbackScope = 'single',
  }) {
    final light = (json['light'] as num?)?.toDouble();
    final common = (json['common'] as num?)?.toDouble();
    final strong = (json['strong'] as num?)?.toDouble();
    final danger = (json['danger'] as num?)?.toDouble();
    if (light == null ||
        common == null ||
        strong == null ||
        danger == null ||
        !light.isFinite ||
        !common.isFinite ||
        !strong.isFinite ||
        !danger.isFinite ||
        light <= 0 ||
        common < light ||
        strong < common ||
        danger <= strong) {
      return null;
    }
    final rawUnit = json['unit']?.toString().trim() ?? '';
    final maxDaily = (json['max_daily'] as num?)?.toDouble();
    final rawSource = json['source']?.toString().trim();
    final maxSingle = (json['max_single'] as num?)?.toDouble();
    final dangerSingle = (json['danger_single'] as num?)?.toDouble();
    final rawScope = json['scope']?.toString().trim();
    final resolvedScope = (rawScope == 'daily' || rawScope == 'single')
        ? rawScope!
        : (fallbackScope == 'daily' ? 'daily' : 'single');
    return DosageTiers(
      unit: rawUnit.isNotEmpty ? rawUnit : fallbackUnit,
      light: light,
      common: common,
      strong: strong,
      danger: danger,
      maxDaily: (maxDaily != null && maxDaily.isFinite && maxDaily > 0)
          ? maxDaily
          : null,
      scope: resolvedScope,
      maxSingle: (maxSingle != null && maxSingle.isFinite && maxSingle > 0)
          ? maxSingle
          : null,
      dangerSingle:
          (dangerSingle != null && dangerSingle.isFinite && dangerSingle > 0)
              ? dangerSingle
              : null,
      source: (rawSource != null && rawSource.isNotEmpty) ? rawSource : null,
      estimated: json['estimated'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    'unit': unit,
    'light': light,
    'common': common,
    'strong': strong,
    'danger': danger,
    if (maxDaily != null) 'max_daily': maxDaily,
    if (scope != 'single') 'scope': scope,
    if (maxSingle != null) 'max_single': maxSingle,
    if (dangerSingle != null) 'danger_single': dangerSingle,
    if (source != null && source!.isNotEmpty) 'source': source,
    if (estimated) 'estimated': true,
  };
}

/// Active metabolite cascade specification (spec §30.11) describing a first-order
/// parent -> active metabolite transformation evaluated via [stable3StepAmount].
class ActiveMetaboliteSpec {
  const ActiveMetaboliteSpec({
    required this.name,
    this.zhName,
    required this.formationFrac,
    required this.halfLife,
    required this.volumeOfDistribution,
    this.molecularWeight,
    this.potencyRatio = 1.0,
    this.presystemic = false,
    this.oralAbsorptionFrac = 1.0,
    this.activeMoietySum,
    this.ddiClass,
  });

  final String name;
  final String? zhName;

  /// Fraction of absorbed/eliminated parent converted to this active metabolite in `(0, 1]`.
  final double formationFrac;

  /// Metabolite elimination half-life in hours (`> 0`).
  final double halfLife;

  /// Metabolite apparent volume of distribution in L/kg (`> 0`).
  final double volumeOfDistribution;

  /// Optional metabolite molecular weight in g/mol (`> 0`).
  final double? molecularWeight;

  /// Relative pharmacodynamic potency weight versus parent (`> 0`, default `1.0`).
  /// Drives PD/tolerance (`effectConcentrations`) only — never physical PK mass.
  final double potencyRatio;

  /// True when presystemic hepatic/gut first-pass extraction `(f_a - F_parent)`
  /// converts directly to this active metabolite at rate `ka` (§30.11).
  final bool presystemic;

  /// Oral intestinal absorption fraction `f_a` in `(0, 1]` (default `1.0`).
  final double oralAbsorptionFrac;

  /// Explicit override for whether `SimulationOutput.concentrations` reports the
  /// unweighted physical active-moiety sum (`parent + metabolite`) matching
  /// AGNP active-moiety TDM ranges. Defaults to `potencyRatio == 1.0`.
  final bool? activeMoietySum;

  bool get includeInPkSum => activeMoietySum ?? (potencyRatio == 1.0);

  /// Optional independent DDI class ID for the metabolite.
  final String? ddiClass;

  static ActiveMetaboliteSpec? parse(
    dynamic raw, {
    required String drugId,
    required bool strict,
  }) {
    if (raw == null) return null;
    if (raw is! Map) {
      if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") "active_metabolite" must be a JSON object',
        );
      }
      return null;
    }

    double? parsePositiveNum(String field, {bool required = false}) {
      if (!raw.containsKey(field) || raw[field] == null) {
        if (required && strict) {
          throw FormatException(
            'DrugRecord("$drugId") active_metabolite missing required "$field"',
          );
        }
        return null;
      }
      final val = raw[field];
      if (val is! num || !val.toDouble().isFinite || val.toDouble() <= 0) {
        if (strict) {
          throw FormatException(
            'DrugRecord("$drugId") active_metabolite "$field" must be a finite positive number (got $val)',
          );
        }
        return double.nan;
      }
      return val.toDouble();
    }

    final rawName = raw['name'];
    final name = rawName is String ? rawName.trim() : '';
    if (name.isEmpty) {
      if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") active_metabolite missing required non-empty "name"',
        );
      }
      return null;
    }

    final formFrac = parsePositiveNum('formation_frac', required: true);
    if (formFrac == null || formFrac.isNaN || formFrac > 1.0) {
      if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") active_metabolite "formation_frac" must be in (0, 1] (got ${raw['formation_frac']})',
        );
      }
      return null;
    }

    final halfLife = parsePositiveNum('half_life', required: true);
    if (halfLife == null || halfLife.isNaN) return null;

    final vd = parsePositiveNum('volume_of_distribution', required: true);
    if (vd == null || vd.isNaN) return null;

    final mw = parsePositiveNum('molecular_weight');
    if (mw != null && mw.isNaN) return null;

    final potency = parsePositiveNum('potency_ratio');
    if (potency != null && potency.isNaN) return null;

    var presystemic = false;
    if (raw.containsKey('presystemic') && raw['presystemic'] != null) {
      if (raw['presystemic'] is bool) {
        presystemic = raw['presystemic'] as bool;
      } else if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") active_metabolite "presystemic" must be a bool',
        );
      }
    }

    final oralAbs = parsePositiveNum('oral_absorption_frac');
    if (oralAbs != null && (oralAbs.isNaN || oralAbs > 1.0)) {
      if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") active_metabolite "oral_absorption_frac" must be in (0, 1]',
        );
      }
      return null;
    }

    bool? activeMoietySum;
    if (raw.containsKey('active_moiety_sum') &&
        raw['active_moiety_sum'] != null) {
      if (raw['active_moiety_sum'] is bool) {
        activeMoietySum = raw['active_moiety_sum'] as bool;
      } else if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") active_metabolite "active_moiety_sum" must be a bool',
        );
      }
    }

    String? zhName;
    if (raw.containsKey('zh_name') && raw['zh_name'] != null) {
      if (raw['zh_name'] is! String) {
        if (strict) {
          throw FormatException(
            'DrugRecord("$drugId") active_metabolite "zh_name" must be a string',
          );
        }
        return null;
      }
      final trimmed = (raw['zh_name'] as String).trim();
      if (trimmed.isNotEmpty) zhName = trimmed;
    }

    String? ddiClass;
    if (raw.containsKey('ddi_class') && raw['ddi_class'] != null) {
      if (raw['ddi_class'] is! String ||
          (raw['ddi_class'] as String).trim().isEmpty) {
        if (strict) {
          throw FormatException(
            'DrugRecord("$drugId") active_metabolite "ddi_class" must be a non-empty string',
          );
        }
        return null;
      }
      ddiClass = (raw['ddi_class'] as String).trim();
    }

    return ActiveMetaboliteSpec(
      name: name,
      zhName: zhName,
      formationFrac: formFrac,
      halfLife: halfLife,
      volumeOfDistribution: vd,
      molecularWeight: mw,
      potencyRatio: potency ?? 1.0,
      presystemic: presystemic,
      oralAbsorptionFrac: oralAbs ?? 1.0,
      activeMoietySum: activeMoietySum,
      ddiClass: ddiClass,
    );
  }

  ActiveMetaboliteSpec copyWith({double? halfLife}) => ActiveMetaboliteSpec(
    name: name,
    zhName: zhName,
    formationFrac: formationFrac,
    halfLife: halfLife ?? this.halfLife,
    volumeOfDistribution: volumeOfDistribution,
    molecularWeight: molecularWeight,
    potencyRatio: potencyRatio,
    presystemic: presystemic,
    oralAbsorptionFrac: oralAbsorptionFrac,
    activeMoietySum: activeMoietySum,
    ddiClass: ddiClass,
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    if (zhName != null && zhName!.isNotEmpty) 'zh_name': zhName,
    'formation_frac': formationFrac,
    'half_life': halfLife,
    'volume_of_distribution': volumeOfDistribution,
    'molecular_weight': ?molecularWeight,
    if (potencyRatio != 1.0) 'potency_ratio': potencyRatio,
    if (presystemic) 'presystemic': true,
    if ((oralAbsorptionFrac - 1.0).abs() > 1e-9)
      'oral_absorption_frac': oralAbsorptionFrac,
    if (activeMoietySum != null) 'active_moiety_sum': activeMoietySum,
    if (ddiClass != null && ddiClass!.isNotEmpty) 'ddi_class': ddiClass,
  };
}

class DrugRecord {
  const DrugRecord({
    required this.drugId,
    required this.name,
    this.zhName,
    this.aliases = const [],
    this.tags = const [],
    this.category,
    this.ddiClass,
    this.ddiClassConfirmedNone = false,
    this.secondaryDdiClasses = const [],
    this.aliasOf,
    this.pdMode,
    this.journalGroup,
    this.generalGroup,
    required this.modelType,
    required this.groupId,
    required this.doseUnit,
    required this.routes,
    required this.displayUnit,
    required this.molecularWeight,
    required this.depotModel,
    this.isParent = false,
    this.allometricWeight = false,
    this.trackedOnly = false,
    this.estimatedPk = false,
    this.estimatedPkParameters = const {},
    this.vdBasis,
    this.routeVdBasis = const {},
    this.halfLifeApparent = false,
    this.routeHalfLifeApparent = const {},
    required this.parameters,
    this.routeParams,
    this.durationPhases,
    this.dosageTiers,
    this.routeDosageTiers,
    this.tiersNotApplicable,
    this.tiersStatus,
    this.activeMetabolite,
    this.ddiWashoutH,
    this.vdScalingMode,
    this.logP,
    this.releaseProfile,
    this.mealLagScale,
    this.saturableKinetics,
    this.cypRoles = const [],
    this.toleranceModel,
    this.sleepPharmacology,
    required this.source,
  });

  final String drugId;
  final String name;
  final String? zhName;
  final List<String> aliases;
  final List<String> tags;
  final String? category;
  final String? ddiClass;

  /// True when `ddi_class_status == "none_confirmed"` (§30.6): prevents
  /// [classifyDrugDdiGroup] from falling back to [category] or [source].
  final bool ddiClassConfirmedNone;

  /// Effective molar mass per mole of active dissociated species (`g/mol`),
  /// accounting for `parameters['molar_stoichiometry']` (e.g. `2.0` for
  /// `Li2CO3 -> 2 Li+`, giving `73.89 / 2 = 36.945 g/mol-Li+`).
  double get effectiveMolarWeight {
    if (molecularWeight <= 0) return 0.0;
    final stoich = parameters['molar_stoichiometry'];
    if (stoich != null && stoich.isFinite && stoich > 0) {
      return molecularWeight / stoich;
    }
    return molecularWeight;
  }

  /// Additional DDI class ids (`secondary_ddi_classes`) evaluated alongside
  /// the primary [ddiClass], e.g. an antiretroviral whose primary class is
  /// its therapeutic group but which also induces CYP enzymes. Deduplicated,
  /// order-preserving, and never containing [ddiClass] itself.
  final List<String> secondaryDdiClasses;

  /// Canonical drug id this entry duplicates (`alias_of`), e.g. a brand-name
  /// entry pointing at the generic. The entry is retained in the dataset so
  /// historical dose records keep resolving; lookups follow the chain via
  /// [resolveAlias]. Null for canonical entries.
  final String? aliasOf;
  final PdMode? pdMode;
  final JournalGroup? journalGroup;
  final String? generalGroup;
  final ModelType modelType;
  final String groupId;
  final String doseUnit;
  final List<RouteInfo> routes;
  final String displayUnit;
  final double molecularWeight;
  final bool depotModel;

  /// Explicit marker identifying the active parent moiety inside a shared
  /// [groupId] (e.g., base Estradiol vs estradiol esters, elemental Lithium vs
  /// Lithium Carbonate), eliminating map-order dependence in molar scaling.
  final bool isParent;
  final bool allometricWeight;
  final bool trackedOnly;

  /// True when any PK parameter is estimated rather than measured:
  /// either the legacy blanket `estimated_pk: true`, or a non-empty
  /// per-parameter declaration (see [estimatedPkParameters]).
  final bool estimatedPk;

  /// Per-parameter estimated flags (`estimated_pk: {"half_life": true}`,
  /// `estimated_pk: ["half_life"]`, or top-level `estimated_parameters`).
  /// The legacy blanket form is represented by the single entry `'*'`,
  /// meaning every parameter is estimated. Empty when nothing is
  /// declared estimated.
  final Set<String> estimatedPkParameters;

  /// Basis of `parameters['volume_of_distribution']` (see [VdBasis]);
  /// null when the dataset states none (legacy behaviour).
  final VdBasis? vdBasis;

  /// Per-route `vd_basis` overrides from `route_params.<route>.vd_basis`
  /// (route keys lowercased). Only routes that explicitly carry the
  /// field appear here.
  final Map<String, VdBasis> routeVdBasis;

  /// Whether PK parameter [name] is declared estimated (blanket `'*'`
  /// covers every parameter).
  bool isPkParameterEstimated(String name) =>
      estimatedPkParameters.contains('*') ||
      estimatedPkParameters.contains(name);

  /// The [VdBasis] in effect for [route] (explicit per-route value wins,
  /// else the drug-level [vdBasis]).
  VdBasis? vdBasisForRoute(String? route) {
    final r = (route ?? '').trim().toLowerCase();
    if (r.isNotEmpty) {
      final explicit = routeVdBasis[r];
      if (explicit != null) return explicit;
    }
    return vdBasis;
  }

  /// True (F-free) volume of distribution in L/kg for [route], restoring
  /// `Vd = (Vd/F) * F_study` when the stated value is apparent
  /// ([VdBasis.vdOverF]); every other basis (and no basis) returns the
  /// stated value unchanged. `F_study` is the drug-level
  /// `bioavailability` parameter (the route the apparent value was
  /// measured on), *not* the dosing route's F, so the kernel's own
  /// `F_route` factor is never double-counted. Returns null when no
  /// positive stated Vd exists.
  double? effectiveVdPerKg({String? route}) {
    final stated =
        parameters['volume_of_distribution'] ?? parameters['vd_per_kg'];
    if (stated == null || !stated.isFinite || stated <= 0) return null;
    if (vdBasisForRoute(route) != VdBasis.vdOverF) return stated;
    final rawF = parameters['bioavailability'];
    final fStudy = (rawF != null && rawF.isFinite && rawF > 0)
        ? rawF.clamp(0.0, 1.0)
        : 1.0;
    return stated * fStudy;
  }

  /// True when `parameters.half_life` is an *apparent* (flip-flop /
  /// release-limited) terminal half-life — e.g. a long-acting depot
  /// antipsychotic whose terminal slope reflects slow release from the
  /// injection site, not systemic elimination. The value may drive the
  /// depot/release curve and persistence windows, but must never be treated
  /// as systemic `ke = ln2 / half_life` for clearance (CL) calibration:
  /// MAP clearance scaling and allometric ke scaling skip it (see
  /// `SimulationOutput.halfLifeApparent`).
  final bool halfLifeApparent;

  /// Per-route apparent flags from `route_params.<route>.half_life_apparent`
  /// (route keys lowercased), e.g. fentanyl transdermal or progesterone
  /// rectal. Only routes that explicitly carry the flag appear here.
  final Map<String, bool> routeHalfLifeApparent;
  final Map<String, double> parameters;
  final Map<String, Map<String, double>>? routeParams;
  final Map<String, DurationPhase>? durationPhases;
  final DosageTiers? dosageTiers;
  final Map<String, DosageTiers>? routeDosageTiers;

  /// Dataset `tiers_not_applicable` reason key (open vocabulary, preserved
  /// verbatim) declaring that dosage tiers do not apply to this entry,
  /// e.g. `inhaled_mac`, `topical_local`, `metabolite_no_dosing`.
  final String? tiersNotApplicable;

  /// Dataset `tiers_status` value preserved verbatim; the known value
  /// `no_verifiable_data` declares that no verifiable tier data exists.
  final String? tiersStatus;

  final ActiveMetaboliteSpec? activeMetabolite;

  /// Why this entry has no dosage tiers, or null when tiers apply (or the
  /// dataset simply states none). Explicit [dosageTiers] /
  /// [routeDosageTiers] always win: when either is present this is null,
  /// so a stale marker can never hide real tier data.
  String? get tiersUnavailableReason {
    if (dosageTiers != null ||
        (routeDosageTiers != null && routeDosageTiers!.isNotEmpty)) {
      return null;
    }
    final na = tiersNotApplicable?.trim();
    if (na != null && na.isNotEmpty) return na;
    if (tiersStatus?.trim() == 'no_verifiable_data') {
      return 'no_verifiable_data';
    }
    return null;
  }

  /// Optional explicit pharmacological DDI washout window in hours (§30.10),
  /// e.g. 336 h (14 d) for irreversible MAOIs or multi-week washout for
  /// fluoxetine/norfluoxetine.
  final double? ddiWashoutH;

  /// Optional explicit body-composition Vd scaling strategy (§30.12).
  final BodyCompositionScalingMode? vdScalingMode;

  /// Optional octanol-water partition coefficient (`logP`) metadata used to
  /// derive adipose tissue partitioning when body composition is active (§30.12).
  final double? logP;

  /// Optional multi-phase oral formulation release schedule (§30.15).
  final ReleaseProfile? releaseProfile;

  /// Optional gastric-emptying meal-lag scale factor (`[0, 5]`, default `1.0`,
  /// §30.15).
  final double? mealLagScale;

  /// Optional general Michaelis-Menten saturable elimination or prodrug
  /// bioactivation specification (§30.16).
  final SaturableKineticsSpec? saturableKinetics;

  /// Optional metabolic enzyme & transporter roles (§30.17).
  final List<CypRoleSpec> cypRoles;

  /// Optional 3-timescale log-shift tolerance overrides & modulation edges (§30.18).
  final ToleranceModelSpec? toleranceModel;

  /// Optional sleep-horizon, wearable HR coupling, and IIV overrides (§30.18).
  final SleepPharmacologySpec? sleepPharmacology;

  double get effectiveMealLagScale {
    final top = mealLagScale;
    if (top != null && top.isFinite && top >= 0) return top;
    final nested = parameters['meal_lag_scale'];
    if (nested != null && nested.isFinite && nested >= 0) return nested;
    return 1.0;
  }

  final DrugSource source;

  /// Whether the half-life in effect for [route] is apparent.
  ///
  /// An explicit per-route flag wins. A route that overrides `half_life`
  /// without the flag states its own (systemic) value and does not inherit
  /// the drug-level flag; a route with no `half_life` override inherits
  /// [halfLifeApparent] because it uses the drug-level value.
  bool isHalfLifeApparentForRoute(String? route) {
    final r = (route ?? '').trim().toLowerCase();
    if (r.isNotEmpty) {
      final explicit = routeHalfLifeApparent[r];
      if (explicit != null) return explicit;
      if (routeParams?[r]?.containsKey('half_life') ?? false) return false;
    }
    return halfLifeApparent;
  }

  /// True when any stated half-life (drug-level or per-route) is apparent.
  bool get hasApparentHalfLife =>
      halfLifeApparent || routeHalfLifeApparent.values.any((v) => v);

  static DrugSource inferSource(String id) {
    if (id.startsWith('hrt_')) return DrugSource.hrt;
    if (id.startsWith('journal_')) return DrugSource.journal;
    return DrugSource.custom;
  }

  /// Parses a raw drug JSON map into a validated [DrugRecord].
  ///
  /// When [strict] is `true` (the default), malformed or incomplete records
  /// fail loudly with a [FormatException] rather than silently coercing unknown
  /// `model_type`, empty `drug_id`/`name`, missing `routes`, or invalid PK
  /// parameters into misleading simulations.
  factory DrugRecord.fromRawJson(
    Map<String, dynamic> raw, {
    bool strict = true,
  }) {
    final drugId = raw['drug_id']?.toString().trim() ?? '';
    if (strict && drugId.isEmpty) {
      throw const FormatException(
        'DrugRecord missing required non-empty "drug_id"',
      );
    }

    final name = raw['name']?.toString().trim() ?? '';
    if (strict && name.isEmpty) {
      throw FormatException(
        'DrugRecord("$drugId") missing required non-empty "name"',
      );
    }

    final rawModelType = raw['model_type']?.toString().trim();
    final parsedModelType = ModelType.tryFromId(rawModelType);
    if (strict && parsedModelType == null) {
      throw FormatException(
        'DrugRecord("$drugId") has missing or unknown "model_type": "$rawModelType"',
      );
    }
    final modelType = parsedModelType ?? ModelType.oneCompartment;

    final doseUnit = raw['dose_unit']?.toString().trim().isNotEmpty == true
        ? raw['dose_unit'].toString().trim()
        : 'mg';
    final rawRoutes = raw['routes'];
    if (strict && (rawRoutes is! List || rawRoutes.isEmpty)) {
      throw FormatException(
        'DrugRecord("$drugId") missing required non-empty "routes"',
      );
    }
    final routes = (rawRoutes is List && rawRoutes.isNotEmpty)
        ? rawRoutes.map((r) {
            if (r is! Map) {
              throw FormatException(
                'DrugRecord("$drugId") contains non-map entry in "routes"',
              );
            }
            return RouteInfo.fromJson(
              Map<String, dynamic>.from(r),
              strict: strict,
            );
          }).toList()
        : [RouteInfo(route: 'oral', unit: doseUnit)];

    var halfLifeApparent = false;
    final rawParams = raw['parameters'];
    if (rawParams is Map && rawParams.containsKey('half_life_apparent')) {
      final flag = rawParams['half_life_apparent'];
      if (flag is bool) {
        halfLifeApparent = flag;
      } else if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") parameters "half_life_apparent" must be a bool (got $flag)',
        );
      }
    }
    final params = <String, double>{};
    if (rawParams is Map) {
      rawParams.forEach((k, v) {
        if (v is num) {
          final d = v.toDouble();
          if (strict && !d.isFinite) {
            throw FormatException(
              'DrugRecord("$drugId") parameter "$k" is non-finite ($v)',
            );
          }
          params[k.toString()] = d;
        }
      });
    }

    final trackedOnly =
        raw['tracked_only'] == true || modelType == ModelType.trackedOnly;
    if (strict && !trackedOnly) {
      if (params.isEmpty) {
        throw FormatException(
          'DrugRecord("$drugId") missing required "parameters" for model "${modelType.id}"',
        );
      }
      final vd = params['volume_of_distribution'];
      if (vd != null && vd <= 0) {
        throw FormatException(
          'DrugRecord("$drugId") has non-positive volume_of_distribution: $vd',
        );
      }
      final bio = params['bioavailability'];
      if (bio != null && (bio <= 0 || bio > 1.0)) {
        throw FormatException(
          'DrugRecord("$drugId") has out-of-range bioavailability: $bio',
        );
      }
      final ka = params['ka'];
      if (ka != null && ka <= 0) {
        throw FormatException('DrugRecord("$drugId") has non-positive ka: $ka');
      }
      final hl = params['half_life'];
      if (hl != null && modelType != ModelType.multiCompartment && hl <= 0) {
        throw FormatException(
          'DrugRecord("$drugId") has non-positive half_life: $hl',
        );
      }
    }

    Map<String, Map<String, double>>? routeParams;
    final routeHalfLifeApparent = <String, bool>{};
    final routeVdBasis = <String, VdBasis>{};
    if (raw['route_params'] is Map) {
      routeParams = {};
      (raw['route_params'] as Map).forEach((k, v) {
        if (v is Map) {
          if (v.containsKey('half_life_apparent')) {
            final flag = v['half_life_apparent'];
            if (flag is bool) {
              routeHalfLifeApparent[k.toString().toLowerCase()] = flag;
            } else if (strict) {
              throw FormatException(
                'DrugRecord("$drugId") route_params["$k"] "half_life_apparent" must be a bool (got $flag)',
              );
            }
          }
          if (v.containsKey('vd_basis') && v['vd_basis'] != null) {
            final rawRouteBasis = v['vd_basis'].toString();
            final parsedBasis = VdBasis.tryFromId(rawRouteBasis);
            if (parsedBasis != null) {
              routeVdBasis[k.toString().toLowerCase()] = parsedBasis;
            } else if (strict && !VdBasis.isExplicitUnknown(rawRouteBasis)) {
              throw FormatException(
                'DrugRecord("$drugId") route_params["$k"] has unknown vd_basis: "$rawRouteBasis"',
              );
            }
          }
          final inner = <String, double>{};
          v.forEach((ik, iv) {
            if (iv is num) {
              final d = iv.toDouble();
              if (strict && !d.isFinite) {
                throw FormatException(
                  'DrugRecord("$drugId") route_params["$k"]["$ik"] is non-finite ($iv)',
                );
              }
              inner[ik.toString()] = d;
            }
          });
          routeParams![k.toString().toLowerCase()] = inner;
        }
      });
    }

    Map<String, DurationPhase>? durationPhases;
    if (raw['duration_phases'] is Map) {
      durationPhases = {};
      (raw['duration_phases'] as Map).forEach((k, v) {
        if (v is Map) {
          durationPhases![k.toString()] = DurationPhase.fromJson(
            Map<String, dynamic>.from(v),
          );
        }
      });
    }

    DosageTiers? dosageTiers;
    Map<String, DosageTiers>? routeDosageTiers;
    if (raw['dosage_tiers'] is Map) {
      final dtMap = Map<String, dynamic>.from(raw['dosage_tiers'] as Map);
      final outerScope = dtMap['scope'] == 'daily' ? 'daily' : 'single';
      dosageTiers = DosageTiers.tryFromJson(
        dtMap,
        fallbackUnit: doseUnit,
        fallbackScope: outerScope,
      );
      if (dtMap['routes'] is Map) {
        final parsedRoutes = <String, DosageTiers>{};
        (dtMap['routes'] as Map).forEach((rk, rv) {
          if (rv is Map) {
            final rt = DosageTiers.tryFromJson(
              Map<String, dynamic>.from(rv),
              fallbackUnit: dosageTiers?.unit ?? doseUnit,
              fallbackScope: dosageTiers?.scope ?? outerScope,
            );
            if (rt != null) {
              parsedRoutes[rk.toString().trim().toLowerCase()] = rt;
            }
          }
        });
        if (parsedRoutes.isNotEmpty) {
          routeDosageTiers = parsedRoutes;
        }
      }
    }

    // tiers_not_applicable / tiers_status: top-level dataset fields, with a
    // nested-in-dosage_tiers fallback. Open-vocabulary strings preserved
    // verbatim; a bare `true` means "not applicable, reason unstated".
    String? parseTiersMarker(String key) {
      dynamic rawValue = raw[key];
      if (rawValue == null && raw['dosage_tiers'] is Map) {
        rawValue = (raw['dosage_tiers'] as Map)[key];
      }
      if (rawValue == null) return null;
      if (rawValue == true) {
        return key == 'tiers_not_applicable' ? 'not_applicable' : null;
      }
      final text = rawValue.toString().trim();
      if (text.isEmpty) return null;
      if (rawValue is! String && strict) {
        throw FormatException(
          'DrugRecord("$drugId") has non-string $key: $rawValue',
        );
      }
      return text;
    }

    final tiersNotApplicable = parseTiersMarker('tiers_not_applicable');
    final tiersStatus = parseTiersMarker('tiers_status');

    double? ddiWashoutH;
    if (raw.containsKey('ddi_washout_h') && raw['ddi_washout_h'] != null) {
      final rawWashout = raw['ddi_washout_h'];
      if (rawWashout is num) {
        final v = rawWashout.toDouble();
        if (v.isFinite && v > 0) {
          ddiWashoutH = v;
        } else if (strict) {
          throw FormatException(
            'DrugRecord("$drugId") has invalid ddi_washout_h: $rawWashout',
          );
        }
      } else if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") has non-numeric ddi_washout_h: $rawWashout',
        );
      }
    }

    BodyCompositionScalingMode? vdScalingMode;
    if (raw.containsKey('vd_scaling_mode') && raw['vd_scaling_mode'] != null) {
      final rawMode = raw['vd_scaling_mode'].toString().trim();
      final parsedMode = BodyCompositionScalingMode.tryFromId(rawMode);
      if (parsedMode != null) {
        vdScalingMode = parsedMode;
      } else if (strict && rawMode.isNotEmpty) {
        throw FormatException(
          'DrugRecord("$drugId") has unknown vd_scaling_mode: "$rawMode"',
        );
      }
    }

    double? logP;
    if (raw.containsKey('log_p') && raw['log_p'] != null) {
      final rawLogP = raw['log_p'];
      if (rawLogP is num) {
        final v = rawLogP.toDouble();
        if (v.isFinite && v >= -6.0 && v <= 12.0) {
          logP = v;
        } else if (strict) {
          throw FormatException(
            'DrugRecord("$drugId") has out-of-range log_p: $rawLogP',
          );
        }
      } else if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") has non-numeric log_p: $rawLogP',
        );
      }
    }

    // vd_basis: top-level field, with a parameters-nested fallback
    // (`parameters: {"vd_basis": "vd_over_f", ...}`).
    VdBasis? vdBasis;
    final rawVdBasis =
        raw['vd_basis'] ??
        (rawParams is Map ? rawParams['vd_basis'] : null);
    if (rawVdBasis != null) {
      final rawBasisStr = rawVdBasis.toString();
      vdBasis = VdBasis.tryFromId(rawBasisStr);
      if (vdBasis == null &&
          strict &&
          !VdBasis.isExplicitUnknown(rawBasisStr)) {
        throw FormatException(
          'DrugRecord("$drugId") has unknown vd_basis: "$rawVdBasis"',
        );
      }
    }

    // estimated_pk / estimated_params (§30.13): legacy blanket bool, or
    // per-parameter declaration as map/list.
    final estimatedPkParameters = <String>{};
    void collectEstimated(dynamic value, String field) {
      if (value == null || value == false) return;
      if (value == true) {
        estimatedPkParameters.add('*');
        return;
      }
      if (value is List) {
        for (final entry in value) {
          if (entry is String && entry.trim().isNotEmpty) {
            estimatedPkParameters.add(entry.trim());
          } else if (strict) {
            throw FormatException(
              'DrugRecord("$drugId") "$field" entries must be non-empty strings',
            );
          }
        }
        return;
      }
      if (value is Map) {
        value.forEach((k, v) {
          final key = k.toString().trim();
          if (key == 'parameters' || key == 'estimated_parameters') {
            collectEstimated(v, field);
          } else if (v == true && key.isNotEmpty) {
            estimatedPkParameters.add(key);
          } else if (v == false || v == null) {
            // Explicitly measured/unestimated parameter.
          } else if (v is String) {
            final sv = v.trim().toLowerCase();
            if (sv.isEmpty ||
                sv == 'measured' ||
                sv == 'sourced' ||
                sv == 'false' ||
                sv == 'no' ||
                sv == 'none') {
              // Explicitly measured/sourced marker (§30.13).
            } else if (key.isNotEmpty) {
              estimatedPkParameters.add(key);
            }
          } else if (v is Map &&
              (v['estimated'] is bool || v['estimated'] == null)) {
            if (v['estimated'] == true && key.isNotEmpty) {
              estimatedPkParameters.add(key);
            }
          } else if (strict) {
            throw FormatException(
              'DrugRecord("$drugId") "$field"["$key"] must be a bool, string marker, or {estimated: bool}',
            );
          }
        });
        return;
      }
      if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") "$field" must be a bool, list, or map',
        );
      }
    }

    collectEstimated(raw['estimated_pk'], 'estimated_pk');
    collectEstimated(raw['estimated_params'], 'estimated_params');
    collectEstimated(raw['estimated_parameters'], 'estimated_parameters');
    collectEstimated(
      raw['estimated_pk_parameters'],
      'estimated_pk_parameters',
    );
    // When specific per-parameter estimates exist alongside a legacy
    // `estimated_pk: true` flag, keep the granular parameter names instead of
    // masking sourced parameters with '*' (§30.13).
    if (estimatedPkParameters.length > 1 &&
        estimatedPkParameters.contains('*') &&
        (raw['estimated_params'] is Map ||
            raw['estimated_parameters'] is Map ||
            raw['estimated_pk_parameters'] is Map)) {
      estimatedPkParameters.remove('*');
    }

    final rawDdiClass = raw['ddi_class']?.toString().trim();
    final primaryDdiClass =
        (rawDdiClass != null && rawDdiClass.isNotEmpty) ? rawDdiClass : null;
    var ddiClassConfirmedNone = false;
    if (raw.containsKey('ddi_class_status') &&
        raw['ddi_class_status'] != null) {
      final rawStatus = raw['ddi_class_status'];
      if (rawStatus == 'none_confirmed') {
        if (primaryDdiClass != null) {
          if (strict) {
            throw FormatException(
              'DrugRecord("$drugId") cannot set both ddi_class="$primaryDdiClass" and ddi_class_status="none_confirmed"',
            );
          }
        } else {
          ddiClassConfirmedNone = true;
        }
      } else if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") has unknown ddi_class_status: "$rawStatus"',
        );
      }
    }

    final secondaryDdiClasses = <String>[];
    final rawSecondary = raw['secondary_ddi_classes'];
    if (rawSecondary != null) {
      if (rawSecondary is! List) {
        if (strict) {
          throw FormatException(
            'DrugRecord("$drugId") "secondary_ddi_classes" must be a list of class ids',
          );
        }
      } else {
        for (final entry in rawSecondary) {
          if (entry is! String || entry.trim().isEmpty) {
            if (strict) {
              throw FormatException(
                'DrugRecord("$drugId") "secondary_ddi_classes" entries must be non-empty strings',
              );
            }
            continue;
          }
          final cls = entry.trim();
          if (cls != primaryDdiClass && !secondaryDdiClasses.contains(cls)) {
            secondaryDdiClasses.add(cls);
          }
        }
      }
    }

    String? aliasOf;
    final rawAliasOf = raw['alias_of'];
    if (rawAliasOf != null) {
      if (rawAliasOf is String && rawAliasOf.trim().isNotEmpty) {
        aliasOf = rawAliasOf.trim();
        if (strict && aliasOf == drugId) {
          throw FormatException(
            'DrugRecord("$drugId") "alias_of" must not point at itself',
          );
        }
        if (aliasOf == drugId) aliasOf = null;
      } else if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") "alias_of" must be a non-empty string',
        );
      }
    }

    double? mealLagScale;
    if (raw.containsKey('meal_lag_scale') && raw['meal_lag_scale'] != null) {
      final rawMealScale = raw['meal_lag_scale'];
      if (rawMealScale is num &&
          rawMealScale.toDouble().isFinite &&
          rawMealScale.toDouble() >= 0.0 &&
          rawMealScale.toDouble() <= 5.0) {
        mealLagScale = rawMealScale.toDouble();
      } else if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") has invalid meal_lag_scale: $rawMealScale',
        );
      }
    } else if (params.containsKey('meal_lag_scale')) {
      final v = params['meal_lag_scale']!;
      if (v >= 0.0 && v <= 5.0) {
        mealLagScale = v;
      } else if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") parameters.meal_lag_scale out of [0, 5]: $v',
        );
      }
    }

    return DrugRecord(
      drugId: drugId,
      name: name,
      zhName: raw['zh_name']?.toString(),
      aliases:
          (raw['aliases'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      tags:
          (raw['tags'] as List<dynamic>?)?.map((e) => e.toString()).toList() ??
          const [],
      category: raw['category']?.toString(),
      ddiClass: primaryDdiClass,
      ddiClassConfirmedNone: ddiClassConfirmedNone,
      secondaryDdiClasses: List.unmodifiable(secondaryDdiClasses),
      aliasOf: aliasOf,
      pdMode: PdMode.fromId(raw['pd_mode']?.toString()),
      journalGroup: JournalGroup.fromId(raw['journal_group']?.toString()),
      generalGroup:
          raw['general_group']?.toString() ??
          (drugId.startsWith('hrt_') ? 'hrt' : null),
      modelType: modelType,
      groupId: raw['group_id']?.toString() ?? '',
      doseUnit: doseUnit,
      routes: routes,
      displayUnit: raw['display_unit']?.toString() ?? '',
      molecularWeight: (raw['molecular_weight'] as num?)?.toDouble() ?? 0.0,
      depotModel: raw['depot_model'] == true,
      isParent: raw['is_parent'] == true,
      allometricWeight: raw['allometric_weight'] == true,
      trackedOnly: trackedOnly,
      estimatedPk: estimatedPkParameters.isNotEmpty,
      estimatedPkParameters: Set.unmodifiable(estimatedPkParameters),
      vdBasis: vdBasis,
      routeVdBasis: Map.unmodifiable(routeVdBasis),
      halfLifeApparent: halfLifeApparent,
      routeHalfLifeApparent: Map.unmodifiable(routeHalfLifeApparent),
      parameters: params,
      routeParams: routeParams,
      durationPhases: durationPhases,
      dosageTiers: dosageTiers,
      routeDosageTiers: routeDosageTiers,
      tiersNotApplicable: tiersNotApplicable,
      tiersStatus: tiersStatus,
      activeMetabolite: ActiveMetaboliteSpec.parse(
        raw['active_metabolite'],
        drugId: drugId,
        strict: strict,
      ),
      ddiWashoutH: ddiWashoutH,
      vdScalingMode: vdScalingMode,
      logP: logP,
      releaseProfile: ReleaseProfile.parse(
        raw['release_profile'],
        drugId: drugId,
        strict: strict,
      ),
      mealLagScale: mealLagScale,
      saturableKinetics: SaturableKineticsSpec.parse(
        raw['saturable_kinetics'],
        drugId: drugId,
        strict: strict,
      ),
      cypRoles: CypRoleSpec.parseList(
        raw['cyp_roles'],
        drugId: drugId,
        strict: strict,
      ),
      toleranceModel: ToleranceModelSpec.parse(
        raw['tolerance_model'],
        drugId: drugId,
        strict: strict,
      ),
      sleepPharmacology: SleepPharmacologySpec.parse(
        raw['sleep_pharmacology'],
        drugId: drugId,
        strict: strict,
      ),
      source:
          (raw['source'] == 'general' ||
              raw['source'] == 'hrt' ||
              raw['general_group'] != null)
          ? DrugSource.hrt
          : inferSource(drugId),
    );
  }

  Map<String, dynamic> toRawJson() => {
    'drug_id': drugId,
    'name': name,
    if (zhName != null && zhName!.isNotEmpty) 'zh_name': zhName,
    if (aliases.isNotEmpty) 'aliases': aliases,
    if (tags.isNotEmpty) 'tags': tags,
    if (category != null) 'category': category,
    if (ddiClass != null && ddiClass!.isNotEmpty) 'ddi_class': ddiClass,
    if (ddiClassConfirmedNone && (ddiClass == null || ddiClass!.isEmpty))
      'ddi_class_status': 'none_confirmed',
    if (secondaryDdiClasses.isNotEmpty)
      'secondary_ddi_classes': secondaryDdiClasses,
    if (aliasOf != null && aliasOf!.isNotEmpty) 'alias_of': aliasOf,
    if (pdMode != null) 'pd_mode': pdMode!.id,
    if (journalGroup != null) 'journal_group': journalGroup!.id,
    if (generalGroup != null) 'general_group': generalGroup,
    'model_type': modelType.id,
    'group_id': groupId,
    'dose_unit': doseUnit,
    'routes': routes.map((r) => r.toJson()).toList(),
    'display_unit': displayUnit,
    'molecular_weight': molecularWeight,
    'depot_model': depotModel,
    if (isParent) 'is_parent': true,
    if (allometricWeight) 'allometric_weight': true,
    if (trackedOnly) 'tracked_only': true,
    if (estimatedPkParameters.contains('*'))
      'estimated_pk': true
    else if (estimatedPkParameters.isNotEmpty)
      'estimated_pk': {
        for (final name in estimatedPkParameters) name: true,
      },
    if (vdBasis != null) 'vd_basis': vdBasis!.id,
    'parameters': {
      ...parameters,
      if (halfLifeApparent) 'half_life_apparent': true,
    },
    if (routeParams != null ||
        routeHalfLifeApparent.isNotEmpty ||
        routeVdBasis.isNotEmpty)
      'route_params': {
        for (final entry in (routeParams ?? const {}).entries)
          entry.key: {
            ...entry.value,
            if (routeHalfLifeApparent[entry.key] == true)
              'half_life_apparent': true,
            if (routeHalfLifeApparent[entry.key] == false)
              'half_life_apparent': false,
            if (routeVdBasis[entry.key] != null)
              'vd_basis': routeVdBasis[entry.key]!.id,
          },
        for (final entry in routeHalfLifeApparent.entries)
          if (!(routeParams?.containsKey(entry.key) ?? false))
            entry.key: {
              'half_life_apparent': entry.value,
              if (routeVdBasis[entry.key] != null)
                'vd_basis': routeVdBasis[entry.key]!.id,
            },
        for (final entry in routeVdBasis.entries)
          if (!(routeParams?.containsKey(entry.key) ?? false) &&
              !routeHalfLifeApparent.containsKey(entry.key))
            entry.key: {'vd_basis': entry.value.id},
      },
    if (durationPhases != null)
      'duration_phases': durationPhases!.map((k, v) => MapEntry(k, v.toJson())),
    if (dosageTiers != null || routeDosageTiers != null)
      'dosage_tiers': {
        if (dosageTiers != null) ...dosageTiers!.toJson(),
        if (routeDosageTiers != null && routeDosageTiers!.isNotEmpty)
          'routes': routeDosageTiers!.map((k, v) => MapEntry(k, v.toJson())),
      },
    if (tiersNotApplicable != null && tiersNotApplicable!.isNotEmpty)
      'tiers_not_applicable': tiersNotApplicable,
    if (tiersStatus != null && tiersStatus!.isNotEmpty)
      'tiers_status': tiersStatus,
    if (activeMetabolite != null)
      'active_metabolite': activeMetabolite!.toJson(),
    if (ddiWashoutH != null && ddiWashoutH! > 0) 'ddi_washout_h': ddiWashoutH,
    if (vdScalingMode != null) 'vd_scaling_mode': vdScalingMode!.id,
    if (logP != null && logP!.isFinite) 'log_p': logP,
    if (releaseProfile != null) 'release_profile': releaseProfile!.toJson(),
    if (mealLagScale != null && mealLagScale!.isFinite)
      'meal_lag_scale': mealLagScale,
    if (saturableKinetics != null)
      'saturable_kinetics': saturableKinetics!.toJson(),
    if (cypRoles.isNotEmpty)
      'cyp_roles': [for (final r in cypRoles) r.toJson()],
    if (toleranceModel != null) 'tolerance_model': toleranceModel!.toJson(),
    if (sleepPharmacology != null)
      'sleep_pharmacology': sleepPharmacology!.toJson(),
  };
}

/// Follows the `alias_of` chain starting at [drugId] and returns the
/// canonical drug id.
///
/// Cycle-safe: a visited set stops the walk before revisiting an id, and a
/// hop whose target is absent from [drugsById] is not taken, so the result
/// always names an entry that exists whenever [drugId] itself does (the
/// last resolvable entry on a broken/cyclic chain). Unknown ids are
/// returned unchanged.
String resolveAliasId(String drugId, Map<String, DrugRecord> drugsById) {
  var current = drugId;
  final visited = <String>{current};
  while (true) {
    final target = drugsById[current]?.aliasOf;
    if (target == null || target.isEmpty) return current;
    if (!drugsById.containsKey(target)) return current;
    if (!visited.add(target)) return current;
    current = target;
  }
}

/// Alias-following lookup: returns the canonical [DrugRecord] for [drugId]
/// (see [resolveAliasId]), or null when [drugId] is not in [drugsById].
DrugRecord? resolveAlias(String drugId, Map<String, DrugRecord> drugsById) =>
    drugsById[resolveAliasId(drugId, drugsById)];

class DoseRecord {
  const DoseRecord({
    required this.doseId,
    required this.drugId,
    required this.doseAmount,
    required this.timestamp,
    required this.route,
    this.inputUnit,
    this.extras,
    this.memberId,
  });

  final String doseId;
  final String drugId;
  final double doseAmount;
  final double timestamp;
  final String route;
  final String? inputUnit;
  final DoseExtras? extras;

  /// Optional system member / alter ID for future Multiplicity/Plurality
  /// attribution. Omitted from serialized JSON when null or empty.
  final String? memberId;

  factory DoseRecord.fromJson(Map<String, dynamic> json) {
    final rawMember = json['member_id']?.toString().trim();
    return DoseRecord(
      doseId: json['dose_id']?.toString() ?? '',
      drugId: json['drug_id']?.toString() ?? '',
      doseAmount: (json['dose_amount'] as num?)?.toDouble() ?? 0.0,
      timestamp: (json['timestamp'] as num?)?.toDouble() ?? 0.0,
      route: json['route']?.toString() ?? 'oral',
      inputUnit: json['input_unit']?.toString(),
      extras: json['extras'] is Map
          ? DoseExtras.fromJson(Map<String, dynamic>.from(json['extras'] as Map))
          : null,
      memberId: (rawMember != null && rawMember.isNotEmpty) ? rawMember : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'dose_id': doseId,
    'drug_id': drugId,
    'dose_amount': doseAmount,
    'timestamp': timestamp,
    'route': route,
    if (inputUnit != null) 'input_unit': inputUnit,
    if (extras != null) 'extras': extras!.toJson(),
    if (memberId != null && memberId!.isNotEmpty) 'member_id': memberId,
  };
}

class SimulationOutput {
  const SimulationOutput({
    required this.timeH,
    required this.concentrations,
    required this.drugName,
    this.zhName,
    required this.groupId,
    required this.displayUnit,
    required this.molecularWeight,
    this.metaboliteConcentrations,
    this.effectConcentrations,
    this.activeMetaboliteName,
    this.betaTargetUnreachable = false,
    this.betaTargetNearSingular = false,
    this.halfLifeApparent = false,
  });

  final List<double> timeH;
  final List<double> concentrations;
  final String drugName;
  final String? zhName;
  final String groupId;
  final String displayUnit;
  final double molecularWeight;

  /// Diagnostic: true when any contributing two-compartment dose kernel had
  /// `k21 <= betaTarget` and degraded to one compartment at the requested
  /// terminal half-life (see `TwoCompartmentParams.betaTargetUnreachable`).
  /// Consumers should surface this as a model/data-quality warning rather
  /// than treating the curve as a true two-compartment profile.
  final bool betaTargetUnreachable;

  /// Diagnostic: true when any contributing two-compartment kernel sat
  /// in the near-singular regime `betaTarget < k21 <= betaTarget / 0.9`,
  /// where the exact derived `k10` diverges and AUC collapses. The
  /// builder clamped the derivation (see
  /// `TwoCompartmentParams.betaTargetNearSingular`), so the terminal
  /// slope is slightly slower than the stated half-life; consumers
  /// should surface this as a model/data-quality warning.
  final bool betaTargetNearSingular;

  /// Diagnostic: true when any contributing dose used an apparent
  /// (flip-flop / release-limited) half-life
  /// (`DrugRecord.isHalfLifeApparentForRoute`). Such a value describes
  /// release/persistence, not systemic elimination, so it is excluded from
  /// clearance calibration: MAP `clMultiplier` scaling and allometric ke
  /// scaling do not move it. Consumers should surface this so a fitted
  /// clearance is not read as identified from the terminal slope.
  final bool halfLifeApparent;

  /// Physical (unweighted) active metabolite plasma concentration trajectory
  /// in [displayUnit], aligned with [timeH].
  final List<double>? metaboliteConcentrations;

  /// Potency-weighted parent-equivalent concentration (`C_parent + potencyRatio * C_met`)
  /// driving PD receptor effect, tolerance, and DDI clearance-tail scanning
  /// without contaminating physical PK [concentrations] (§30.11).
  final List<double>? effectConcentrations;

  List<double> get effectiveConcentrations =>
      effectConcentrations ?? concentrations;

  /// Name of the active metabolite contributing to [metaboliteConcentrations].
  final String? activeMetaboliteName;
}

class CalibrationBand {
  const CalibrationBand({
    required this.calibrated,
    required this.ci95Low,
    required this.ci95High,
    required this.ci68Low,
    required this.ci68High,
    this.hasUncertaintyBand = true,
  });

  final List<double> calibrated;
  final List<double> ci95Low;
  final List<double> ci95High;
  final List<double> ci68Low;
  final List<double> ci68High;

  /// False for deterministic point-ratio interpolation where credible intervals
  /// are unavailable (avoiding misleading zero-width "certainty" bands).
  final bool hasUncertaintyBand;
}

class LabResult {
  const LabResult({
    required this.id,
    required this.timeH,
    required this.concValue,
    required this.unit,
    required this.groupId,
  });

  final String id;
  final double timeH;
  final double concValue;
  final String unit;
  final String groupId;

  factory LabResult.fromJson(Map<String, dynamic> json) => LabResult(
    id: json['id']?.toString() ?? '',
    timeH: (json['time_h'] as num?)?.toDouble() ?? 0.0,
    concValue: (json['conc_value'] as num?)?.toDouble() ?? 0.0,
    unit: json['unit']?.toString() ?? 'pg/mL',
    groupId: json['group_id']?.toString() ?? '',
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'time_h': timeH,
    'conc_value': concValue,
    'unit': unit,
    'group_id': groupId,
  };
}

class PlanScheduleSlot {
  const PlanScheduleSlot({
    required this.id,
    required this.weekday,
    required this.time,
    required this.doseAmount,
    this.route,
    this.doseUnit,
  });

  final String id;
  final int weekday; // 1 = Monday .. 7 = Sunday
  final String time; // 'HH:mm'
  final double doseAmount;
  final String? route; // Optional per-slot route override; falls back to Plan.route
  final String? doseUnit; // Optional per-slot unit override; falls back to Plan.doseUnit

  int get minutesFromMidnight {
    final parts = time.split(':');
    if (parts.length != 2) return 9 * 60;
    final h = (int.tryParse(parts[0]) ?? 9).clamp(0, 23);
    final m = (int.tryParse(parts[1]) ?? 0).clamp(0, 59);
    return h * 60 + m;
  }

  PlanScheduleSlot copyWith({
    String? id,
    int? weekday,
    String? time,
    double? doseAmount,
    String? route,
    String? doseUnit,
  }) => PlanScheduleSlot(
    id: id ?? this.id,
    weekday: weekday ?? this.weekday,
    time: time ?? this.time,
    doseAmount: doseAmount ?? this.doseAmount,
    route: route ?? this.route,
    doseUnit: doseUnit ?? this.doseUnit,
  );

  factory PlanScheduleSlot.fromJson(Map<String, dynamic> json) =>
      PlanScheduleSlot(
        id: json['id']?.toString() ?? '',
        weekday: ((json['weekday'] as num?)?.toInt() ?? 1).clamp(1, 7),
        time: json['time']?.toString() ?? '09:00',
        doseAmount:
            (json['doseAmount'] as num?)?.toDouble() ??
            (json['dose_amount'] as num?)?.toDouble() ??
            0.0,
        route: json['route']?.toString(),
        doseUnit:
            json['doseUnit']?.toString() ?? json['dose_unit']?.toString(),
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'weekday': weekday,
    'time': time,
    'doseAmount': doseAmount,
    if (route != null && route!.isNotEmpty) 'route': route,
    if (doseUnit != null && doseUnit!.isNotEmpty) 'doseUnit': doseUnit,
  };
}

class Plan {
  const Plan({
    required this.id,
    required this.name,
    required this.description,
    required this.createdAt,
    required this.updatedAt,
    required this.drugId,
    required this.drugName,
    required this.route,
    required this.doseUnit,
    required this.weekdays,
    required this.slots,
    this.reminderEnabled = false,
  });

  final String id;
  final String name;
  final String description;
  final String createdAt;
  final String updatedAt;
  final String drugId;
  final String drugName;
  final String route;
  final String doseUnit;
  final List<int> weekdays;
  final List<PlanScheduleSlot> slots;
  final bool reminderEnabled;

  bool get isConfigured => drugId.isNotEmpty && slots.isNotEmpty;

  String routeForSlot(PlanScheduleSlot slot) =>
      (slot.route != null && slot.route!.isNotEmpty) ? slot.route! : route;

  String doseUnitForSlot(PlanScheduleSlot slot) =>
      (slot.doseUnit != null && slot.doseUnit!.isNotEmpty)
      ? slot.doseUnit!
      : doseUnit;

  List<PlanScheduleSlot> slotsForWeekday(int weekday) {
    final list = slots.where((s) => s.weekday == weekday).toList()
      ..sort((a, b) => a.minutesFromMidnight.compareTo(b.minutesFromMidnight));
    return list;
  }

  List<double> get distinctDoseAmounts {
    final seen = <String, double>{};
    for (final s in slots) {
      if (s.doseAmount > 0) {
        seen[s.doseAmount.toStringAsFixed(6)] = s.doseAmount;
      }
    }
    return seen.values.toList();
  }

  bool get hasVaryingDoses {
    final signatures = <String>{};
    for (final s in slots) {
      final r = routeForSlot(s).toLowerCase();
      if (s.doseAmount > 0 || r == 'patchremove') {
        signatures.add('${s.doseAmount.toStringAsFixed(6)}|$r');
      }
    }
    return signatures.length > 1;
  }

  /// Finds the nearest schedule slot within the day (preferring today's weekday
  /// slots when available, otherwise matching by time-of-day across all slots).
  PlanScheduleSlot? nearestSlotForTime(DateTime now) {
    if (slots.isEmpty) return null;
    final todaySlots = slotsForWeekday(now.weekday);
    final candidates = todaySlots.isNotEmpty ? todaySlots : slots;
    final nowMinutes = now.hour * 60 + now.minute;
    PlanScheduleSlot? best;
    var bestDiff = 24 * 60 + 1;
    for (final s in candidates) {
      final rawDiff = (s.minutesFromMidnight - nowMinutes).abs();
      final circularDiff = rawDiff < (1440 - rawDiff)
          ? rawDiff
          : (1440 - rawDiff);
      if (best == null || circularDiff < bestDiff) {
        best = s;
        bestDiff = circularDiff;
      }
    }
    return best;
  }

  Plan copyWith({
    String? id,
    String? name,
    String? description,
    String? createdAt,
    String? updatedAt,
    String? drugId,
    String? drugName,
    String? route,
    String? doseUnit,
    List<int>? weekdays,
    List<PlanScheduleSlot>? slots,
    bool? reminderEnabled,
  }) => Plan(
    id: id ?? this.id,
    name: name ?? this.name,
    description: description ?? this.description,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    drugId: drugId ?? this.drugId,
    drugName: drugName ?? this.drugName,
    route: route ?? this.route,
    doseUnit: doseUnit ?? this.doseUnit,
    weekdays: weekdays ?? this.weekdays,
    slots: slots ?? this.slots,
    reminderEnabled: reminderEnabled ?? this.reminderEnabled,
  );

  factory Plan.fromJson(Map<String, dynamic> json) {
    final hasNewSchema =
        json.containsKey('drugId') || json.containsKey('slots');
    if (hasNewSchema) {
      final rawDays =
          (json['weekdays'] as List<dynamic>?)
              ?.map((e) => (e as num?)?.toInt())
              .whereType<int>()
              .where((d) => d >= 1 && d <= 7)
              .toSet()
              .toList() ??
          <int>[];
      rawDays.sort();
      final parsedSlots =
          (json['slots'] as List<dynamic>?)
              ?.whereType<Map>()
              .map(
                (s) => PlanScheduleSlot.fromJson(Map<String, dynamic>.from(s)),
              )
              .toList() ??
          const <PlanScheduleSlot>[];
      return Plan(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        description: json['description']?.toString() ?? '',
        createdAt: json['createdAt']?.toString() ?? '',
        updatedAt: json['updatedAt']?.toString() ?? '',
        drugId: json['drugId']?.toString() ?? '',
        drugName: json['drugName']?.toString() ?? '',
        route: json['route']?.toString() ?? 'oral',
        doseUnit: json['doseUnit']?.toString() ?? 'mg',
        weekdays: rawDays,
        slots: parsedSlots,
        reminderEnabled: json['reminderEnabled'] == true,
      );
    }

    // Legacy migration from old multi-dose schema (`doses` + `reminder`)
    final legacyDoses =
        (json['doses'] as List<dynamic>?)
            ?.whereType<Map>()
            .map((d) => Map<String, dynamic>.from(d))
            .toList() ??
        const <Map<String, dynamic>>[];
    final first = legacyDoses.isNotEmpty ? legacyDoses.first : null;
    final reminderMap = json['reminder'] is Map
        ? Map<String, dynamic>.from(json['reminder'] as Map)
        : null;
    final reminderEnabled = reminderMap?['enabled'] == true;
    final reminderTime = reminderMap?['time']?.toString() ?? '09:00';
    final doseAmount = (first?['dose_amount'] as num?)?.toDouble() ?? 0.0;
    final weekdays = first != null
        ? const [1, 2, 3, 4, 5, 6, 7]
        : const <int>[];
    final slots = first != null && doseAmount > 0
        ? [
            for (final wd in weekdays)
              PlanScheduleSlot(
                id: 'legacy-$wd',
                weekday: wd,
                time: reminderTime,
                doseAmount: doseAmount,
              ),
          ]
        : const <PlanScheduleSlot>[];

    return Plan(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      createdAt: json['createdAt']?.toString() ?? '',
      updatedAt: json['updatedAt']?.toString() ?? '',
      drugId: first?['drug_id']?.toString() ?? '',
      drugName: first?['drugName']?.toString() ?? '',
      route: first?['route']?.toString() ?? 'oral',
      doseUnit: first?['dose_unit']?.toString() ?? 'mg',
      weekdays: weekdays,
      slots: slots,
      reminderEnabled: reminderEnabled,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    'drugId': drugId,
    'drugName': drugName,
    'route': route,
    'doseUnit': doseUnit,
    'weekdays': weekdays,
    'slots': slots.map((s) => s.toJson()).toList(),
    'reminderEnabled': reminderEnabled,
  };
}
