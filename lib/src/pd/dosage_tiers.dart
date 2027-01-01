import '../types.dart';
import '../units.dart';

export '../types.dart' show DosageTiers;

enum DoseSeverityTier { light, common, strong, danger }

class DoseSeverityEvaluation {
  const DoseSeverityEvaluation({
    required this.tier,
    required this.dots,
    required this.dangerRatio,
    required this.color,
    required this.tiers,
    this.singleTier,
    this.dailyTier,
    this.exceedsMaxSingle = false,
    this.exceedsDangerSingle = false,
    this.exceedsMaxDaily = false,
  });

  /// Overall tier: the worse of the single-dose and daily judgements
  /// that apply (see [evaluateDoseLoad]).
  final DoseSeverityTier tier;
  final int dots;

  /// Worst applicable danger ratio: amount/danger on the tiers' own
  /// scope, single/dangerSingle, or daily/maxDaily, whichever is
  /// largest among the judgements that could be made.
  final double dangerRatio;
  final String color;
  final DosageTiers tiers;

  /// Tier from the single-dose judgement alone, or null when no single
  /// amount was supplied / no single-dose yardstick exists.
  final DoseSeverityTier? singleTier;

  /// Tier from the 24 h cumulative judgement alone, or null when no
  /// daily amount was supplied / no daily yardstick exists.
  final DoseSeverityTier? dailyTier;

  /// Single amount reached `max_single` (maximum recommended single).
  final bool exceedsMaxSingle;

  /// Single amount reached `danger_single`.
  final bool exceedsDangerSingle;

  /// 24 h cumulative amount exceeded `max_daily`.
  final bool exceedsMaxDaily;
}

const Map<DoseSeverityTier, String> kDoseTierColors = {
  DoseSeverityTier.light: '#16A34A',
  DoseSeverityTier.common: '#0284C7',
  DoseSeverityTier.strong: '#D97706',
  DoseSeverityTier.danger: '#DC2626',
};

