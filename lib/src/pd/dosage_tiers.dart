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
  });

  final DoseSeverityTier tier;
  final int dots;
  final double dangerRatio;
  final String color;
  final DosageTiers tiers;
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
/// always wins in [getDosageTiers]; entries here must mirror the dataset
/// values for the same drug so the fallback can never contradict it
/// (gabapentin / pregabalin / risperidone / tramadol / diphenhydramine
/// were re-synced to the dataset, including scope and single-dose caps —
/// the old pregabalin row, for example, stated daily totals where the
/// dataset states per-dose tiers at half the values).
const Map<String, DosageTiers> _kCuratedDosageTiers = {
  'journal_dextromethorphan': DosageTiers(
    unit: 'mg',
    light: 100,
    common: 200,
    strong: 400,
    danger: 700,
  ),
  'journal_caffeine': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 100,
    strong: 250,
    danger: 400,
  ),
  'journal_alcohol': DosageTiers(
    unit: 'g',
    light: 14,
    common: 28,
    strong: 56,
    danger: 85,
  ),
  'journal_ketamine': DosageTiers(
    unit: 'mg',
    light: 30,
    common: 75,
    strong: 150,
    danger: 250,
  ),
  'journal_lsd': DosageTiers(
    unit: 'µg',
    light: 50,
    common: 100,
    strong: 200,
    danger: 350,
  ),
  'journal_mdma': DosageTiers(
    unit: 'mg',
    light: 60,
    common: 100,
    strong: 150,
    danger: 200,
  ),
  'journal_mda': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 80,
    strong: 120,
    danger: 160,
  ),
  'journal_amphetamine': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 20,
    strong: 40,
    danger: 65,
  ),
  'journal_dexedrine': DosageTiers(
    unit: 'mg',
    light: 5,
    common: 15,
    strong: 30,
    danger: 50,
  ),
  'journal_vyvanse': DosageTiers(
    unit: 'mg',
    light: 20,
    common: 40,
    strong: 70,
    danger: 100,
  ),
  'journal_methamphetamine': DosageTiers(
    unit: 'mg',
    light: 5,
    common: 15,
    strong: 30,
    danger: 50,
  ),
  'journal_cocaine': DosageTiers(
    unit: 'mg',
    light: 20,
    common: 50,
    strong: 90,
    danger: 140,
  ),
  'journal_methylphenidate': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 20,
    strong: 40,
    danger: 60,
  ),
  'journal_modafinil': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 150,
    strong: 300,
    danger: 450,
  ),
  'journal_codeine': DosageTiers(
    unit: 'mg',
    light: 30,
    common: 90,
    strong: 180,
    danger: 270,
  ),
  'journal_morphine': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 25,
    strong: 50,
    danger: 80,
  ),
  'journal_oxycodone': DosageTiers(
    unit: 'mg',
    light: 5,
    common: 15,
    strong: 30,
    danger: 45,
  ),
  'journal_hydrocodone': DosageTiers(
    unit: 'mg',
    light: 5,
    common: 15,
    strong: 30,
    danger: 50,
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
    light: 5,
    common: 15,
    strong: 30,
    danger: 45,
  ),
  'journal_heroin': DosageTiers(
    unit: 'mg',
    light: 5,
    common: 15,
    strong: 30,
    danger: 45,
  ),
  'journal_kratom': DosageTiers(
    unit: 'g',
    light: 2,
    common: 4,
    strong: 7,
    danger: 10,
  ),
  'journal_alprazolam': DosageTiers(
    unit: 'mg',
    light: 0.25,
    common: 0.75,
    strong: 1.5,
    danger: 2.5,
  ),
  'journal_clonazepam': DosageTiers(
    unit: 'mg',
    light: 0.25,
    common: 0.75,
    strong: 1.5,
    danger: 3,
  ),
  'journal_diazepam': DosageTiers(
    unit: 'mg',
    light: 5,
    common: 10,
    strong: 25,
    danger: 40,
  ),
  'journal_lorazepam': DosageTiers(
    unit: 'mg',
    light: 0.5,
    common: 1.5,
    strong: 3,
    danger: 5,
  ),
  'journal_oxazepam': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 25,
    strong: 45,
    danger: 75,
  ),
  'journal_clonazolam': DosageTiers(
    unit: 'µg',
    light: 100,
    common: 250,
    strong: 500,
    danger: 800,
  ),
  'journal_zolpidem': DosageTiers(
    unit: 'mg',
    light: 5,
    common: 10,
    strong: 20,
    danger: 30,
  ),
  'journal_zopiclone': DosageTiers(
    unit: 'mg',
    light: 3.75,
    common: 7.5,
    strong: 15,
    danger: 22.5,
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
    light: 1,
    common: 2,
    strong: 3,
    danger: 4,
  ),
  'journal_gbl': DosageTiers(
    unit: 'mL',
    light: 0.5,
    common: 1.2,
    strong: 2,
    danger: 2.8,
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
  ),
  'journal_cannabis': DosageTiers(
    unit: 'mg',
    light: 5,
    common: 15,
    strong: 30,
    danger: 60,
  ),
  'journal_2c_b': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 20,
    strong: 30,
    danger: 45,
  ),
  'journal_2c_e': DosageTiers(
    unit: 'mg',
    light: 8,
    common: 15,
    strong: 22,
    danger: 30,
  ),
  'journal_mushrooms': DosageTiers(
    unit: 'g',
    light: 1,
    common: 2.5,
    strong: 4,
    danger: 6,
  ),
  'journal_dmt': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 25,
    strong: 45,
    danger: 70,
  ),
  'journal_4_aco_dmt': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 20,
    strong: 35,
    danger: 50,
  ),
  'journal_4_ho_met': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 20,
    strong: 30,
    danger: 45,
  ),
  'journal_3_meo_pcp': DosageTiers(
    unit: 'mg',
    light: 3,
    common: 8,
    strong: 14,
    danger: 20,
  ),
  'journal_mescaline': DosageTiers(
    unit: 'mg',
    light: 150,
    common: 300,
    strong: 500,
    danger: 700,
  ),
  'journal_25i_nbome': DosageTiers(
    unit: 'µg',
    light: 250,
    common: 500,
    strong: 800,
    danger: 1200,
  ),
  'journal_25c_nbome': DosageTiers(
    unit: 'µg',
    light: 200,
    common: 400,
    strong: 700,
    danger: 1000,
  ),
  'journal_doc': DosageTiers(
    unit: 'mg',
    light: 1,
    common: 2.5,
    strong: 4,
    danger: 6,
  ),
  'journal_dom': DosageTiers(
    unit: 'mg',
    light: 2.5,
    common: 5,
    strong: 8,
    danger: 12,
  ),
  // Mood stabilizers & anticonvulsants (clinical daily dose tiers)
  'journal_lithium_carbonate': DosageTiers(
    unit: 'mg',
    light: 300,
    common: 900,
    strong: 1500,
    danger: 2100,
  ),
  'journal_lithium': DosageTiers(
    unit: 'mg',
    light: 300,
    common: 900,
    strong: 1500,
    danger: 2100,
  ),
  'journal_valproic_acid': DosageTiers(
    unit: 'mg',
    light: 250,
    common: 750,
    strong: 1500,
    danger: 2500,
  ),
  'journal_carbamazepin': DosageTiers(
    unit: 'mg',
    light: 200,
    common: 400,
    strong: 800,
    danger: 1600,
  ),
  'journal_carbamazepine': DosageTiers(
    unit: 'mg',
    light: 200,
    common: 400,
    strong: 800,
    danger: 1600,
  ),
  'journal_oxcarbazepine': DosageTiers(
    unit: 'mg',
    light: 300,
    common: 600,
    strong: 1200,
    danger: 2400,
  ),
  'journal_lamotrigine': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 100,
    strong: 200,
    danger: 400,
  ),
  'journal_topiramate': DosageTiers(
    unit: 'mg',
    light: 25,
    common: 100,
    strong: 200,
    danger: 400,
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
  // Antipsychotics
  'journal_aripiprazole': DosageTiers(
    unit: 'mg',
    light: 5,
    common: 10,
    strong: 20,
    danger: 35,
  ),
  'journal_quetiapine': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 200,
    strong: 400,
    danger: 800,
  ),
  'journal_olanzapine': DosageTiers(
    unit: 'mg',
    light: 5,
    common: 10,
    strong: 20,
    danger: 30,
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
  ),
  'journal_haloperidol': DosageTiers(
    unit: 'mg',
    light: 1,
    common: 5,
    strong: 10,
    danger: 20,
  ),
  'journal_chlorpromazine': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 200,
    strong: 400,
    danger: 800,
  ),
  'journal_amisulpride': DosageTiers(
    unit: 'mg',
    light: 100,
    common: 400,
    strong: 800,
    danger: 1200,
  ),
  'journal_ziprasidone': DosageTiers(
    unit: 'mg',
    light: 40,
    common: 80,
    strong: 160,
    danger: 240,
  ),
  // Antidepressants & anxiolytics
  'journal_bupropion': DosageTiers(
    unit: 'mg',
    light: 150,
    common: 300,
    strong: 450,
    danger: 600,
  ),
  'journal_sertraline': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 100,
    strong: 200,
    danger: 300,
  ),
  'journal_venlafaxine': DosageTiers(
    unit: 'mg',
    light: 37.5,
    common: 75,
    strong: 225,
    danger: 375,
  ),
  'journal_fluvoxamine': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 100,
    strong: 200,
    danger: 350,
  ),
  'journal_trazodone': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 150,
    strong: 300,
    danger: 500,
  ),
  'journal_citalopram': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 20,
    strong: 40,
    danger: 60,
  ),
  'journal_escitalopram': DosageTiers(
    unit: 'mg',
    light: 5,
    common: 10,
    strong: 20,
    danger: 35,
  ),
  'journal_fluoxetine': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 20,
    strong: 60,
    danger: 100,
  ),
  'journal_paroxetine': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 20,
    strong: 40,
    danger: 60,
  ),
  'journal_duloxetine': DosageTiers(
    unit: 'mg',
    light: 30,
    common: 60,
    strong: 90,
    danger: 120,
  ),
  'journal_desvenlafaxine': DosageTiers(
    unit: 'mg',
    light: 50,
    common: 100,
    strong: 200,
    danger: 400,
  ),
  'journal_mirtazapine': DosageTiers(
    unit: 'mg',
    light: 15,
    common: 30,
    strong: 45,
    danger: 75,
  ),
  'journal_amitriptyline': DosageTiers(
    unit: 'mg',
    light: 25,
    common: 75,
    strong: 150,
    danger: 250,
  ),
  'journal_clomipramine': DosageTiers(
    unit: 'mg',
    light: 25,
    common: 75,
    strong: 150,
    danger: 250,
  ),
  'journal_imipramine': DosageTiers(
    unit: 'mg',
    light: 25,
    common: 75,
    strong: 150,
    danger: 250,
  ),
  'journal_nortriptyline': DosageTiers(
    unit: 'mg',
    light: 25,
    common: 75,
    strong: 150,
    danger: 200,
  ),
  'journal_atomoxetine': DosageTiers(
    unit: 'mg',
    light: 25,
    common: 60,
    strong: 100,
    danger: 140,
  ),
  'journal_vortioxetine': DosageTiers(
    unit: 'mg',
    light: 5,
    common: 10,
    strong: 20,
    danger: 30,
  ),
  'journal_vilazodone': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 20,
    strong: 40,
    danger: 60,
  ),
  'journal_buspirone': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 20,
    strong: 40,
    danger: 60,
  ),
  'journal_hydroxyzine': DosageTiers(
    unit: 'mg',
    light: 25,
    common: 50,
    strong: 100,
    danger: 200,
  ),
  'journal_baclofen': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 25,
    strong: 60,
    danger: 100,
  ),
  'journal_propranolol': DosageTiers(
    unit: 'mg',
    light: 10,
    common: 40,
    strong: 120,
    danger: 240,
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

  // 3. Curated fallback table (for in-memory or custom DrugRecords without JSON tiers)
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
  final cm = drug.parameters['common_dose_mg'];
  if (cm != null && cm > 0) {
    commonDisplay = mgToDoseUnit(cm, unit, densityGPerMl: density);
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
    unit: unit,
    light: _toPrecision3(commonDisplay * 0.5),
    common: _toPrecision3(commonDisplay),
    strong: _toPrecision3(commonDisplay * 1.75),
    danger: _toPrecision3(commonDisplay * 2.5),
    estimated: true,
  );
}

