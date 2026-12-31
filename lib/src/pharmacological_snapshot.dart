import 'calibration.dart';
import 'hrt_shbg.dart';
import 'pd/ddi.dart';
import 'pd/effect_curve.dart';
import 'pd/therapeutic_range.dart';
import 'pd/tolerance.dart';
import 'physiology.dart';
import 'types.dart';
import 'units.dart';

/// Instantaneous E2 HRT SHBG and Vermeulen Free/Bioavailable E2 snapshot point.
class E2ShbgSnapshotPoint {
  const E2ShbgSnapshotPoint({
    required this.shbgNmolL,
    required this.freeE2PgMl,
    required this.freeE2Percent,
    required this.bioavailableE2PgMl,
    required this.bioavailableE2Percent,
    required this.isLabAnchored,
  });

  final double shbgNmolL;
  final double freeE2PgMl;
  final double freeE2Percent;
  final double bioavailableE2PgMl;
  final double bioavailableE2Percent;
  final bool isLabAnchored;
}

/// Instantaneous PK concentration state for one substance/group at a queried
/// timestamp.
class DrugConcentrationPoint {
  const DrugConcentrationPoint({
    required this.drugName,
    this.zhName,
    required this.groupId,
    required this.unit,
    required this.predicted,
    this.calibrated,
    this.hasUncertaintyBand = false,
    this.ci95Low,
    this.ci95High,
    this.ci68Low,
    this.ci68High,
    this.betaTargetUnreachable = false,
    this.betaTargetNearSingular = false,
    this.halfLifeApparent = false,
  });

  final String drugName;
  final String? zhName;
  final String groupId;
  final String unit;
  final double predicted;
  final double? calibrated;

  /// True only when a calibration band with a genuine uncertainty interval
  /// (e.g. OU-Kalman) backs [calibrated]. False for uncalibrated points and
  /// for deterministic point-ratio calibration, whose zero-width intervals
  /// must not be presented as certainty; in those cases the CI fields below
  /// are null.
  final bool hasUncertaintyBand;

  /// Interpolated 95% / 68% credible bounds at the snapshot time, in [unit].
  /// Non-null only when [hasUncertaintyBand] is true.
  final double? ci95Low;
  final double? ci95High;
  final double? ci68Low;
  final double? ci68High;

  /// Diagnostic propagated from the simulation: a two-compartment kernel
  /// degraded to one compartment because `k21 <= betaTarget`.
  final bool betaTargetUnreachable;

  /// Diagnostic propagated from the simulation: a two-compartment
  /// kernel sat in the near-singular `k21`/`betaTarget` regime and its
  /// derived `k10` was clamped.
  final bool betaTargetNearSingular;

  /// Diagnostic propagated from the simulation: a contributing dose used an
  /// apparent (flip-flop / release-limited) half-life, excluded from
  /// clearance calibration (see `SimulationOutput.halfLifeApparent`).
  final bool halfLifeApparent;
  bool get hasCalibration => calibrated != null;
  double get effective => calibrated ?? predicted;
}

/// Instantaneous PD effect / target-occupancy state for one drug at a queried
/// timestamp.
class DrugEffectPoint {
  const DrugEffectPoint({
    required this.drugId,
    required this.name,
    this.zhName,
    required this.pdMode,
    required this.targetGroup,
    required this.intensity,
    required this.rawIntensity,
    required this.phase,
    required this.receptorR,
    this.secondaryOccupancy,
    this.clinicalOnset,
    this.therapeuticZone,
    this.aboveCaution = false,
  });

  final String drugId;
  final String name;
  final String? zhName;
  final PdMode pdMode;
  final PdTargetGroup targetGroup;

  /// Effective pharmacodynamic intensity / occupancy in `[0, 1]`.
  final double intensity;

  /// Naive (pre-tolerance) intensity in `[0, 1]`.
  final double rawIntensity;
  final EffectPhase phase;