/// Fallback tiers for records that carry no dataset `dosage_tiers`.
///
/// The dataset (ValenceDrugDataList) is the single source of truth and
/// always wins in [getDosageTiers]; every entry here mirrors the dataset
/// `dosage_tiers` for the same drug field by field (unit / light / common /
/// strong / danger / maxDaily / scope / maxSingle / dangerSingle /
/// estimated; `source` provenance stays in the dataset) so the fallback
/// can never contradict it. Synced wholesale to the dataset 2027-01-01
/// (68 diverged rows corrected, 13 rows for substances no longer in the
/// dataset removed); the client contract test
/// `curated_tiers_drift_test.dart` guards against renewed drift.
const Map<String, DosageTiers> _kCuratedDosageTiers = {
  'journal_dextromethorphan': DosageTiers(
    unit: 'mg',
    light: 30,
    common: 150,
    strong: 400,
    danger: 700,
    estimated: true,
  ),
  'journal_caffeine': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 100,
    strong: 250,
    danger: 1000,
    maxDaily: 400,
    estimated: true,
  ),
  'journal_alcohol': DosageTiers(
    unit: 'g',
    light: 14,
    common: 28,
    strong: 56,
    danger: 85,
    estimated: true,
  ),
  'journal_ketamine': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 100,
    strong: 300,
    danger: 450,
    estimated: true,
  ),
  'journal_lsd': DosageTiers(
    unit: 'µg',
    light: 15,
    common: 75,
    strong: 150,
    danger: 300,
    estimated: true,
  ),
  'journal_mdma': DosageTiers(
    unit: 'mg',
    light: 20,
    common: 80,
    strong: 120,
    danger: 150,
    estimated: true,
  ),
  'journal_mda': DosageTiers(
    unit: 'mg',
    light: 40,
    common: 60,
    strong: 100,
    danger: 145,
    estimated: true,
  ),
  'journal_amphetamine': DosageTiers(
    unit: 'mg',
    light: 5,
    common: 10,
    strong: 25,
    danger: 50,
    estimated: true,
  ),
  'journal_dexedrine': DosageTiers(
    unit: 'mg',
    light: 3.75,
    common: 10,
    strong: 16,
    danger: 30,
    estimated: true,
  ),
  'journal_vyvanse': DosageTiers(
    unit: 'mg',
    light: 20,
    common: 30,
    strong: 60,
    danger: 90,
    estimated: true,
  ),
  'journal_methamphetamine': DosageTiers(
    unit: 'mg',
    light: 5,
    common: 10,
    strong: 25,
    danger: 50,
    estimated: true,
  ),
  'journal_cocaine': DosageTiers(
    unit: 'mg',
    light: 13,
    common: 75,
    strong: 150,
    danger: 225,
    estimated: true,
  ),
  'journal_methylphenidate': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 20,
    strong: 40,
    danger: 60,
    estimated: true,
  ),
  'journal_modafinil': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 150,
    strong: 300,
    danger: 450,
    maxDaily: 400,
    scope: 'daily',
    estimated: true,
  ),
  'journal_codeine': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 100,
    strong: 150,
    danger: 200,
    estimated: true,
  ),
  'journal_morphine': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 15,
    strong: 20,
    danger: 30,
    estimated: true,
  ),
  'journal_oxycodone': DosageTiers(
    unit: 'mg',
    light: 2.5,
    common: 10,
    strong: 25,
    danger: 40,
    estimated: true,
  ),
  'journal_hydrocodone': DosageTiers(
    unit: 'mg',
    light: 5,
    common: 10,
    strong: 25,
    danger: 40,
    estimated: true,
  ),
  'journal_tramadol': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 100,
    strong: 200,
    danger: 400,
    maxDaily: 400,
    maxSingle: 100,
    dangerSingle: 400,
  ),
  'journal_methadone': DosageTiers(
    unit: 'mg',
    light: 3,
    common: 5,
    strong: 15,
    danger: 30,
    estimated: true,
  ),
  'journal_heroin': DosageTiers(
    unit: 'mg',
    light: 7.5,
    common: 20,
    strong: 35,
    danger: 50,
    estimated: true,
  ),
  'journal_alprazolam': DosageTiers(
    unit: 'mg',
    light: 0.25,
    common: 0.5,
    strong: 1.5,
    danger: 3,
    maxDaily: 4,
    scope: 'daily',
    estimated: true,
  ),
  'journal_clonazepam': DosageTiers(
    unit: 'mg',
    light: 0.25,
    common: 0.5,
    strong: 1.5,
    danger: 3,
    maxDaily: 4,
    scope: 'daily',
    estimated: true,
  ),
  'journal_diazepam': DosageTiers(
    unit: 'mg',
    light: 2.5,
    common: 10,
    strong: 20,
    danger: 40,
    maxDaily: 40,
    maxSingle: 10,
    dangerSingle: 40,
  ),
  'journal_lorazepam': DosageTiers(
    unit: 'mg',
    light: 0.5,
    common: 1,
    strong: 2.5,
    danger: 5,
    maxDaily: 6,
    scope: 'daily',
    estimated: true,
  ),
  'journal_oxazepam': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 15,
    strong: 30,
    danger: 75,
    maxDaily: 120,
    scope: 'daily',
    estimated: true,
  ),
  'journal_zolpidem': DosageTiers(
    unit: 'mg',
    light: 5,
    common: 10,
    strong: 15,
    danger: 30,
    maxDaily: 10,
    scope: 'daily',
    estimated: true,
  ),
  'journal_zopiclone': DosageTiers(
    unit: 'mg',
    light: 3.75,
    common: 7.5,
    strong: 15,
    danger: 22.5,
    maxDaily: 7.5,
    scope: 'daily',
    estimated: true,
  ),
  'journal_pregabalin': DosageTiers(
    unit: 'mg',
    light: 75,
    common: 150,
    strong: 300,
    danger: 600,
    maxDaily: 600,
    maxSingle: 300,
    dangerSingle: 600,
  ),
  'journal_ghb': DosageTiers(
    unit: 'g',
    light: 0.5,
    common: 1,
    strong: 2.5,
    danger: 4,
    estimated: true,
  ),
  'journal_gbl': DosageTiers(
    unit: 'mL',
    light: 0.3,
    common: 0.9,
    strong: 1.5,
    danger: 3,
    estimated: true,
  ),
  'journal_diphenhydramine': DosageTiers(
    unit: 'mg',
    light: 25,
    common: 50,
    strong: 150,
    danger: 300,
    maxDaily: 300,
    maxSingle: 50,
    dangerSingle: 300,
  ),
  'journal_nicotine': DosageTiers(
    unit: 'mg',
    light: 1,
    common: 2,
    strong: 4,
    danger: 8,
    estimated: true,
  ),
  'journal_cannabis': DosageTiers(
    unit: 'mg THC',
    light: 2.5,
    common: 5,
    strong: 10,
    danger: 25,
    estimated: true,
  ),
  'journal_dmt': DosageTiers(
    unit: 'mg',
    light: 4,
    common: 10,
    strong: 15,
    danger: 20,
    estimated: true,
  ),
  'journal_mescaline': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 200,
    strong: 400,
    danger: 800,
    estimated: true,
  ),
  'journal_lithium_carbonate': DosageTiers(
    unit: 'mg',
    light: 300,
    common: 900,
    strong: 1500,
    danger: 2100,
    maxDaily: 1800,
    scope: 'daily',
    estimated: true,
  ),
  'journal_lithium': DosageTiers(
    unit: 'mg',
    light: 300,
    common: 900,
    strong: 1500,
    danger: 2100,
    maxDaily: 1800,
    scope: 'daily',
    estimated: true,
  ),
  'journal_valproic_acid': DosageTiers(
    unit: 'mg',
    light: 250,
    common: 750,
    strong: 1500,
    danger: 2500,
    maxDaily: 2000,
    scope: 'daily',
    estimated: true,
  ),
  'journal_carbamazepin': DosageTiers(
    unit: 'mg',
    light: 200,
    common: 400,
    strong: 800,
    danger: 1600,
    maxDaily: 1200,
    scope: 'daily',
    estimated: true,
  ),
  'journal_oxcarbazepine': DosageTiers(
    unit: 'mg',
    light: 300,
    common: 600,
    strong: 1200,
    danger: 2400,
    maxDaily: 2400,
    maxSingle: 1200,
    dangerSingle: 2400,
  ),
  'journal_lamotrigine': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 100,
    strong: 200,
    danger: 400,
    maxDaily: 400,
    maxSingle: 200,
    dangerSingle: 400,
  ),
  'journal_topiramate': DosageTiers(
    unit: 'mg',
    light: 25,
    common: 100,
    strong: 200,
    danger: 400,
    maxDaily: 400,
    maxSingle: 200,
    dangerSingle: 400,
  ),
  'journal_gabapentin': DosageTiers(
    unit: 'mg',
    light: 300,
    common: 600,
    strong: 1200,
    danger: 3600,
    maxDaily: 3600,
    maxSingle: 1200,
    dangerSingle: 3600,
  ),
  'journal_aripiprazole': DosageTiers(
    unit: 'mg',
    light: 5,
    common: 10,
    strong: 20,
    danger: 35,
    maxDaily: 30,
    scope: 'daily',
    estimated: true,
  ),
  'journal_quetiapine': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 200,
    strong: 400,
    danger: 1200,
    maxDaily: 800,
    scope: 'daily',
    maxSingle: 800,
    dangerSingle: 1200,
    estimated: true,
  ),
  'journal_olanzapine': DosageTiers(
    unit: 'mg',
    light: 5,
    common: 10,
    strong: 20,
    danger: 30,
    maxDaily: 20,
    scope: 'daily',
    estimated: true,
  ),
  'journal_risperidone': DosageTiers(
    unit: 'mg',
    light: 1,
    common: 3,
    strong: 6,
    danger: 24,
    maxDaily: 16,
    scope: 'daily',
    maxSingle: 16,
    dangerSingle: 24,
    estimated: true,
  ),
  'journal_haloperidol': DosageTiers(
    unit: 'mg',
    light: 1,
    common: 5,
    strong: 10,
    danger: 25,
    maxDaily: 20,
    scope: 'daily',
    estimated: true,
  ),
  'journal_chlorpromazine': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 200,
    strong: 400,
    danger: 1000,
    maxDaily: 800,
    scope: 'daily',
    estimated: true,
  ),
  'journal_amisulpride': DosageTiers(
    unit: 'mg',
    light: 100,
    common: 400,
    strong: 800,
    danger: 1200,
    maxDaily: 1200,
    maxSingle: 600,
    dangerSingle: 1200,
  ),
  'journal_ziprasidone': DosageTiers(
    unit: 'mg',
    light: 40,
    common: 80,
    strong: 160,
    danger: 240,
    maxDaily: 160,
    scope: 'daily',
    estimated: true,
  ),
  'journal_bupropion': DosageTiers(
    unit: 'mg',
    light: 150,
    common: 300,
    strong: 450,
    danger: 600,
    maxDaily: 450,
    scope: 'daily',
    estimated: true,
  ),
  'journal_sertraline': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 100,
    strong: 200,
    danger: 300,
    maxDaily: 200,
    scope: 'daily',
    estimated: true,
  ),
  'journal_venlafaxine': DosageTiers(
    unit: 'mg',
    light: 37.5,
    common: 75,
    strong: 225,
    danger: 550,
    maxDaily: 375,
    scope: 'daily',
    maxSingle: 375,
    dangerSingle: 550,
    estimated: true,
  ),
  'journal_fluvoxamine': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 100,
    strong: 200,
    danger: 350,
    maxDaily: 300,
    scope: 'daily',
    estimated: true,
  ),
  'journal_trazodone': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 150,
    strong: 300,
    danger: 600,
    maxDaily: 400,
    scope: 'daily',
    estimated: true,
  ),
  'journal_citalopram': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 20,
    strong: 40,
    danger: 60,
    maxDaily: 40,
    scope: 'daily',
    estimated: true,
  ),
  'journal_escitalopram': DosageTiers(
    unit: 'mg',
    light: 5,
    common: 10,
    strong: 20,
    danger: 35,
    maxDaily: 20,
    scope: 'daily',
    estimated: true,
  ),
  'journal_fluoxetine': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 20,
    strong: 60,
    danger: 100,
    maxDaily: 80,
    scope: 'daily',
    estimated: true,
  ),
  'journal_paroxetine': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 20,
    strong: 40,
    danger: 90,
    maxDaily: 60,
    scope: 'daily',
    maxSingle: 60,
    dangerSingle: 90,
    estimated: true,
  ),
  'journal_duloxetine': DosageTiers(
    unit: 'mg',
    light: 30,
    common: 60,
    strong: 90,
    danger: 180,
    maxDaily: 120,
    scope: 'daily',
    maxSingle: 120,
    dangerSingle: 180,
    estimated: true,
  ),
  'journal_desvenlafaxine': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 100,
    strong: 200,
    danger: 600,
    maxDaily: 400,
    scope: 'daily',
    maxSingle: 400,
    dangerSingle: 600,
    estimated: true,
  ),
  'journal_mirtazapine': DosageTiers(
    unit: 'mg',
    light: 15,
    common: 30,
    strong: 45,
    danger: 75,
    maxDaily: 45,
    scope: 'daily',
    estimated: true,
  ),
  'journal_amitriptyline': DosageTiers(
    unit: 'mg',
    light: 25,
    common: 75,
    strong: 150,
    danger: 300,
    maxDaily: 150,
    scope: 'daily',
    estimated: true,
  ),
  'journal_clomipramine': DosageTiers(
    unit: 'mg',
    light: 25,
    common: 75,
    strong: 150,
    danger: 375,
    maxDaily: 250,
    scope: 'daily',
    maxSingle: 250,
    dangerSingle: 375,
    estimated: true,
  ),
  'journal_imipramine': DosageTiers(
    unit: 'mg',
    light: 25,
    common: 75,
    strong: 150,
    danger: 300,
    maxDaily: 200,
    scope: 'daily',
    estimated: true,
  ),
  'journal_nortriptyline': DosageTiers(
    unit: 'mg',
    light: 25,
    common: 75,
    strong: 150,
    danger: 200,
    maxDaily: 150,
    scope: 'daily',
    estimated: true,
  ),
  'journal_atomoxetine': DosageTiers(
    unit: 'mg',
    light: 25,
    common: 60,
    strong: 100,
    danger: 140,
    maxDaily: 100,
    scope: 'daily',
    estimated: true,
  ),
  'journal_vortioxetine': DosageTiers(
    unit: 'mg',
    light: 5,
    common: 10,
    strong: 20,
    danger: 30,
    maxDaily: 20,
    scope: 'daily',
    estimated: true,
  ),
  'journal_vilazodone': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 20,
    strong: 40,
    danger: 60,
    maxDaily: 40,
    scope: 'daily',
    estimated: true,
  ),
  'journal_buspirone': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 20,
    strong: 45,
    danger: 75,
    maxDaily: 60,
    scope: 'daily',
    estimated: true,
  ),
  'journal_hydroxyzine': DosageTiers(
    unit: 'mg',
    light: 25,
    common: 50,
    strong: 100,
    danger: 200,
    maxDaily: 100,
    scope: 'daily',
    estimated: true,
  ),
  'journal_baclofen': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 25,
    strong: 60,
    danger: 100,
    maxDaily: 80,
    scope: 'daily',
    estimated: true,
  ),
  'journal_propranolol': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 40,
    strong: 120,
    danger: 320,
    maxDaily: 320,
    maxSingle: 80,
    dangerSingle: 320,
  ),
};

