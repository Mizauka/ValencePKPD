import 'dart:math' as math;
import 'dart:typed_data';

import '../physiology.dart';
import '../pk_simulation.dart';
import '../types.dart';
import 'ddi.dart';
import 'tolerance.dart';

/// Identifiable individual PK/PD random effects (`eta_CL`, `eta_lag`, `eta_EC50`)
/// and Empirical Bayes subjective baseline offsets (`eta_mood_base`,
/// `eta_focus_base`) (`spec/10` §10.11, `spec/30` §30.18).
class IndividualRandomEffects {
  const IndividualRandomEffects({
    this.etaCl = 0.0,
    this.etaLag = 0.0,
    this.etaEc50 = 0.0,
    this.etaMoodBase = 0.0,
    this.etaFocusBase = 0.0,
  });

  static const IndividualRandomEffects population = IndividualRandomEffects();

  final double etaCl;
  final double etaLag;
  final double etaEc50;
  final double etaMoodBase;
  final double etaFocusBase;

  double get clMultiplier => math.exp(etaCl);
  double get lagMultiplier => math.exp(etaLag);
  double get kaMultiplier => math.exp(-0.5 * etaLag);
  double get ec50Multiplier => math.exp(etaEc50);

  bool get isPopulation =>
      etaCl.abs() < 1e-9 &&
      etaLag.abs() < 1e-9 &&
      etaEc50.abs() < 1e-9 &&
      etaMoodBase.abs() < 1e-9 &&
      etaFocusBase.abs() < 1e-9;

  IndividualRandomEffects copyWith({
    double? etaCl,
    double? etaLag,
    double? etaEc50,
    double? etaMoodBase,
    double? etaFocusBase,
  }) => IndividualRandomEffects(
    etaCl: etaCl ?? this.etaCl,
    etaLag: etaLag ?? this.etaLag,
    etaEc50: etaEc50 ?? this.etaEc50,
    etaMoodBase: etaMoodBase ?? this.etaMoodBase,
    etaFocusBase: etaFocusBase ?? this.etaFocusBase,
  );

  factory IndividualRandomEffects.fromJson(Map<String, dynamic> json) =>
      IndividualRandomEffects(
        etaCl: (json['eta_cl'] as num?)?.toDouble() ?? 0.0,
        etaLag: (json['eta_lag'] as num?)?.toDouble() ?? 0.0,
        etaEc50: (json['eta_ec50'] as num?)?.toDouble() ?? 0.0,
        etaMoodBase: (json['eta_mood_base'] as num?)?.toDouble() ?? 0.0,
        etaFocusBase: (json['eta_focus_base'] as num?)?.toDouble() ?? 0.0,
      );

  Map<String, dynamic> toJson() => {
    'eta_cl': etaCl,
    'eta_lag': etaLag,
    'eta_ec50': etaEc50,
    if (etaMoodBase.abs() > 1e-9) 'eta_mood_base': etaMoodBase,
    if (etaFocusBase.abs() > 1e-9) 'eta_focus_base': etaFocusBase,
  };
}

DrugRecord _scaleDrugAbsorptionLag(DrugRecord drug, IndividualRandomEffects ind) {
  if (ind.etaLag.abs() < 1e-9) return drug;
  final kaMult = ind.kaMultiplier;
  final lagMult = ind.lagMultiplier;

  Map<String, double> scaleKaMap(Map<String, double> src) {
    final out = Map<String, double>.from(src);
    for (final k in const ['ka', 'oral_ka']) {
      final v = out[k];
      if (v != null && v > 0) out[k] = v * kaMult;
    }
    return out;
  }

  ReleaseProfile? scaledRelease;
  if (drug.releaseProfile != null) {
    scaledRelease = ReleaseProfile(
      relativeBioavailability: drug.releaseProfile!.relativeBioavailability,
      phases: [
        for (final p in drug.releaseProfile!.phases)
          ReleasePhaseSpec(
            kind: p.kind,
            fraction: p.fraction,
            lagH: p.lagH * lagMult,
            ka: p.ka != null ? p.ka! * kaMult : null,
            tmaxH: p.tmaxH != null ? p.tmaxH! * lagMult : null,
            halfLifeH: p.halfLifeH != null ? p.halfLifeH! / kaMult : null,
            durationH: p.durationH,
            ascending: p.ascending,
          ),
      ],
    );
  }

  return DrugRecord(
    drugId: drug.drugId,
    name: drug.name,
    zhName: drug.zhName,
    aliases: drug.aliases,
    tags: drug.tags,
    category: drug.category,
    ddiClass: drug.ddiClass,
    ddiClassConfirmedNone: drug.ddiClassConfirmedNone,
    secondaryDdiClasses: drug.secondaryDdiClasses,
    aliasOf: drug.aliasOf,
    pdMode: drug.pdMode,
    journalGroup: drug.journalGroup,
    generalGroup: drug.generalGroup,
    modelType: drug.modelType,
    groupId: drug.groupId,
    doseUnit: drug.doseUnit,
    routes: drug.routes,
    displayUnit: drug.displayUnit,
    molecularWeight: drug.molecularWeight,
    depotModel: drug.depotModel,
    isParent: drug.isParent,
    allometricWeight: drug.allometricWeight,
    trackedOnly: drug.trackedOnly,
    estimatedPk: drug.estimatedPk,
    estimatedPkParameters: drug.estimatedPkParameters,
    vdBasis: drug.vdBasis,
    routeVdBasis: drug.routeVdBasis,
    halfLifeApparent: drug.halfLifeApparent,
    routeHalfLifeApparent: drug.routeHalfLifeApparent,
    parameters: scaleKaMap(drug.parameters),
    routeParams: drug.routeParams == null
        ? null
        : {
            for (final e in drug.routeParams!.entries)
              e.key: scaleKaMap(e.value),
          },
    durationPhases: drug.durationPhases,
    dosageTiers: drug.dosageTiers,
    routeDosageTiers: drug.routeDosageTiers,
    tiersNotApplicable: drug.tiersNotApplicable,
    tiersStatus: drug.tiersStatus,
    activeMetabolite: drug.activeMetabolite,
    ddiWashoutH: drug.ddiWashoutH,
    vdScalingMode: drug.vdScalingMode,
    logP: drug.logP,
    releaseProfile: scaledRelease ?? drug.releaseProfile,
    mealLagScale: drug.effectiveMealLagScale * lagMult,
    saturableKinetics: drug.saturableKinetics,
    cypRoles: drug.cypRoles,
    toleranceModel: drug.toleranceModel,
    sleepPharmacology: drug.sleepPharmacology,
    source: drug.source,
  );
}