  /// Available receptor sensitivity `R(t)` in `(0, 1]`.
  final double receptorR;
  final double? secondaryOccupancy;
  final double? clinicalOnset;
  final TherapeuticZoneStatus? therapeuticZone;
  final bool aboveCaution;

  bool get isActive =>
      phase != EffectPhase.over &&
      phase != EffectPhase.upcoming &&
      intensity > 0.01;
}

/// Instantaneous receptor tolerance state at a queried timestamp.
class DrugTolerancePoint {
  const DrugTolerancePoint({
    required this.drugId,
    required this.name,
    this.zhName,
    required this.groupId,
    required this.receptorR,
    required this.toleranceFraction,
    this.crossToleranceGroup,
  });

  final String drugId;
  final String name;
  final String? zhName;
  final String groupId;
  final double receptorR;
  final double toleranceFraction;
  final String? crossToleranceGroup;
}

/// Cumulative 24-hour dose load and harm-reduction severity evaluation for one
/// substance at a queried timestamp.
class DrugDoseLoadPoint {
  const DrugDoseLoadPoint({
    required this.drugId,
    required this.drugName,
    this.zhName,
    required this.totalInTierUnit,
    this.maxSingleInTierUnit = 0.0,
    required this.tierUnit,
    required this.doseCount24h,
    required this.evaluation,
  });

  final String drugId;
  final String drugName;
  final String? zhName;
  /// 24 h cumulative amount in [tierUnit].
  final double totalInTierUnit;

  /// Largest single dose within the 24 h window, in [tierUnit]
  /// (judged against `max_single` / `danger_single`).
  final double maxSingleInTierUnit;
  final String tierUnit;
  final int doseCount24h;
  final DoseSeverityEvaluation evaluation;

  bool get isDanger => evaluation.tier == DoseSeverityTier.danger;
  bool get isStrongOrAbove =>
      evaluation.tier == DoseSeverityTier.strong ||
      evaluation.tier == DoseSeverityTier.danger;
}

/// Read-only cross-domain snapshot of a user's complete pharmacological state
/// at an arbitrary point in time (`epochH`, hours since Unix epoch).
///
/// Serves as the stable anti-corruption port between Pillar 1 (Medication /
/// PK-PD / Safety) and future Pillar 2 (Feelings & Mood correlation) and
/// Pillar 3 (Multiplicity / Plurality fronting attribution) modules without
/// leaking store internals or mutating simulation state.
class PharmacologicalSnapshot {
  const PharmacologicalSnapshot({
    required this.epochH,
    required this.concentrations,
    required this.effects,
    required this.tolerances,
    required this.activeDdiWarnings,
    required this.recentDosesWithin24h,
    this.doseLoads24h = const [],
    this.e2Shbg,
  });

  final double epochH;
  final List<DrugConcentrationPoint> concentrations;
  final List<DrugEffectPoint> effects;
  final List<DrugTolerancePoint> tolerances;
  final List<ActiveDdiWarning> activeDdiWarnings;
  final List<DoseRecord> recentDosesWithin24h;
  final List<DrugDoseLoadPoint> doseLoads24h;
  final E2ShbgSnapshotPoint? e2Shbg;

  List<DrugEffectPoint> get activeEffects =>
      effects.where((e) => e.isActive).toList(growable: false);

  /// True when any concentration curve degraded from two compartments to one
  /// because `k21 <= betaTarget` (model/data-quality diagnostic).
  bool get anyBetaTargetUnreachable =>
      concentrations.any((c) => c.betaTargetUnreachable);

  /// True when any concentration curve's two-compartment kernel was
  /// near-singular (`k21` barely above `betaTarget`, `k10` clamped).
  bool get anyBetaTargetNearSingular =>
      concentrations.any((c) => c.betaTargetNearSingular);