const Map<String, double> _kCategoryDefaultCommonMg = {
  'Stimulant': 25,
  'Depressant': 15,
  'Opioid': 20,
  'Dissociative': 60,
  'Psychedelic': 20,
  'Empathogen': 80,
  'Cannabinoid': 15,
  'Nootropic': 100,
  'Endocrine': 2,
};

double _toPrecision3(double v) => double.parse(v.toStringAsPrecision(3));

DosageTiers? getDosageTiers(DrugRecord? drug, [String? route]) {
  if (drug == null) return null;
  final r = (route ?? '').trim().toLowerCase();

  // 1. Data-driven route-specific dosage_tiers from ValenceDrugDataList SSOT
  if (r.isNotEmpty && drug.routeDosageTiers != null) {
    final routeMatch = drug.routeDosageTiers![r];
    if (routeMatch != null) return routeMatch;
  }

  // 2. Data-driven drug-level dosage_tiers from ValenceDrugDataList SSOT
  if (drug.dosageTiers != null) {
    final dt = drug.dosageTiers!;
    final shouldScalePsychoactiveRoa =
        drug.source == DrugSource.journal &&
        drug.pdMode != PdMode.occupancy &&
        drug.routeDosageTiers == null;
    if (shouldScalePsychoactiveRoa) {
      final scale = r == 'intravenous'
          ? 0.5
          : (r == 'insufflated' ||
                r == 'rectal' ||
                r == 'smoked' ||
                r == 'vaporized')
          ? 0.75
          : 1.0;
      if (scale != 1.0) {
        return DosageTiers(
          unit: dt.unit,
          light: _toPrecision3(dt.light * scale),
          common: _toPrecision3(dt.common * scale),
          strong: _toPrecision3(dt.strong * scale),
          danger: _toPrecision3(dt.danger * scale),
          maxDaily: dt.maxDaily != null
              ? _toPrecision3(dt.maxDaily! * scale)
              : null,
          scope: dt.scope,
          maxSingle: dt.maxSingle != null
              ? _toPrecision3(dt.maxSingle! * scale)
              : null,
          dangerSingle: dt.dangerSingle != null
              ? _toPrecision3(dt.dangerSingle! * scale)
              : null,
          source: dt.source,
          estimated: dt.estimated,
        );
      }
    }
    return dt;
  }

  // 3. Explicit no-tiers marker (`tiers_not_applicable` /
  // `tiers_status: "no_verifiable_data"`): tiers do not apply or no
  // verifiable data exists — never synthesize estimated tiers or fall
  // back to the curated table. Callers render the no-tiers reason
  // ([DrugRecord.tiersUnavailableReason]) instead.
  if (drug.tiersUnavailableReason != null) return null;

  // 4. Curated fallback table (in-memory/custom records without JSON tiers)
  final curated = _kCuratedDosageTiers[drug.drugId];
  if (curated != null) {
    final scale = r == 'intravenous'
        ? 0.5
        : (r == 'insufflated' ||
              r == 'rectal' ||
              r == 'smoked' ||
              r == 'vaporized')
        ? 0.75
        : 1.0;
    if (scale == 1.0) return curated;
    return DosageTiers(
      unit: curated.unit,
      light: _toPrecision3(curated.light * scale),
      common: _toPrecision3(curated.common * scale),
      strong: _toPrecision3(curated.strong * scale),
      danger: _toPrecision3(curated.danger * scale),
      maxDaily: curated.maxDaily != null
          ? _toPrecision3(curated.maxDaily! * scale)
          : null,
      scope: curated.scope,
      maxSingle: curated.maxSingle != null
          ? _toPrecision3(curated.maxSingle! * scale)
          : null,
      dangerSingle: curated.dangerSingle != null
          ? _toPrecision3(curated.dangerSingle! * scale)
          : null,
      source: curated.source,
      estimated: curated.estimated,
    );
  }

  RouteInfo? matchedRoute;
  if (route != null) {
    final rl = route.toLowerCase();
    for (final r in drug.routes) {
      if (r.route.toLowerCase() == rl) {
        matchedRoute = r;
        break;
      }
    }
  } else if (drug.routes.isNotEmpty) {
    matchedRoute = drug.routes.first;
  }
  final unit =
      matchedRoute?.unit ?? (drug.doseUnit.isNotEmpty ? drug.doseUnit : 'mg');
  final density = drug.parameters['density_g_per_ml'] ?? 1.0;

  double commonDisplay;
  var displayUnit = unit;
  final cm = drug.parameters['common_dose_mg'];
  if (cm != null && cm > 0) {
    // Units without a mass equivalent (IU without potency, seeds, a
    // µg/h rate) cannot express a mg common dose: synthesize the tiers
    // in mg instead of throwing or silently mislabelling the amount.
    final converted = tryMgToDoseUnit(
      cm,
      unit,
      densityGPerMl: density,
      iuPotencyMgPerIu: drug.parameters['iu_potency_mg_per_iu'],
    );
    if (converted != null) {
      commonDisplay = converted;
    } else {
      commonDisplay = cm;
      displayUnit = 'mg';
    }
  } else {
    final unitLower = unit.toLowerCase().replaceAll('μ', 'µ');
    if (unitLower == 'µg' || unitLower == 'ug' || unitLower == 'mcg') {
      commonDisplay = 150;
    } else if (unitLower == 'g') {
      commonDisplay = 3;
    } else if (unitLower == 'ml') {
      commonDisplay = 1.5;
    } else {
      commonDisplay = _kCategoryDefaultCommonMg[drug.category ?? ''] ?? 30;
    }
  }

  return DosageTiers(
    unit: displayUnit,
    light: _toPrecision3(commonDisplay * 0.5),
    common: _toPrecision3(commonDisplay),
    strong: _toPrecision3(commonDisplay * 1.75),
    danger: _toPrecision3(commonDisplay * 2.5),
    estimated: true,
  );
}