/// Applies [IndividualRandomEffects] (`etaCl` clearance scaling and `etaLag`
/// oral gastric-transit / `ka` scaling) to [drugsById] and [doses].
({Map<String, DrugRecord> drugsById, List<DoseRecord> doses})
applyIndividualPkEffects({
  required Map<String, DrugRecord> drugsById,
  required List<DoseRecord> doses,
  required IndividualRandomEffects individual,
  Map<String, IndividualRandomEffects>? individualByGroupId,
  Set<String>? onlyGroupIds,
}) {
  IndividualRandomEffects indFor(String gid) =>
      individualByGroupId?[gid] ?? individual;

  final anyNonZero =
      individual.etaCl.abs() >= 1e-9 ||
      individual.etaLag.abs() >= 1e-9 ||
      (individualByGroupId?.values.any(
            (e) => e.etaCl.abs() >= 1e-9 || e.etaLag.abs() >= 1e-9,
          ) ??
          false);
  if (!anyNonZero) {
    return (drugsById: drugsById, doses: doses);
  }

  final adjDrugs = <String, DrugRecord>{};
  for (final entry in drugsById.entries) {
    var dr = entry.value;
    final gid = resolveDrugGroupId(dr);
    if (onlyGroupIds == null || onlyGroupIds.contains(gid)) {
      final ind = indFor(gid);
      if (ind.etaCl.abs() >= 1e-9) {
        dr = scaleDrugClearance(dr, ind.clMultiplier);
      }
      if (ind.etaLag.abs() >= 1e-9) {
        dr = _scaleDrugAbsorptionLag(dr, ind);
      }
    }
    adjDrugs[entry.key] = dr;
  }

  // Oral baseline gastric-transit delay (~0.25 h fasted baseline) shifts by
  // `(exp(etaLag) - 1) * 0.25 h` even when no mealState was logged.
  final adjDoses = <DoseRecord>[];
  for (final d in doses) {
    final isOral =
        d.route.isEmpty ||
        d.route.toLowerCase() == 'oral' ||
        d.route.toLowerCase() == 'po';
    final dr = adjDrugs[d.drugId];
    final gid = dr != null ? resolveDrugGroupId(dr) : null;
    if (isOral &&
        gid != null &&
        (onlyGroupIds == null || onlyGroupIds.contains(gid))) {
      final ind = indFor(gid);
      if (ind.etaLag.abs() >= 1e-9) {
        final shiftH = (ind.lagMultiplier - 1.0) * 0.25;
        adjDoses.add(
          DoseRecord(
            doseId: d.doseId,
            drugId: d.drugId,
            doseAmount: d.doseAmount,
            timestamp: d.timestamp + shiftH,
            route: d.route,
            inputUnit: d.inputUnit,
            extras: d.extras,
            memberId: d.memberId,
          ),
        );
        continue;
      }
    }
    adjDoses.add(d);
  }
  return (drugsById: adjDrugs, doses: adjDoses);
}

SleepPharmacologySpec _defaultSleepPharmacology(DrugRecord drug) {
  final idLower = drug.drugId.toLowerCase();
  final nameLower = drug.name.toLowerCase();
  if (idLower.contains('melatonin') || nameLower.contains('melatonin')) {
    // Melatonin acts via chronobiotic MT1/MT2 signaling, not GABAergic sedation.
    return const SleepPharmacologySpec(
      wakeDrive: 0.0,
      sedationDrive: 0.0,
      adenosineBlockade: 0.0,
      melatoninDrive: 1.0,
      hrBpmAtEc50: 0.0,
    );
  }
  if (idLower.contains('caffeine') ||
      idLower.contains('theophylline') ||
      idLower.contains('theobromine')) {
    // Caffeine delays sleep primarily via competitive A2A adenosine blockade
    // (`adenosineBlockade: 0.85`), with minimal direct catecholaminergic wake
    // drive (`0.08`) and modest resting HR shift (`+1.0 bpm` at EC50).
    return const SleepPharmacologySpec(
      wakeDrive: 0.08,
      sedationDrive: 0.0,
      adenosineBlockade: 0.85,
      melatoninDrive: 0.0,
      hrBpmAtEc50: 1.0,
    );
  }

  final ddiClasses = classifyDrugDdiClasses(drug);
  final ddi = ddiClasses.isNotEmpty ? ddiClasses.first : '';
  bool hasClass(String c) => ddiClasses.contains(c);

  if (hasClass('orexin_antagonist')) {
    return const SleepPharmacologySpec(
      wakeDrive: 0.0,
      sedationDrive: 0.62,
      adenosineBlockade: 0.0,
      melatoninDrive: 0.0,
      hrBpmAtEc50: 0.0,
    );
  }
  if (hasClass('wakefulness_agent') ||
      idLower.contains('modafinil') ||
      nameLower.contains('modafinil')) {
    // Modafinil/armodafinil promote wakefulness with far lower peripheral
    // sympathomimetic HR drive than amphetamine-class stimulants.
    return const SleepPharmacologySpec(
      wakeDrive: 0.55,
      sedationDrive: 0.0,
      adenosineBlockade: 0.0,
      melatoninDrive: 0.0,
      hrBpmAtEc50: 3.0,
    );
  }

  final tolClass = resolveToleranceReceptorClass(drug);

  return switch (tolClass) {
    ToleranceReceptorClass.adenosine => const SleepPharmacologySpec(
      wakeDrive: 0.08,
      sedationDrive: 0.0,
      adenosineBlockade: 0.85,
      melatoninDrive: 0.0,
      hrBpmAtEc50: 1.0,
    ),
    ToleranceReceptorClass.catecholamineStimulant =>
      const SleepPharmacologySpec(
        wakeDrive: 1.00,
        sedationDrive: 0.0,
        adenosineBlockade: 0.0,
        melatoninDrive: 0.0,
        hrBpmAtEc50: 15.0,
      ),
    ToleranceReceptorClass.serotonergicReleaser => const SleepPharmacologySpec(
      wakeDrive: 0.92,
      sedationDrive: 0.0,
      adenosineBlockade: 0.0,
      melatoninDrive: 0.0,
      hrBpmAtEc50: 19.0,
    ),
    ToleranceReceptorClass.psychedelic5ht2a => const SleepPharmacologySpec(
      wakeDrive: 0.82,
      sedationDrive: 0.0,
      adenosineBlockade: 0.0,
      melatoninDrive: 0.0,
      hrBpmAtEc50: 9.0,
    ),
    ToleranceReceptorClass.gaba =>
      (drug.modelType == ModelType.widmarkBac ||
              hasClass('alcohol') ||
              hasClass('alcohol_ghb'))
          ? const SleepPharmacologySpec(
              wakeDrive: 0.0,
              sedationDrive: 0.45,
              adenosineBlockade: 0.0,
              melatoninDrive: 0.0,
              hrBpmAtEc50: 5.0,
            )
          : const SleepPharmacologySpec(
              wakeDrive: 0.0,
              sedationDrive: 0.85,
              adenosineBlockade: 0.0,
              melatoninDrive: 0.0,
              hrBpmAtEc50: -2.0,
            ),
    ToleranceReceptorClass.muOpioid => const SleepPharmacologySpec(
      wakeDrive: 0.0,
      sedationDrive: 0.55,
      adenosineBlockade: 0.0,
      melatoninDrive: 0.0,
      hrBpmAtEc50: -4.0,
    ),
    ToleranceReceptorClass.alpha2Delta => const SleepPharmacologySpec(
      wakeDrive: 0.0,
      sedationDrive: 0.42,
      adenosineBlockade: 0.0,
      melatoninDrive: 0.0,
      hrBpmAtEc50: -1.5,
    ),
    ToleranceReceptorClass.nmdaAntagonist => const SleepPharmacologySpec(
      wakeDrive: 0.30,
      sedationDrive: 0.35,
      adenosineBlockade: 0.0,
      melatoninDrive: 0.0,
      hrBpmAtEc50: 8.0,
    ),
    ToleranceReceptorClass.cannabinoidCb1 => const SleepPharmacologySpec(
      wakeDrive: 0.0,
      sedationDrive: 0.35,
      adenosineBlockade: 0.0,
      melatoninDrive: 0.0,
      hrBpmAtEc50: 12.0,
    ),
    ToleranceReceptorClass.nicotinic => const SleepPharmacologySpec(
      wakeDrive: 0.35,
      sedationDrive: 0.0,
      adenosineBlockade: 0.0,
      melatoninDrive: 0.0,
      hrBpmAtEc50: 6.0,
    ),
    ToleranceReceptorClass.alpha2Agonist => const SleepPharmacologySpec(
      wakeDrive: 0.0,
      sedationDrive: 0.60,
      adenosineBlockade: 0.0,
      melatoninDrive: 0.0,
      hrBpmAtEc50: -8.0,
    ),
    ToleranceReceptorClass.betaBlocker => const SleepPharmacologySpec(
      wakeDrive: 0.0,
      sedationDrive: 0.0,
      adenosineBlockade: 0.0,
      melatoninDrive: 0.0,
      hrBpmAtEc50: -10.0,
    ),
    ToleranceReceptorClass.unknown =>
      // Anticholinergic / H1 / alpha-1 sedatives (quetiapine, diphenhydramine,
      // mirtazapine, TCAs) produce modest reflex/anticholinergic HR elevation
      // rather than bradycardia.
      (hasClass('sedating_antihistamine') ||
              hasClass('sedating_antidepressant') ||
              hasClass('antipsychotic'))
          ? const SleepPharmacologySpec(
              wakeDrive: 0.0,
              sedationDrive: 0.65,
              adenosineBlockade: 0.0,
              melatoninDrive: 0.0,
              hrBpmAtEc50: 3.5,
            )
          : hasClass('muscle_relaxant')
          ? const SleepPharmacologySpec(
              wakeDrive: 0.0,
              sedationDrive: 0.55,
              adenosineBlockade: 0.0,
              melatoninDrive: 0.0,
              hrBpmAtEc50: -1.0,
            )
          : (ddi == 'stimulant' || ddi == 'cathinone' || ddi == 'cocaine')
          ? const SleepPharmacologySpec(
              wakeDrive: 0.95,
              sedationDrive: 0.0,
              adenosineBlockade: 0.0,
              melatoninDrive: 0.0,
              hrBpmAtEc50: 16.0,
            )
          : const SleepPharmacologySpec(
              wakeDrive: 0.0,
              sedationDrive: 0.0,
              adenosineBlockade: 0.0,
              melatoninDrive: 0.0,
              hrBpmAtEc50: 0.0,
            ),
  };
}