  /// True when any concentration curve rests on an apparent
  /// (release-limited) half-life that clearance calibration must not treat
  /// as systemic elimination.
  bool get anyHalfLifeApparent =>
      concentrations.any((c) => c.halfLifeApparent);
  /// True when any calibrated concentration lacks an uncertainty band
  /// (deterministic point-ratio calibration): its point estimate must not be
  /// presented with a zero-width "certainty" interval.
  bool get anyCalibrationWithoutUncertaintyBand =>
      concentrations.any((c) => c.hasCalibration && !c.hasUncertaintyBand);

  bool get hasHighRiskDdi =>
      activeDdiWarnings.any((w) => isHighRiskDdi(w.severity));

  DdiSeverity? get maxDdiSeverity =>
      activeDdiWarnings.isEmpty ? null : activeDdiWarnings.first.severity;

  List<DrugDoseLoadPoint> get dangerDoseLoads =>
      doseLoads24h.where((d) => d.isDanger).toList(growable: false);

  bool get hasDangerDose => doseLoads24h.any((d) => d.isDanger);

  /// Unified harm-reduction flag combining high-risk DDIs, danger-tier 24h
  /// cumulative doses, and acute caution-threshold exceedance (e.g. BZD >= 85%).
  bool get hasElevatedHarmRisk =>
      hasHighRiskDdi || hasDangerDose || effects.any((e) => e.aboveCaution);

  List<DoseRecord> recentDosesForMember(String? memberId) => [
    for (final d in recentDosesWithin24h)
      if (d.memberId == memberId) d,
  ];

  DrugEffectPoint? effectFor(String drugId) {
    for (final e in effects) {
      if (e.drugId == drugId) return e;
    }
    return null;
  }

  DrugConcentrationPoint? concentrationForGroup(String groupId) {
    final target = groupId.toLowerCase();
    for (final c in concentrations) {
      if (c.groupId.toLowerCase() == target ||
          c.drugName.toLowerCase() == target) {
        return c;
      }
    }
    return null;
  }

  DrugTolerancePoint? toleranceFor(String drugId) {
    for (final t in tolerances) {
      if (t.drugId == drugId) return t;
    }
    return null;
  }

  DrugDoseLoadPoint? doseLoadFor(String drugId) {
    for (final d in doseLoads24h) {
      if (d.drugId == drugId) return d;
    }
    return null;
  }
}