DoseSeverityTier _tierForAmount(double amt, DosageTiers tiers) {
  if (amt >= tiers.danger) return DoseSeverityTier.danger;
  if (amt >= tiers.strong) return DoseSeverityTier.strong;
  if (amt >= tiers.common) return DoseSeverityTier.common;
  return DoseSeverityTier.light;
}

DoseSeverityTier _worseTier(DoseSeverityTier a, DoseSeverityTier b) =>
    a.index >= b.index ? a : b;

double _sanitizeAmount(double? amount) =>
    (amount != null && amount.isFinite && amount > 0) ? amount : 0.0;

/// Full dose-load judgement consuming every tier field the dataset
/// states, on its own scope:
///
/// - `scope: 'single'` tiers judge [singleAmount] against
///   light/common/strong/danger; [dailyAmount] (24 h cumulative) is
///   judged only against `max_daily` when stated.
/// - `scope: 'daily'` tiers judge [dailyAmount] against
///   light/common/strong/danger (and `max_daily`); [singleAmount] is
///   judged only against `max_single` / `danger_single` when stated —
///   a daily `common` is never treated as a single-dose yardstick.
/// - Either scope: reaching `danger_single` is [DoseSeverityTier.danger],
///   reaching `max_single` or exceeding `max_daily` is at least
///   [DoseSeverityTier.strong].
///
/// Amounts are in `tiers.unit`. Either amount may be omitted (null/<=0)
/// when the caller only knows one of them; the overall tier is the
/// worse of the judgements that could be made (light when none could).
DoseSeverityEvaluation evaluateDoseLoad({
  double? singleAmount,
  double? dailyAmount,
  required DosageTiers tiers,
}) {
  final single = _sanitizeAmount(singleAmount);
  final daily = _sanitizeAmount(dailyAmount);
  final isDailyScope = tiers.scope == 'daily';

  DoseSeverityTier? singleTier;
  DoseSeverityTier? dailyTier;
  var dangerRatio = 0.0;

  if (single > 0) {
    if (!isDailyScope) {
      singleTier = _tierForAmount(single, tiers);
      if (tiers.danger > 0) {
        dangerRatio = single / tiers.danger > dangerRatio
            ? single / tiers.danger
            : dangerRatio;
      }
    }
    final dangerSingle = tiers.dangerSingle;
    if (dangerSingle != null && dangerSingle > 0) {
      if (single / dangerSingle > dangerRatio) {
        dangerRatio = single / dangerSingle;
      }
      if (single >= dangerSingle) {
        singleTier = DoseSeverityTier.danger;
      }
    }
    final maxSingle = tiers.maxSingle;
    if (maxSingle != null && maxSingle > 0 && single >= maxSingle) {
      singleTier = singleTier == null
          ? DoseSeverityTier.strong
          : _worseTier(singleTier, DoseSeverityTier.strong);
    }
  }

  if (daily > 0) {
    final maxDaily = tiers.maxDaily;
    if (isDailyScope || maxDaily == null || maxDaily <= 0) {
      dailyTier = _tierForAmount(daily, tiers);
      if (tiers.danger > 0 && daily / tiers.danger > dangerRatio) {
        dangerRatio = daily / tiers.danger;
      }
    } else {
      if (daily / maxDaily > dangerRatio) dangerRatio = daily / maxDaily;
      if (tiers.danger > maxDaily && tiers.danger > 0 && daily >= tiers.danger) {
        dailyTier = DoseSeverityTier.danger;
        if (daily / tiers.danger > dangerRatio) {
          dangerRatio = daily / tiers.danger;
        }
      } else if (daily > maxDaily) {
        dailyTier = DoseSeverityTier.strong;
      }
    }
    if (isDailyScope && maxDaily != null && maxDaily > 0) {
      if (daily / maxDaily > dangerRatio) dangerRatio = daily / maxDaily;
      if (daily > maxDaily) {
        dailyTier = dailyTier == null
            ? DoseSeverityTier.strong
            : _worseTier(dailyTier, DoseSeverityTier.strong);
      }
    }
  }

  final tier = (singleTier != null && dailyTier != null)
      ? _worseTier(singleTier, dailyTier)
      : (singleTier ?? dailyTier ?? DoseSeverityTier.light);
  final dots = switch (tier) {
    DoseSeverityTier.light => 1,
    DoseSeverityTier.common => 2,
    DoseSeverityTier.strong => 3,
    DoseSeverityTier.danger => (dangerRatio * 4).round().clamp(4, 999),
  };
  return DoseSeverityEvaluation(
    tier: tier,
    dots: dots,
    dangerRatio: dangerRatio,
    color: kDoseTierColors[tier]!,
    tiers: tiers,
    singleTier: singleTier,
    dailyTier: dailyTier,
    exceedsMaxSingle:
        single > 0 &&
        tiers.maxSingle != null &&
        tiers.maxSingle! > 0 &&
        single >= tiers.maxSingle!,
    exceedsDangerSingle:
        single > 0 &&
        tiers.dangerSingle != null &&
        tiers.dangerSingle! > 0 &&
        single >= tiers.dangerSingle!,
    exceedsMaxDaily:
        daily > 0 &&
        tiers.maxDaily != null &&
        tiers.maxDaily! > 0 &&
        daily > tiers.maxDaily!,
  );
}

/// Judges one amount against [tiers] **on the tiers' own scope**: a
/// single dose for `scope: 'single'`, a 24 h cumulative total for
/// `scope: 'daily'`. Prefer [evaluateDoseLoad] when both a single
/// amount and a 24 h total are known, so `max_single`/`danger_single`
/// and `max_daily` are each applied to the right quantity.
DoseSeverityEvaluation evaluateDoseSeverity(
  double doseInTierUnit,
  DosageTiers tiers,
) => tiers.scope == 'daily'
    ? evaluateDoseLoad(dailyAmount: doseInTierUnit, tiers: tiers)
    : evaluateDoseLoad(singleAmount: doseInTierUnit, tiers: tiers);