/// Resolves [SleepPharmacologySpec] for [drug], merging any explicitly set
/// fields in `drug.sleepPharmacology` (§30.18) field-by-field onto
/// mechanism-grounded defaults so partial overrides (e.g. `iiv` only) never
/// zero out omitted channels.
SleepPharmacologySpec resolveEffectiveSleepPharmacology(DrugRecord drug) {
  final base = _defaultSleepPharmacology(drug);
  final ov = drug.sleepPharmacology;
  if (ov == null) return base;
  return SleepPharmacologySpec(
    wakeDrive: ov.wakeDrive ?? base.effectiveWakeDrive,
    sedationDrive: ov.sedationDrive ?? base.effectiveSedationDrive,
    adenosineBlockade: ov.adenosineBlockade ?? base.effectiveAdenosineBlockade,
    melatoninDrive: ov.melatoninDrive ?? base.effectiveMelatoninDrive,
    hrBpmAtEc50: ov.hrBpmAtEc50 ?? base.effectiveHrBpmAtEc50,
    iiv: ov.iiv ?? base.iiv,
  );
}

/// Coupled pharmacodynamic, autonomic ($\Delta\text{HR}$), and sleep-drive
/// time series evaluated on a uniform grid for Borbély `SleepHorizonEngine`,
/// IIV quadrature, and `PersonalPkMapUpdater`.
class AutonomicAndSleepTimeline {
  const AutonomicAndSleepTimeline({
    required this.timeH,
    required this.autonomicWake,
    required this.centralWake,
    required this.sedation,
    required this.adenosineA2a,
    required this.melatoninMt,
    required this.deltaHrBpm,
    required this.effectIntensity,
    required this.moodDrive,
    required this.focusDrive,
    required this.synergisticRespDanger,
    required this.pkOutputs,
  });

  final List<double> timeH;
  final List<double> autonomicWake;
  final List<double> centralWake;
  final List<double> sedation;
  final List<double> adenosineA2a;
  final List<double> melatoninMt;
  final List<double> deltaHrBpm;
  final List<double> effectIntensity;
  final List<double> moodDrive;
  final List<double> focusDrive;
  final List<double> synergisticRespDanger;
  final List<SimulationOutput> pkOutputs;
}

double _interpCurve(List<double> xs, List<double> ys, double t) {
  final n = math.min(xs.length, ys.length);
  if (n == 0 || t < xs.first || t > xs[n - 1]) return 0.0;
  if (n == 1) return ys.first;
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
  if (span <= 1e-9) return ys[lo];
  final frac = ((t - xs[lo]) / span).clamp(0.0, 1.0);
  return ys[lo] + (ys[hi] - ys[lo]) * frac;
}