DoseSeverityEvaluation evaluateDoseSeverity(
  double doseInTierUnit,
  DosageTiers tiers,
) {
  final amt = doseInTierUnit.isFinite && doseInTierUnit > 0
      ? doseInTierUnit
      : 0.0;
  final dangerRatio = tiers.danger > 0 ? amt / tiers.danger : 0.0;

  if (amt >= tiers.danger) {
    final dots = (dangerRatio * 4).round().clamp(4, 999);
    return DoseSeverityEvaluation(
      tier: DoseSeverityTier.danger,
      dots: dots,
      dangerRatio: dangerRatio,
      color: kDoseTierColors[DoseSeverityTier.danger]!,
      tiers: tiers,
    );
  }
  if (amt >= tiers.strong) {
    return DoseSeverityEvaluation(
      tier: DoseSeverityTier.strong,
      dots: 3,
      dangerRatio: dangerRatio,
      color: kDoseTierColors[DoseSeverityTier.strong]!,
      tiers: tiers,
    );
  }
  if (amt >= tiers.common) {
    return DoseSeverityEvaluation(
      tier: DoseSeverityTier.common,
      dots: 2,
      dangerRatio: dangerRatio,
      color: kDoseTierColors[DoseSeverityTier.common]!,
      tiers: tiers,
    );
  }
  return DoseSeverityEvaluation(
    tier: DoseSeverityTier.light,
    dots: 1,
    dangerRatio: dangerRatio,
    color: kDoseTierColors[DoseSeverityTier.light]!,
    tiers: tiers,
  );
}
