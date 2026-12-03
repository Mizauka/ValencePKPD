import 'calibration.dart';
import 'pd/ddi.dart';
import 'pd/effect_curve.dart';
import 'pd/therapeutic_range.dart';
import 'pd/tolerance.dart';
import 'types.dart';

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
  });

  final String drugName;
  final String? zhName;
  final String groupId;
  final String unit;
  final double predicted;
  final double? calibrated;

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

/// Read-only cross-domain snapshot of a user's complete pharmacological state
/// at an arbitrary point in time (`epochH`, hours since Unix epoch).
///
/// Serves as the stable anti-corruption port between Pillar 1 (Medication /
/// PK-PD / Safety) and future Pillar 2 (Feelings & Mood correlation) and
/// Pillar 3 (Multiplicity / Plurality fronting attribution) modules without
/// leaking `EngineStore` internals or mutating simulation state.
class PharmacologicalSnapshot {
  const PharmacologicalSnapshot({
    required this.epochH,
    required this.concentrations,
    required this.effects,
    required this.tolerances,
    required this.activeDdiWarnings,
    required this.recentDosesWithin24h,
  });

  final double epochH;
  final List<DrugConcentrationPoint> concentrations;
  final List<DrugEffectPoint> effects;
  final List<DrugTolerancePoint> tolerances;
  final List<ActiveDdiWarning> activeDdiWarnings;
  final List<DoseRecord> recentDosesWithin24h;

  List<DrugEffectPoint> get activeEffects =>
      effects.where((e) => e.isActive).toList(growable: false);

  bool get hasHighRiskDdi =>
      activeDdiWarnings.any((w) => isHighRiskDdi(w.severity));

  DdiSeverity? get maxDdiSeverity =>
      activeDdiWarnings.isEmpty ? null : activeDdiWarnings.first.severity;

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
}

/// Pure function building a [PharmacologicalSnapshot] at [epochH] from
/// precomputed PK/PD/Tolerance outputs and dose history.
PharmacologicalSnapshot buildPharmacologicalSnapshotAt({
  required double epochH,
  required List<SimulationOutput> pkResults,
  required Map<String, CalibrationBand> calibrationBands,
  required List<EffectSeries> effectSeries,
  required List<SubstanceToleranceState> toleranceStates,
  required List<DoseRecord> allDoses,
  required DrugRecord? Function(String drugId) resolveDrug,
  DdiConfig ddiConfig = DdiConfig.defaultConfig,
  bool applyTolerance = true,
}) {
  final concentrations = <DrugConcentrationPoint>[
    for (final r in pkResults)
      () {
        final predicted =
            interpolateConcentration(r.timeH, r.concentrations, epochH) ?? 0.0;
        final band = calibrationBands[r.drugName];
        final calibrated =
            (band != null && band.calibrated.length == r.timeH.length)
            ? interpolateConcentration(r.timeH, band.calibrated, epochH)
            : null;
        return DrugConcentrationPoint(
          drugName: r.drugName,
          zhName: r.zhName,
          groupId: r.groupId,
          unit: r.displayUnit.isNotEmpty ? r.displayUnit : 'mg/L',
          predicted: predicted,
          calibrated: calibrated,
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

  final ddiWarnings = evaluateActiveInteractions(
    allDoses,
    resolveDrug,
    config: ddiConfig,
    nowH: epochH,
  );

  final recent24h = [
    for (final d in allDoses)
      if (d.timestamp <= epochH && d.timestamp >= epochH - 24.0) d,
  ]..sort((a, b) => b.timestamp.compareTo(a.timestamp));

  return PharmacologicalSnapshot(
    epochH: epochH,
    concentrations: List.unmodifiable(concentrations),
    effects: List.unmodifiable(effects),
    tolerances: List.unmodifiable(tolerances),
    activeDdiWarnings: List.unmodifiable(ddiWarnings),
    recentDosesWithin24h: List.unmodifiable(recent24h),
  );
}