/// Simulates coupled PK, autonomic heart-rate shift, mood/focus drive, and
/// sleep-wake receptor channels across `[gridStartH, gridEndH]`.
AutonomicAndSleepTimeline simulateAutonomicAndSleepTimeline({
  required List<DoseRecord> doses,
  required Map<String, DrugRecord> drugsById,
  double? weightKg,
  UserPhysiology? physiology,
  IndividualRandomEffects individual = IndividualRandomEffects.population,
  Map<String, IndividualRandomEffects>? individualByGroupId,
  Map<String, SubstanceToleranceState>? toleranceByGroupId,
  double? gridStartH,
  double? gridEndH,
  double stepH = 0.25,
}) {
  final effectiveWeight = weightKg ?? physiology?.safeWeightKg ?? 60.0;
  if (doses.isEmpty || stepH <= 0) {
    return const AutonomicAndSleepTimeline(
      timeH: [],
      autonomicWake: [],
      centralWake: [],
      sedation: [],
      adenosineA2a: [],
      melatoninMt: [],
      deltaHrBpm: [],
      effectIntensity: [],
      moodDrive: [],
      focusDrive: [],
      synergisticRespDanger: [],
      pkOutputs: [],
    );
  }

  final adjusted = applyIndividualPkEffects(
    drugsById: drugsById,
    doses: doses,
    individual: individual,
    individualByGroupId: individualByGroupId,
  );
  final pkList = simulatePk(
    doses: adjusted.doses,
    drugsById: adjusted.drugsById,
    weightKg: effectiveWeight,
    physiology: physiology,
  );

  var minDoseT = double.infinity;
  var maxDoseT = double.negativeInfinity;
  for (final d in doses) {
    if (d.doseAmount <= 0 || d.route.toLowerCase() == 'patchremove') continue;
    if (d.timestamp < minDoseT) minDoseT = d.timestamp;
    if (d.timestamp > maxDoseT) maxDoseT = d.timestamp;
  }
  if (!minDoseT.isFinite) {
    minDoseT = pkList.isNotEmpty && pkList.first.timeH.isNotEmpty
        ? pkList.first.timeH.first
        : 0.0;
    maxDoseT = minDoseT + 24.0;
  }

  final t0 = gridStartH ?? (minDoseT - 2.0);
  final t1 = gridEndH ?? (maxDoseT + 38.0);
  final timeH = <double>[];
  for (var t = t0; t < t1 - 1e-9; t += stepH) {
    timeH.add(t);
  }
  timeH.add(t1);
  final n = timeH.length;

  final autWake = Float64List(n);
  final cenWake = Float64List(n);
  final sedArr = Float64List(n);
  final a2aArr = Float64List(n);
  final melArr = Float64List(n);
  final dHrArr = Float64List(n);
  final intArr = Float64List(n);
  final moodArr = Float64List(n);
  final focusArr = Float64List(n);
  final opTerm = Float64List(n);
  final alcTerm = Float64List(n);
  final gabaTerm = Float64List(n);
  final otherDepTerm = Float64List(n);

  for (final sim in pkList) {
    DrugRecord? drug;
    for (final dr in adjusted.drugsById.values) {
      if (resolveDrugGroupId(dr) == sim.groupId && !dr.trackedOnly) {
        drug = dr;
        break;
      }
    }
    if (drug == null) continue;

    final baseEc50 = estimateSubstanceEc50(
      drug: drug,
      pk: sim,
      weightKg: effectiveWeight,
    );
    if (baseEc50 <= 1e-9) continue;

    final groupInd = individualByGroupId?[sim.groupId] ?? individual;
    final ec50IndMult = groupInd.ec50Multiplier;
    final tolState = toleranceByGroupId?[sim.groupId];
    final sleepSpec = resolveEffectiveSleepPharmacology(drug);
    final wakeDrive = sleepSpec.effectiveWakeDrive;
    final sedDrive = sleepSpec.effectiveSedationDrive;
    final a2aBlock = sleepSpec.effectiveAdenosineBlockade;
    final melDrive = sleepSpec.effectiveMelatoninDrive;
    final hrBpm = sleepSpec.effectiveHrBpmAtEc50;

    final tolClass = resolveToleranceReceptorClass(drug);
    final isNmdaCrossover =
        tolClass == ToleranceReceptorClass.nmdaAntagonist &&
        wakeDrive > 0 &&
        sedDrive > 0;

    final depFam = classifyDepressantMechanism(drug);
    final isAlcOrGhb =
        drug.modelType == ModelType.widmarkBac ||
        drug.ddiClass == 'alcohol' ||
        drug.ddiClass == 'alcohol_ghb';

    for (var i = 0; i < n; i++) {
      final t = timeH[i];
      final c = _interpCurve(sim.timeH, sim.effectiveConcentrations, t);
      if (c <= 1e-12) continue;

      // Causal, single-source time-resolved tolerance shift S(t) & S_safe(t):
      // never applies end-of-horizon scalar tolerance retroactively to early doses.
      final tolMult = tolState?.interpolateShiftFactor(t) ?? 1.0;
      final safetyTolMult = tolState?.interpolateSafetyShiftFactor(t) ?? 1.0;

      final effEc50 = baseEc50 * ec50IndMult * tolMult;
      final autEc50 = baseEc50 * ec50IndMult * safetyTolMult;
      // Central LC-NE arousal operates at ~0.35x peripheral autonomic EC50 so
      // late low-concentration stimulant tails still delay sleep onset.
      final centralEc50 = autEc50 * 0.35;

      final occEff = (c / (c + effEc50)).clamp(0.0, 1.0);
      final occAut = (c / (c + autEc50)).clamp(0.0, 1.0);
      final occCen = (c / (c + centralEc50)).clamp(0.0, 1.0);

      if (occEff > intArr[i]) {
        intArr[i] = occEff;
      }

      if (isNmdaCrossover) {
        // Biphasic NMDA dissociative profile: low occupancy (< 0.5) is modestly
        // alerting; high occupancy shifts predominantly toward sedation.
        final wakeWeight = (1.0 - occEff).clamp(0.0, 1.0);
        final sedWeight = (occEff * occEff).clamp(0.0, 1.0);
        autWake[i] += wakeDrive * wakeWeight * occAut;
        cenWake[i] += wakeDrive * wakeWeight * occCen;
        sedArr[i] += sedDrive * sedWeight * occEff;
        focusArr[i] -= 0.35 * sedDrive * occEff;
        moodArr[i] += 0.35 * occEff;
      } else {
        if (wakeDrive > 0) {
          autWake[i] += wakeDrive * occAut;
          cenWake[i] += wakeDrive * occCen;
          focusArr[i] += wakeDrive * occEff;
          moodArr[i] += 0.65 * wakeDrive * occEff;
        }
        if (sedDrive > 0) {
          sedArr[i] += sedDrive * occEff;
          focusArr[i] -= 0.45 * sedDrive * occEff;
          moodArr[i] += 0.25 * sedDrive * occEff;
        }
      }
      if (a2aBlock > 0) {
        // Competitive A2A blockade saturates in [0, 1].
        final block = (a2aBlock * occAut).clamp(0.0, 1.0);
        a2aArr[i] = 1.0 - (1.0 - a2aArr[i]) * (1.0 - block);
      }
      if (melDrive > 0) {
        final mel = (melDrive * occEff).clamp(0.0, 1.0);
        melArr[i] = 1.0 - (1.0 - melArr[i]) * (1.0 - mel);
      }
      if (hrBpm.abs() > 1e-9) {
        // At C == autEc50, occAut == 0.5 -> 2 * 0.5 * hrBpm == hrBpm.
        dHrArr[i] += hrBpm * 2.0 * occAut;
      }

      if (depFam != null) {
        switch (depFam) {
          case DepressantMechanismFamily.muOpioid:
            opTerm[i] += occAut;
          case DepressantMechanismFamily.gabaergic:
            if (isAlcOrGhb) {
              alcTerm[i] += occAut;
            } else {
              gabaTerm[i] += occAut;
            }
          case DepressantMechanismFamily.gabapentinoid ||
              DepressantMechanismFamily.dissociative ||
              DepressantMechanismFamily.sedatingOther:
            otherDepTerm[i] += depFam.weight * occAut;
        }
      }
    }
  }

  final respDanger = List<double>.filled(n, 0.0);
  for (var i = 0; i < n; i++) {
    moodArr[i] = (moodArr[i] + individual.etaMoodBase).clamp(-1.0, 1.0);
    focusArr[i] = (focusArr[i] + individual.etaFocusBase).clamp(-1.0, 1.0);
    final op = opTerm[i];
    final alc = alcTerm[i];
    final gaba = gabaTerm[i];
    // Recalibrated pre-Bötzinger respiratory depression index: single common
    // monotherapy stays below unsafe/danger (`~0.66`), while supratherapeutic
    // opioid monotherapy (`>= 1.00`) and opioid+GABA / alcohol+BZD synergy
    // (`>= 1.45`) cross into unsafe/danger.
    final respRaw =
        0.45 * op +
        0.30 * alc +
        0.15 * gaba +
        0.20 * otherDepTerm[i] +
        2.4 * op * (gaba + alc) +
        1.5 * alc * gaba;
    respDanger[i] = respRaw > 0 ? 3.0 * (respRaw / (respRaw + 0.8)) : 0.0;
  }

  return AutonomicAndSleepTimeline(
    timeH: timeH,
    autonomicWake: autWake.toList(growable: false),
    centralWake: cenWake.toList(growable: false),
    sedation: sedArr.toList(growable: false),
    adenosineA2a: a2aArr.toList(growable: false),
    melatoninMt: melArr.toList(growable: false),
    deltaHrBpm: dHrArr.toList(growable: false),
    effectIntensity: intArr.toList(growable: false),
    moodDrive: moodArr.toList(growable: false),
    focusDrive: focusArr.toList(growable: false),
    synergisticRespDanger: respDanger,
    pkOutputs: pkList,
  );
}

/// Constants of the Borbély-inspired Two-Process Sleep Horizon heuristic
/// (adapted from GPL-3.0 Piru `0cbcb99` `SleepHorizon`; inspired by Borbély
/// 1982 / Daan et al. 1984, using wake-only Process S, heuristic `circAmp =
/// 0.16`, and self-calibrated `thetaSleep` anchored to habitual bedtime).
class SleepHorizonParams {
  const SleepHorizonParams({
    this.tauRiseHours = 18.2,
    this.s0AtWake = 0.18,
    this.circAmp = 0.16,
    this.circPeakOffsetFromWakeHours = 9.5,
    this.circPeakClockHour,
    this.gammaWake = 0.95,
    this.gammaCentralWake = 0.13,
    this.gammaSed = 0.34,
    this.gammaAdenS = 0.30,
    this.gammaMel = 0.14,
    this.melWakeAtten = 9.0,
    this.minConsolidatedHours = 3.0,
    this.autonomicClearThreshold = 0.12,
    this.risingWakeThreshold = 0.05,
    this.risingWakeDelta = 0.020,
  });