/// Pure function building a [PharmacologicalSnapshot] at [epochH] from
/// precomputed PK/PD/Tolerance outputs and dose history.
PharmacologicalSnapshot buildPharmacologicalSnapshotAt({
  required double epochH,
  required List<SimulationOutput> pkResults,
  List<SimulationOutput>? calibratedPkResults,
  required Map<String, CalibrationBand> calibrationBands,
  required List<EffectSeries> effectSeries,
  required List<SubstanceToleranceState> toleranceStates,
  required List<DoseRecord> allDoses,
  required DrugRecord? Function(String drugId) resolveDrug,
  DdiConfig ddiConfig = DdiConfig.empty,
  bool applyTolerance = true,
  double weightKg = 60.0,
  UserPhysiology? physiology,
  E2ShbgPrediction? e2ShbgPrediction,
}) {
  final effectiveWeightKg = physiology?.safeWeightKg ?? weightKg;
  final concentrations = <DrugConcentrationPoint>[
    for (final r in pkResults)
      () {
        final predicted =
            interpolateConcentration(r.timeH, r.concentrations, epochH) ?? 0.0;
        final band =
            calibrationBands[r.drugName] ?? calibrationBands[r.groupId];
        final usableBand =
            band != null && band.calibrated.length == r.timeH.length
            ? band
            : null;
        final calibrated = usableBand != null
            ? interpolateConcentration(r.timeH, usableBand.calibrated, epochH)
            : null;
        // Only expose CI bounds for a genuine uncertainty band; a
        // deterministic ratio band's zero-width intervals stay hidden.
        final hasBand = usableBand != null && usableBand.hasUncertaintyBand;
        double? ciAt(List<double> series) =>
            (hasBand && series.length == r.timeH.length)
            ? interpolateConcentration(r.timeH, series, epochH)
            : null;
        return DrugConcentrationPoint(
          drugName: r.drugName,
          zhName: r.zhName,
          groupId: r.groupId,
          unit: r.displayUnit.isNotEmpty ? r.displayUnit : 'mg/L',
          predicted: predicted,
          calibrated: calibrated,
          hasUncertaintyBand: hasBand,
          ci95Low: ciAt(band?.ci95Low ?? const []),
          ci95High: ciAt(band?.ci95High ?? const []),
          ci68Low: ciAt(band?.ci68Low ?? const []),
          ci68High: ciAt(band?.ci68High ?? const []),
          betaTargetUnreachable: r.betaTargetUnreachable,
          betaTargetNearSingular: r.betaTargetNearSingular,
          halfLifeApparent: r.halfLifeApparent,
        );
      }(),
  ];

  final tolById = <String, SubstanceToleranceState>{
    for (final ts in toleranceStates) ts.drugId: ts,
  };

  final effects = <DrugEffectPoint>[
    for (final s in effectSeries)
      () {
        final intensity = s.interpolateIntensity(
          epochH,
          applyTolerance: applyTolerance,
        );
        final rawIntensity = s.interpolateIntensity(
          epochH,
          applyTolerance: false,
        );
        final phase = s.phaseAt(epochH, applyTolerance: applyTolerance);
        final receptorR =
            tolById[s.drugId]?.interpolateReceptorR(epochH) ??
            s.interpolateReceptorR(epochH);
        final secondaryOcc = s.secondaryOccupancy.isNotEmpty
            ? s.interpolateSecondaryOccupancy(epochH)
            : null;
        final onset = s.clinicalOnset.isNotEmpty
            ? s.interpolateClinicalOnset(epochH)
            : null;
        final zone =
            (s.pdMode == PdMode.occupancy &&
                phase != EffectPhase.over &&
                phase != EffectPhase.upcoming)
            ? evaluateMaintenanceEffectZone(
                intensity,
                low: s.therapeuticLow ?? kSertTherapeuticLow,
                high: s.therapeuticHigh ?? kSertTherapeuticHigh,
              )
            : null;
        final aboveCaution =
            s.cautionLevel != null && intensity >= s.cautionLevel!;
        return DrugEffectPoint(
          drugId: s.drugId,
          name: s.name,
          zhName: s.zhName,
          pdMode: s.pdMode,
          targetGroup: s.targetGroup,
          intensity: intensity,
          rawIntensity: rawIntensity,
          phase: phase,
          receptorR: receptorR,
          secondaryOccupancy: secondaryOcc,
          clinicalOnset: onset,
          therapeuticZone: zone,
          aboveCaution: aboveCaution,
        );
      }(),
  ];

  final tolerances = <DrugTolerancePoint>[
    for (final ts in toleranceStates)
      () {
        final r = ts.interpolateReceptorR(epochH);
        return DrugTolerancePoint(
          drugId: ts.drugId,
          name: ts.name,
          zhName: ts.zhName,
          groupId: ts.groupId,
          receptorR: r,
          toleranceFraction: (1.0 - r).clamp(0.0, 1.0),
          crossToleranceGroup: ts.profile.crossToleranceGroup,
        );
      }(),
  ];

  final ddiPkResults =
      calibratedPkResults ??
      applyCalibrationsToSimulationOutputs(pkResults, calibrationBands);
  final ddiWarnings = evaluateActiveInteractions(
    allDoses,
    resolveDrug,
    config: ddiConfig,
    nowH: epochH,
    weightKg: effectiveWeightKg,
    physiology: physiology,
    pkResults: ddiPkResults,
  );

  final recent24h = [
    for (final d in allDoses)
      if (d.timestamp <= epochH && d.timestamp >= epochH - 24.0) d,
  ]..sort((a, b) => b.timestamp.compareTo(a.timestamp));

  // Aggregate 24h cumulative dose loads & harm-reduction severity tiers
  final grouped24h = <String, List<DoseRecord>>{};
  for (final d in recent24h) {
    grouped24h.putIfAbsent(d.drugId, () => []).add(d);
  }
  final doseLoads24h = <DrugDoseLoadPoint>[];
  for (final entry in grouped24h.entries) {
    final drug = resolveDrug(entry.key);
    if (drug == null || !isEffectJournalDrug(drug)) continue;
    final list = entry.value;
    final baselineRoute = resolveTierBaselineRoute(drug, list);
    final tiers = getDosageTiers(drug, baselineRoute);
    if (tiers == null) continue;
    final density = drug.parameters['density_g_per_ml'] ?? 1.0;
    final potency = drug.parameters['iu_potency_mg_per_iu'];
    var totalInTierUnit = 0.0;
    var maxSingleInTierUnit = 0.0;
    var anyConvertible = false;
    for (final d in list) {
      final routeEq = resolveRouteEquivalenceFactor(
        drug,
        fromRoute: d.route,
        toRoute: baselineRoute,
        weightKg: effectiveWeightKg,
      );
      // Tier units without a mass equivalent (IU without potency,
      // seeds, µg/h) cannot judge mg dose amounts; skip rather than
      // assuming mg.
      final single = tryMgToDoseUnit(
        d.doseAmount * routeEq,
        tiers.unit,
        densityGPerMl: density,
        weightKg: effectiveWeightKg,
        iuPotencyMgPerIu: potency,
      );
      if (single == null) continue;
      anyConvertible = true;
      totalInTierUnit += single;
      if (single > maxSingleInTierUnit) maxSingleInTierUnit = single;
    }
    if (!anyConvertible) continue;
    doseLoads24h.add(
      DrugDoseLoadPoint(
        drugId: drug.drugId,
        drugName: drug.name,
        zhName: drug.zhName,
        totalInTierUnit: totalInTierUnit,
        maxSingleInTierUnit: maxSingleInTierUnit,
        tierUnit: tiers.unit,
        doseCount24h: list.length,
        // Scope-aware: daily tiers judge the 24 h total, single tiers
        // judge the largest single dose; max_single/danger_single and
        // max_daily each apply to their own quantity.
        evaluation: evaluateDoseLoad(
          singleAmount: maxSingleInTierUnit,
          dailyAmount: totalInTierUnit,
          tiers: tiers,
        ),
      ),
    );
  }
  doseLoads24h.sort(
    (a, b) => b.evaluation.dangerRatio.compareTo(a.evaluation.dangerRatio),
  );

  E2ShbgSnapshotPoint? e2ShbgPoint;
  if (e2ShbgPrediction != null) {
    final interp = e2ShbgPrediction.interpolateAt(epochH);
    e2ShbgPoint = E2ShbgSnapshotPoint(
      shbgNmolL: interp.shbgNmolL,
      freeE2PgMl: interp.freeE2PgMl,
      freeE2Percent: interp.freeE2Percent,
      bioavailableE2PgMl: interp.bioavailableE2PgMl,
      bioavailableE2Percent: interp.bioavailableE2Percent,
      isLabAnchored: e2ShbgPrediction.isLabAnchored,
    );
  }

  return PharmacologicalSnapshot(
    epochH: epochH,
    concentrations: List.unmodifiable(concentrations),
    effects: List.unmodifiable(effects),
    tolerances: List.unmodifiable(tolerances),
    activeDdiWarnings: List.unmodifiable(ddiWarnings),
    recentDosesWithin24h: List.unmodifiable(recent24h),
    doseLoads24h: List.unmodifiable(doseLoads24h),
    e2Shbg: e2ShbgPoint,
  );
}