  static const SleepHorizonParams standard = SleepHorizonParams();

  final double tauRiseHours;
  final double s0AtWake;
  final double circAmp;
  final double circPeakOffsetFromWakeHours;
  final double? circPeakClockHour;
  final double gammaWake;
  final double gammaCentralWake;
  final double gammaSed;
  final double gammaAdenS;
  final double gammaMel;
  final double melWakeAtten;
  final double minConsolidatedHours;
  final double autonomicClearThreshold;
  final double risingWakeThreshold;
  final double risingWakeDelta;
}

/// User circadian schedule & clock alignment onto Valence's `timeH` axis.
class SleepHorizonProfile {
  const SleepHorizonProfile({
    this.wakeClockHour = 7.0,
    this.habitualBedClockHour = 23.0,
    this.epochZeroClockHour = 0.0,
    this.referenceDayStartH,
    this.minSearchTimeH,
  });

  /// Habitual local wake clock hour (`0..24`, default `07:00`).
  final double wakeClockHour;

  /// Habitual drug-free local bedtime (`0..24`, default `23:00`).
  final double habitualBedClockHour;

  /// Local 24h clock hour corresponding to engine `timeH == 0.0` (default `0.0`
  /// midnight, so `timeH == 8.0` is `08:00` local time).
  final double epochZeroClockHour;

  /// Optional engine `timeH` of local midnight (`00:00`) for the target day
  /// being evaluated. When `null`, inferred automatically from the active timeline.
  final double? referenceDayStartH;

  /// Optional earliest engine `timeH` to start searching for sleep onset.
  final double? minSearchTimeH;

  /// Resolves engine `timeH` of local midnight (`00:00`), habitual wake, and
  /// habitual bedtime for the waking cycle containing [focalTimeH].
  ({double dayStartH, double wakeTimeH, double habitualBedTimeH, double habitualAwakeH})
  resolveCycleAnchors(double focalTimeH) {
    final habitualAwake = habitualBedClockHour >= wakeClockHour
        ? habitualBedClockHour - wakeClockHour
        : habitualBedClockHour + 24.0 - wakeClockHour;

    double dayStart;
    if (referenceDayStartH != null && referenceDayStartH!.isFinite) {
      dayStart = referenceDayStartH!;
    } else {
      // Shift by (wakeClockHour - 2.5) so early-morning 04:30..06:59 doses
      // belong to the upcoming waking day rather than yesterday's late night.
      final localContinuous = focalTimeH + epochZeroClockHour;
      final earlyCut = wakeClockHour - 2.5;
      final dayIdx = ((localContinuous - earlyCut) / 24.0).floor();
      dayStart = dayIdx * 24.0 - epochZeroClockHour;
    }

    final wakeT = dayStart + wakeClockHour;
    final bedT = wakeT + habitualAwake;
    return (
      dayStartH: dayStart,
      wakeTimeH: wakeT,
      habitualBedTimeH: bedT,
      habitualAwakeH: habitualAwake,
    );
  }
}

/// Predicted earliest consolidated sleep-onset window from `SleepHorizonEngine`.
class SleepHorizonEstimate {
  const SleepHorizonEstimate({
    required this.onsetTimeH,
    required this.onsetClockContinuousHour,
    required this.habitualBedTimeH,
    required this.habitualBedClockHour,
    required this.delayHours,
    required this.censored,
    required this.depressantSafetyFlag,
    required this.maxSynergisticRespDanger,
    required this.feelingClearTimeH,
    required this.autonomicClearTimeH,
  });

  /// Predicted sleep-onset timestamp on Valence's continuous engine `timeH` axis.
  final double onsetTimeH;

  /// Continuous local clock hour relative to midnight of the target day
  /// (e.g. `23.0` = 23:00, `25.5` = 01:30 next morning).
  final double onsetClockContinuousHour;

  /// Habitual drug-free bedtime on Valence's continuous engine `timeH` axis.
  final double habitualBedTimeH;
  final double habitualBedClockHour;

  /// Shift relative to habitual bedtime (`> 0` delayed sleep, `< 0` earlier).
  final double delayHours;

  /// `true` when wakefulness drive blocks sleep past the end of the timeline.
  final bool censored;

  /// `true` when pre-Bötzinger synergistic respiratory load reaches `>= 1.25`.
  final bool depressantSafetyFlag;
  final double maxSynergisticRespDanger;

  final double feelingClearTimeH;
  final double autonomicClearTimeH;

  /// Hours residual autonomic wakefulness outlasts perceived subjective effect.
  double get dissociationTailHours =>
      math.max(0.0, autonomicClearTimeH - feelingClearTimeH);
}

/// Sleep Horizon prediction with 10th / 50th / 90th percentile IIV bounds.
class BandedSleepHorizonEstimate {
  const BandedSleepHorizonEstimate({
    required this.median,
    required this.onsetP10TimeH,
    required this.onsetP50TimeH,
    required this.onsetP90TimeH,
    required this.onsetP10ContinuousHour,
    required this.onsetP50ContinuousHour,
    required this.onsetP90ContinuousHour,
    required this.delayP10Hours,
    required this.delayP50Hours,
    required this.delayP90Hours,
    this.censoredFraction = 0.0,
    this.p90Censored = false,
  });

  final SleepHorizonEstimate median;
  final double onsetP10TimeH;
  final double onsetP50TimeH;
  final double onsetP90TimeH;
  final double onsetP10ContinuousHour;
  final double onsetP50ContinuousHour;
  final double onsetP90ContinuousHour;
  final double delayP10Hours;
  final double delayP50Hours;
  final double delayP90Hours;

  /// Quadrature probability mass whose predicted sleep onset exceeded the
  /// simulated timeline horizon (right-censored).
  final double censoredFraction;

  /// `true` when the 90th-percentile bound falls inside the right-censored
  /// tail (`censoredFraction >= 0.10` or `median.censored`).
  final bool p90Censored;

  double get bandWidthHours => math.max(0.0, onsetP90TimeH - onsetP10TimeH);
}

/// Borbély-inspired Two-Process Sleep Horizon engine (`spec/10` §10.11).
class SleepHorizonEngine {
  const SleepHorizonEngine._();

  static double _processS(double hoursAwake, SleepHorizonParams p) {
    final h = math.max(0.0, hoursAwake);
    return 1.0 - (1.0 - p.s0AtWake) * math.exp(-h / p.tauRiseHours);
  }

  static double _processC(
    double clockHour,
    double circPeakClockHour,
    SleepHorizonParams p,
  ) {
    return p.circAmp *
        math.cos((2.0 * math.pi * (clockHour - circPeakClockHour)) / 24.0);
  }

  /// Evaluates [SleepHorizonEstimate] on a simulated [AutonomicAndSleepTimeline].
  ///
  /// Pass [focalDoseTimeH] to anchor multi-day timelines to a specific day's
  /// waking cycle; defaults to the first active effect/dose point on [timeline].
  static SleepHorizonEstimate compute({
    required AutonomicAndSleepTimeline timeline,
    SleepHorizonProfile profile = const SleepHorizonProfile(),
    SleepHorizonParams params = SleepHorizonParams.standard,
    double? focalDoseTimeH,
  }) {
    final count = timeline.timeH.length;
    if (count == 0) {
      return SleepHorizonEstimate(
        onsetTimeH: profile.habitualBedClockHour - profile.epochZeroClockHour,
        onsetClockContinuousHour: profile.habitualBedClockHour,
        habitualBedTimeH:
            profile.habitualBedClockHour - profile.epochZeroClockHour,
        habitualBedClockHour: profile.habitualBedClockHour,
        delayHours: 0.0,
        censored: false,
        depressantSafetyFlag: false,
        maxSynergisticRespDanger: 0.0,
        feelingClearTimeH: 0.0,
        autonomicClearTimeH: 0.0,
      );
    }

    var focalT = focalDoseTimeH;
    if (focalT == null) {
      for (var i = 0; i < count; i++) {
        if (timeline.effectIntensity[i] > 1e-3 ||
            timeline.autonomicWake[i] > 1e-3 ||
            timeline.melatoninMt[i] > 1e-3 ||
            timeline.sedation[i] > 1e-3) {
          focalT = timeline.timeH[i];
          break;
        }
      }
      focalT ??= timeline.timeH.first;
    }

    final anchors = profile.resolveCycleAnchors(focalT);
    final circPeakClock =
        params.circPeakClockHour ??
        ((profile.wakeClockHour + params.circPeakOffsetFromWakeHours) % 24.0);

    final thetaSleep =
        _processS(anchors.habitualAwakeH, params) -
        _processC(profile.habitualBedClockHour, circPeakClock, params);

    final searchStartH = math.max(
      timeline.timeH.first,
      profile.minSearchTimeH ?? (anchors.habitualBedTimeH - 1.0),
    );

    final propensity = Float64List(count);
    final wakeLoad = Float64List(count);
    final centralScale =
        params.gammaCentralWake / math.max(params.gammaWake, 1e-6);

    for (var i = 0; i < count; i++) {
      final t = timeline.timeH[i];
      final clockH = t - anchors.dayStartH;
      final hoursAwake = math.max(0.0, t - anchors.wakeTimeH);
      final a2a = timeline.adenosineA2a[i];
      final mel = timeline.melatoninMt[i];
      final aut = timeline.autonomicWake[i];
      final cw = timeline.centralWake[i];
      final sed = timeline.sedation[i];

      final wComb = aut + centralScale * cw * math.exp(-5.5 * aut);
      wakeLoad[i] = wComb;
      final sVal =
          _processS(hoursAwake, params) * (1.0 - params.gammaAdenS * a2a);
      final cVal = _processC(clockH, circPeakClock, params);
      final melEff =
          (params.gammaMel * mel) / (1.0 + params.melWakeAtten * wComb);
      final wakeDrug = params.gammaWake * wComb - params.gammaSed * sed - melEff;
      propensity[i] = sVal - cVal - wakeDrug - thetaSleep;
    }

    double? onsetTimeH;
    final tEnd = timeline.timeH.last;
    for (var i = 0; i < count; i++) {
      final t = timeline.timeH[i];
      if (t < searchStartH || propensity[i] < 0) continue;

      final hasFullWindow =
          (t + params.minConsolidatedHours <= tEnd + 1e-6);
      final reqEnd = math.min(tEnd, t + params.minConsolidatedHours);
      final wakeStart = wakeLoad[i];
      var staysPermissive =
          hasFullWindow ||
          (tEnd - t >= 1.5 &&
              wakeLoad[count - 1] <= params.autonomicClearThreshold &&
              wakeStart <= params.autonomicClearThreshold);

      if (staysPermissive) {
        var j = i + 1;
        while (j < count && timeline.timeH[j] <= reqEnd) {
          final wj = wakeLoad[j];
          if (propensity[j] < -0.02 ||
              (wj > params.autonomicClearThreshold &&
                  wj > wakeStart + 0.005) ||
              (wj > params.risingWakeThreshold &&
                  wj > wakeStart + params.risingWakeDelta)) {
            staysPermissive = false;
            break;
          }
          j++;
        }
      }

      if (staysPermissive) {
        if (i > 0 && propensity[i - 1] < 0) {
          final frac =
              -propensity[i - 1] /
              math.max(propensity[i] - propensity[i - 1], 1e-12);
          onsetTimeH =
              timeline.timeH[i - 1] + frac * (t - timeline.timeH[i - 1]);
        } else {
          onsetTimeH = t;
        }
        break;
      }
    }

    final censored = onsetTimeH == null;
    final resolvedOnsetH = onsetTimeH ?? tEnd;
    final onsetClockContinuous = resolvedOnsetH - anchors.dayStartH;
    final delay = math.max(-1.5, resolvedOnsetH - anchors.habitualBedTimeH);

    var peakFeel = 0.0;
    for (final v in timeline.effectIntensity) {
      if (v > peakFeel) peakFeel = v;
    }
    final feelFloor = math.max(0.06, 0.10 * peakFeel);
    var feelingClearH = anchors.wakeTimeH;
    for (var i = count - 1; i >= 0; i--) {
      if (timeline.effectIntensity[i] > feelFloor) {
        feelingClearH = timeline.timeH[i];
        break;
      }
    }

    var autonomicClearH = anchors.wakeTimeH;
    for (var i = count - 1; i >= 0; i--) {
      if (timeline.autonomicWake[i] > params.autonomicClearThreshold) {
        autonomicClearH = timeline.timeH[i];
        break;
      }
    }

    var maxResp = 0.0;
    for (final r in timeline.synergisticRespDanger) {
      if (r > maxResp) maxResp = r;
    }

    return SleepHorizonEstimate(
      onsetTimeH: resolvedOnsetH,
      onsetClockContinuousHour: onsetClockContinuous,
      habitualBedTimeH: anchors.habitualBedTimeH,
      habitualBedClockHour: profile.habitualBedClockHour,
      delayHours: delay,
      censored: censored,
      depressantSafetyFlag: maxResp >= 1.45,
      maxSynergisticRespDanger: maxResp,
      feelingClearTimeH: feelingClearH,
      autonomicClearTimeH: autonomicClearH,
    );
  }

  /// Computes [BandedSleepHorizonEstimate] (10th / 50th / 90th percentile sleep
  /// onset & delay) from a 27-point Gauss-Hermite quadrature
  /// [BandedAutonomicTimeline].
  static BandedSleepHorizonEstimate computeBanded({
    required BandedAutonomicTimeline banded,
    SleepHorizonProfile profile = const SleepHorizonProfile(),
    SleepHorizonParams params = SleepHorizonParams.standard,
    double? focalDoseTimeH,
  }) {
    final median = compute(
      timeline: banded.median,
      profile: profile,
      params: params,
      focalDoseTimeH: focalDoseTimeH,
    );
    final runEstimates = [
      for (final run in banded.weightedRuns)
        (
          est: compute(
            timeline: run.timeline,
            profile: profile,
            params: params,
            focalDoseTimeH: focalDoseTimeH,
          ),
          weight: run.weight,
        ),
    ];

    var totalW = 0.0;
    var censoredW = 0.0;
    for (final r in runEstimates) {
      totalW += r.weight;
      if (r.est.censored) censoredW += r.weight;
    }
    final censoredFrac =
        totalW > 0 ? (censoredW / totalW).clamp(0.0, 1.0) : 0.0;
    final p90Censored = median.censored || censoredFrac >= 0.10;

    final onsetTimePairs = [
      for (final r in runEstimates) (r.est.onsetTimeH, r.weight),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final onsetClockPairs = [
      for (final r in runEstimates)
        (r.est.onsetClockContinuousHour, r.weight),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final delayPairs = [
      for (final r in runEstimates) (r.est.delayHours, r.weight),
    ]..sort((a, b) => a.$1.compareTo(b.$1));

    return BandedSleepHorizonEstimate(
      median: median,
      onsetP10TimeH: math.min(
        median.onsetTimeH,
        weightedMidpointQuantile(onsetTimePairs, 0.10),
      ),
      onsetP50TimeH: median.onsetTimeH,
      onsetP90TimeH: math.max(
        median.onsetTimeH,
        weightedMidpointQuantile(onsetTimePairs, 0.90),
      ),
      onsetP10ContinuousHour: math.min(
        median.onsetClockContinuousHour,
        weightedMidpointQuantile(onsetClockPairs, 0.10),
      ),
      onsetP50ContinuousHour: median.onsetClockContinuousHour,
      onsetP90ContinuousHour: math.max(
        median.onsetClockContinuousHour,
        weightedMidpointQuantile(onsetClockPairs, 0.90),
      ),
      delayP10Hours: math.min(
        median.delayHours,
        weightedMidpointQuantile(delayPairs, 0.10),
      ),
      delayP50Hours: median.delayHours,
      delayP90Hours: math.max(
        median.delayHours,
        weightedMidpointQuantile(delayPairs, 0.90),
      ),
      censoredFraction: censoredFrac,
      p90Censored: p90Censored,
    );
  }
}

/// Smooth midpoint-CDF linear interpolation over sorted `(value, weight)` pairs.
///
/// Merges tied consecutive values (`|v_i - v_{i-1}| <= 1e-12`) by summing their
/// probability mass before computing midpoints, guaranteeing exact symmetry
/// (`q(0.10) == -q(0.90)` for symmetric discrete distributions).
double weightedMidpointQuantile(
  List<(double, double)> sortedPairs,
  double quantile,
) {
  if (sortedPairs.isEmpty) return 0.0;
  final merged = <(double, double)>[];
  var totalW = 0.0;
  for (final p in sortedPairs) {
    final w = p.$2.isFinite && p.$2 > 0 ? p.$2 : 0.0;
    if (w <= 0) continue;
    totalW += w;
    if (merged.isNotEmpty && (p.$1 - merged.last.$1).abs() <= 1e-12) {
      merged[merged.length - 1] = (merged.last.$1, merged.last.$2 + w);
    } else {
      merged.add((p.$1, w));
    }
  }
  if (merged.isEmpty) return sortedPairs.first.$1;
  if (merged.length == 1) return merged.first.$1;

  final target = quantile.clamp(0.0, 1.0) * totalW;
  var prevMid = 0.0;
  var prevVal = merged.first.$1;
  var cum = 0.0;
  for (var idx = 0; idx < merged.length; idx++) {
    final pair = merged[idx];
    final mid = cum + 0.5 * pair.$2;
    if (mid >= target) {
      if (idx == 0) return pair.$1;
      final frac = (target - prevMid) / math.max(mid - prevMid, 1e-12);
      return prevVal + frac * (pair.$1 - prevVal);
    }
    prevMid = mid;
    prevVal = pair.$1;
    cum += pair.$2;
  }
  return merged.last.$1;
}

/// P10 / P50 / P90 prediction band over a time grid `timeH`.
class QuadratureQuantileBand {
  const QuadratureQuantileBand({
    required this.p10,
    required this.p50,
    required this.p90,
  });

  final List<double> p10;
  final List<double> p50;
  final List<double> p90;
}

/// Population or MAP-shrunk P10 / P50 / P90 concentration ribbon for a single
/// substance group without requiring blood tests (`spec/10` §10.11).
class BandedPkSimulationOutput {
  const BandedPkSimulationOutput({
    required this.median,
    required this.concentrationBand,
    required this.uncertaintySd,
  });

  final SimulationOutput median;
  final QuadratureQuantileBand concentrationBand;
  final InterIndividualVariabilitySpec uncertaintySd;
}

/// 27-point Gauss-Hermite quadrature result over `AutonomicAndSleepTimeline`.
class BandedAutonomicTimeline {
  const BandedAutonomicTimeline({
    required this.median,
    required this.effectIntensityBand,
    required this.deltaHrBand,
    required this.autonomicWakeBand,
    required this.uncertaintySd,
    required this.weightedRuns,
  });

  final AutonomicAndSleepTimeline median;
  final QuadratureQuantileBand effectIntensityBand;
  final QuadratureQuantileBand deltaHrBand;
  final QuadratureQuantileBand autonomicWakeBand;
  final InterIndividualVariabilitySpec uncertaintySd;
  final List<({AutonomicAndSleepTimeline timeline, double weight})> weightedRuns;
}

/// Exact 3-point Gauss-Hermite nodes and weights for standard normal `N(0, 1)`:
///   nodes `z = [-sqrt(3), 0, +sqrt(3)]`, weights `w = [1/6, 2/3, 1/6]`.
/// Preserves exact mean `0`, variance `1.0`, skewness `0`, and kurtosis `3.0`
/// (exact 1D variance = 1.0, exact 3D variance = 3.0).
const double _kQuadZ = 1.7320508075688772; // sqrt(3)
const List<double> _kQuadPts = [-_kQuadZ, 0.0, _kQuadZ];
const List<double> _kQuadWts = [1.0 / 6.0, 2.0 / 3.0, 1.0 / 6.0];

/// Propagates PK inter-individual variability `(omega_CL, omega_lag)` (or shrunk
/// MAP posterior SDs) into smooth P10 / P50 / P90 plasma concentration ribbons
/// via deterministic 9-point Gauss-Hermite quadrature.
List<BandedPkSimulationOutput> simulatePkWithIivBands({
  required List<DoseRecord> doses,
  required Map<String, DrugRecord> drugsById,
  double? weightKg,
  UserPhysiology? physiology,
  IndividualRandomEffects individual = IndividualRandomEffects.population,
  InterIndividualVariabilitySpec? posteriorSd,
  Set<String>? onlyGroupIds,
}) {
  final baseAdj = applyIndividualPkEffects(
    drugsById: drugsById,
    doses: doses,
    individual: individual,
    onlyGroupIds: onlyGroupIds,
  );
  final medianList = simulatePk(
    doses: baseAdj.doses,
    drugsById: baseAdj.drugsById,
    weightKg: weightKg,
    physiology: physiology,
    onlyGroupIds: onlyGroupIds,
  );
  if (medianList.isEmpty) return const [];

  // When multiple active drugs share CYP roles, keep full co-medication context
  // on quadrature nodes so dynamic CYP modulation is preserved instead of
  // silently disappearing on non-median nodes.
  final activeDrugsWithCyp = medianList.length >= 2 &&
      drugsById.values.any((dr) => dr.cypRoles.isNotEmpty);

  final out = <BandedPkSimulationOutput>[];
  for (final med in medianList) {
    DrugRecord? groupDrug;
    for (final dr in drugsById.values) {
      if (resolveDrugGroupId(dr) == med.groupId && !dr.trackedOnly) {
        groupDrug = dr;
        break;
      }
    }
    final sd =
        posteriorSd ??
        groupDrug?.sleepPharmacology?.iiv ??
        InterIndividualVariabilitySpec.standard;

    final runs = <({List<double> concOnMedGrid, double weight})>[];
    for (var a = 0; a < 3; a++) {
      for (var b = 0; b < 3; b++) {
        final w = _kQuadWts[a] * _kQuadWts[b];
        if (a == 1 && b == 1) {
          runs.add((concOnMedGrid: med.concentrations, weight: w));
          continue;
        }
        final nodeInd = individual.copyWith(
          etaCl: individual.etaCl + _kQuadPts[a] * sd.omegaCl,
          etaLag: individual.etaLag + _kQuadPts[b] * sd.omegaLag,
        );
        final nodeAdj = applyIndividualPkEffects(
          drugsById: drugsById,
          doses: doses,
          individual: individual,
          individualByGroupId: {med.groupId: nodeInd},
          onlyGroupIds: activeDrugsWithCyp ? null : {med.groupId},
        );
        final nodeSims = simulatePk(
          doses: nodeAdj.doses,
          drugsById: nodeAdj.drugsById,
          weightKg: weightKg,
          physiology: physiology,
          onlyGroupIds: activeDrugsWithCyp ? null : {med.groupId},
        );
        SimulationOutput? matchedSim;
        for (final ns in nodeSims) {
          if (ns.groupId == med.groupId) {
            matchedSim = ns;
            break;
          }
        }
        if (matchedSim == null) {
          runs.add((concOnMedGrid: med.concentrations, weight: w));
        } else {
          final ns = matchedSim;
          final aligned = List<double>.generate(
            med.timeH.length,
            (i) => _interpCurve(ns.timeH, ns.concentrations, med.timeH[i]),
          );
          runs.add((concOnMedGrid: aligned, weight: w));
        }
      }
    }

    final steps = med.timeH.length;
    final p10 = List<double>.filled(steps, 0.0);
    final p50 = med.concentrations;
    final p90 = List<double>.filled(steps, 0.0);
    final pairs = List<(double, double)>.filled(runs.length, (0.0, 0.0));

    for (var i = 0; i < steps; i++) {
      for (var k = 0; k < runs.length; k++) {
        pairs[k] = (runs[k].concOnMedGrid[i], runs[k].weight);
      }
      pairs.sort((x, y) => x.$1.compareTo(y.$1));
      p10[i] = math.min(p50[i], weightedMidpointQuantile(pairs, 0.10));
      p90[i] = math.max(p50[i], weightedMidpointQuantile(pairs, 0.90));
    }

    out.add(
      BandedPkSimulationOutput(
        median: med,
        concentrationBand: QuadratureQuantileBand(p10: p10, p50: p50, p90: p90),
        uncertaintySd: sd,
      ),
    );
  }

  return out;
}

/// Propagates 3D PK/PD inter-individual variability `(omega_CL, omega_lag,
/// omega_EC50)` (or shrunk MAP posterior SDs) into smooth P10 / P50 / P90
/// effect, $\Delta\text{HR}$, and wakefulness ribbons via deterministic
/// 27-point Gauss-Hermite quadrature, applying each active substance group's
/// own `sleep_pharmacology.iiv` when [posteriorSd] is omitted.
BandedAutonomicTimeline simulateAutonomicWithIivBands({
  required List<DoseRecord> doses,
  required Map<String, DrugRecord> drugsById,
  double? weightKg,
  UserPhysiology? physiology,
  IndividualRandomEffects individual = IndividualRandomEffects.population,
  InterIndividualVariabilitySpec? posteriorSd,
  Map<String, SubstanceToleranceState>? toleranceByGroupId,
  double? gridStartH,
  double? gridEndH,
  double stepH = 0.25,
}) {
  final sdByGroup = <String, InterIndividualVariabilitySpec>{};
  InterIndividualVariabilitySpec? representativeSd;
  for (final d in doses) {
    final dr = resolveAlias(d.drugId, drugsById);
    if (dr == null) continue;
    final gid = resolveDrugGroupId(dr);
    final gSd =
        posteriorSd ??
        dr.sleepPharmacology?.iiv ??
        InterIndividualVariabilitySpec.standard;
    sdByGroup.putIfAbsent(gid, () => gSd);
    representativeSd ??= gSd;
  }
  final sd =
      posteriorSd ?? representativeSd ?? InterIndividualVariabilitySpec.standard;

  final median = simulateAutonomicAndSleepTimeline(
    doses: doses,
    drugsById: drugsById,
    weightKg: weightKg,
    physiology: physiology,
    individual: individual,
    toleranceByGroupId: toleranceByGroupId,
    gridStartH: gridStartH,
    gridEndH: gridEndH,
    stepH: stepH,
  );
  if (median.timeH.isEmpty) {
    const emptyBand = QuadratureQuantileBand(p10: [], p50: [], p90: []);
    return BandedAutonomicTimeline(
      median: median,
      effectIntensityBand: emptyBand,
      deltaHrBand: emptyBand,
      autonomicWakeBand: emptyBand,
      uncertaintySd: sd,
      weightedRuns: const [],
    );
  }

  final tStart = median.timeH.first;
  final tEnd = median.timeH.last;
  final runs = <({AutonomicAndSleepTimeline timeline, double weight})>[];

  for (var a = 0; a < 3; a++) {
    for (var b = 0; b < 3; b++) {
      for (var c = 0; c < 3; c++) {
        final w = _kQuadWts[a] * _kQuadWts[b] * _kQuadWts[c];
        if (a == 1 && b == 1 && c == 1) {
          runs.add((timeline: median, weight: w));
          continue;
        }
        final nodeInd = individual.copyWith(
          etaCl: individual.etaCl + _kQuadPts[a] * sd.omegaCl,
          etaLag: individual.etaLag + _kQuadPts[b] * sd.omegaLag,
          etaEc50: individual.etaEc50 + _kQuadPts[c] * sd.omegaEc50,
        );
        final nodeByGroup = <String, IndividualRandomEffects>{
          for (final entry in sdByGroup.entries)
            entry.key: individual.copyWith(
              etaCl: individual.etaCl + _kQuadPts[a] * entry.value.omegaCl,
              etaLag: individual.etaLag + _kQuadPts[b] * entry.value.omegaLag,
              etaEc50:
                  individual.etaEc50 + _kQuadPts[c] * entry.value.omegaEc50,
            ),
        };
        final nodeTl = simulateAutonomicAndSleepTimeline(
          doses: doses,
          drugsById: drugsById,
          weightKg: weightKg,
          physiology: physiology,
          individual: nodeInd,
          individualByGroupId: nodeByGroup,
          toleranceByGroupId: toleranceByGroupId,
          gridStartH: tStart,
          gridEndH: tEnd,
          stepH: stepH,
        );
        runs.add((timeline: nodeTl, weight: w));
      }
    }
  }

  QuadratureQuantileBand buildBand(
    List<double> Function(AutonomicAndSleepTimeline tl) pick,
  ) {
    final steps = median.timeH.length;
    final p50 = pick(median);
    final p10 = List<double>.filled(steps, 0.0);
    final p90 = List<double>.filled(steps, 0.0);
    final pairs = List<(double, double)>.filled(runs.length, (0.0, 0.0));
    for (var i = 0; i < steps; i++) {
      for (var k = 0; k < runs.length; k++) {
        final vec = pick(runs[k].timeline);
        pairs[k] = (i < vec.length ? vec[i] : p50[i], runs[k].weight);
      }
      pairs.sort((x, y) => x.$1.compareTo(y.$1));
      p10[i] = math.min(p50[i], weightedMidpointQuantile(pairs, 0.10));
      p90[i] = math.max(p50[i], weightedMidpointQuantile(pairs, 0.90));
    }
    return QuadratureQuantileBand(p10: p10, p50: p50, p90: p90);
  }

  return BandedAutonomicTimeline(
    median: median,
    effectIntensityBand: buildBand((tl) => tl.effectIntensity),
    deltaHrBand: buildBand((tl) => tl.deltaHrBpm),
    autonomicWakeBand: buildBand((tl) => tl.autonomicWake),
    uncertaintySd: sd,
    weightedRuns: runs,
  );
}
