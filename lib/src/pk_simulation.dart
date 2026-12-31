import 'dart:math' as math;
import 'dart:typed_data';

import 'calibration.dart';
import 'pd/effect_curve.dart';
import 'pk/depot.dart';
import 'pk/math.dart';
import 'pk/one_comp.dart';
import 'pk/special.dart';
import 'pk/two_comp.dart';
import 'types.dart';
import 'units.dart';

/// Resolves the canonical simulation group key for [drug].
String resolveDrugGroupId(DrugRecord drug) =>
    drug.groupId.isNotEmpty ? drug.groupId : drug.drugId;

/// Pure, stateless, isolate-safe pharmacokinetic simulation kernel.
///
/// Accepts plain immutable inputs ([doses], [drugsById], [weightKg]) and
/// computes plasma concentration curves grouped by active moiety. Pass
/// [onlyGroupIds] to recompute solely a dirty subset of substance groups
/// without repeating work for untouched curves.
List<SimulationOutput> simulatePk({
  required List<DoseRecord> doses,
  required Map<String, DrugRecord> drugsById,
  required double weightKg,
  bool excludeEffectDrugs = false,
  Set<String>? onlyGroupIds,
}) {
  if (doses.isEmpty || !weightKg.isFinite || weightKg <= 0) return const [];
  if (onlyGroupIds != null && onlyGroupIds.isEmpty) return const [];

  final grouped = <String, List<({DoseRecord dose, DrugRecord drug})>>{};
  for (final dose in doses) {
    final drug = drugsById[dose.drugId];
    if (drug == null) continue;
    if (excludeEffectDrugs && isEffectJournalDrug(drug)) continue;
    final gid = resolveDrugGroupId(drug);
    if (onlyGroupIds != null && !onlyGroupIds.contains(gid)) continue;
    grouped.putIfAbsent(gid, () => []).add((dose: dose, drug: drug));
  }

  final sortedKeys = grouped.keys.toList()..sort();
  final results = <SimulationOutput>[];
  for (final key in sortedKeys) {
    final out = _simulateGroup(
      groupId: key,
      items: grouped[key]!,
      drugsById: drugsById,
      weightKg: weightKg,
    );
    if (out != null) results.add(out);
  }
  return results;
}

/// Pure stateless calibration band builder matching [labResults] to [sim].
CalibrationBand? computeCalibrationBand({
  required CalibrationModelType model,
  required SimulationOutput sim,
  required List<LabResult> labResults,
  OUKalmanParams? ouParams,
}) {
  if (sim.timeH.isEmpty || labResults.isEmpty) return null;

  final matchingLabs = labResults.where((l) {
    if (l.groupId.isEmpty) return true;
    final target = l.groupId.trim().toLowerCase();
    return target == sim.drugName.toLowerCase() ||
        target == sim.groupId.toLowerCase();
  }).toList();
  if (matchingLabs.isEmpty) return null;

  return generateCalibrationBand(
    model,
    sim.timeH,
    sim.concentrations,
    matchingLabs,
    sim.displayUnit,
    sim.molecularWeight,
    ouParams: ouParams,
  );
}

Map<String, double> _scaleClearanceParamMap(
  Map<String, double> params,
  double clMultiplier,
) {
  final out = Map<String, double>.from(params);
  final hl = out['half_life'];
  if (hl != null && hl > 0) {
    out['half_life'] = hl / clMultiplier;
  }
  final kClear = out['k_clear'];
  if (kClear != null && kClear > 0) {
    out['k_clear'] = kClear * clMultiplier;
  }
  final k3 = out['k3'];
  if (k3 != null && k3 > 0) {
    out['k3'] = k3 * clMultiplier;
  }
  final k10 = out['k10'];
  if (k10 != null && k10 > 0) {
    out['k10'] = k10 * clMultiplier;
  } else {
    final beta = out['beta'];
    if (beta != null && beta > 0) {
      out['beta'] = beta * clMultiplier;
    }
  }
  return out;
}

DrugRecord _scaleDrugClearance(DrugRecord drug, double clMultiplier) {
  final scaledRouteParams = drug.routeParams == null
      ? null
      : {
          for (final entry in drug.routeParams!.entries)
            entry.key: _scaleClearanceParamMap(entry.value, clMultiplier),
        };
  return DrugRecord(
    drugId: drug.drugId,
    name: drug.name,
    zhName: drug.zhName,
    aliases: drug.aliases,
    tags: drug.tags,
    category: drug.category,
    ddiClass: drug.ddiClass,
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
    allometricWeight: drug.allometricWeight,
    trackedOnly: drug.trackedOnly,
    estimatedPk: drug.estimatedPk,
    parameters: _scaleClearanceParamMap(drug.parameters, clMultiplier),
    routeParams: scaledRouteParams,
    durationPhases: drug.durationPhases,
    dosageTiers: drug.dosageTiers,
    routeDosageTiers: drug.routeDosageTiers,
    source: drug.source,
  );
}

/// Estimates individual clearance (`CL_i`) and bioavailability/volume scale
/// (`F_i/V_i`) via Bayesian MAP against multi-point [labResults] for a single
/// substance [groupId], returning the posterior multipliers and the resulting
/// individual-calibrated [SimulationOutput].
IndividualPkMapEstimate? estimateIndividualPkMap({
  required List<DoseRecord> doses,
  required Map<String, DrugRecord> drugsById,
  required double weightKg,
  required String groupId,
  required List<LabResult> labResults,
  IndividualPkMapParams params = kDefaultIndividualPkMapParams,
}) {
  if (doses.isEmpty || labResults.isEmpty || !weightKg.isFinite || weightKg <= 0) {
    return null;
  }

  final baselineList = simulatePk(
    doses: doses,
    drugsById: drugsById,
    weightKg: weightKg,
    onlyGroupIds: {groupId},
  );
  if (baselineList.isEmpty) return null;
  final baseline = baselineList.first;
  if (baseline.timeH.isEmpty) return null;

  final tMin = baseline.timeH.first;
  final tMax = baseline.timeH.last;
  final observations = <(double, double)>[];
  for (final lab in labResults) {
    if (lab.groupId.isNotEmpty) {
      final target = lab.groupId.trim().toLowerCase();
      if (target != baseline.drugName.toLowerCase() &&
          target != baseline.groupId.toLowerCase()) {
        continue;
      }
    }
    if (lab.timeH < tMin || lab.timeH > tMax) continue;
    final obs = convertConcentration(
      lab.concValue,
      lab.unit,
      baseline.displayUnit,
      baseline.molecularWeight,
    );
    if (!obs.isFinite || obs <= 0) continue;
    observations.add((lab.timeH, obs));
  }
  if (observations.isEmpty) return null;

  double? cachedClMult;
  SimulationOutput? cachedSim;

  SimulationOutput? runScaled(double clMult) {
    if (cachedClMult != null && (cachedClMult! - clMult).abs() < 1e-12) {
      return cachedSim;
    }
    final scaledDrugs = <String, DrugRecord>{
      for (final entry in drugsById.entries)
        entry.key: resolveDrugGroupId(entry.value) == groupId
            ? _scaleDrugClearance(entry.value, clMult)
            : entry.value,
    };
    final out = simulatePk(
      doses: doses,
      drugsById: scaledDrugs,
      weightKg: weightKg,
      onlyGroupIds: {groupId},
    );
    cachedClMult = clMult;
    cachedSim = out.isEmpty ? null : out.first;
    return cachedSim;
  }

  final fit = fitIndividualPkMap(
    observations: observations,
    params: params,
    predictConc: (clMult, timeH) {
      final sim = runScaled(clMult);
      if (sim == null) return null;
      return interpolateConcentration(sim.timeH, sim.concentrations, timeH);
    },
  );
  if (fit == null) return null;

  final bestSim = runScaled(fit.clMultiplier);
  if (bestSim == null) return fit;

  final calibratedConc = [
    for (final c in bestSim.concentrations)
      c > 0 && c.isFinite ? c * fit.fvMultiplier : 0.0,
  ];
  return IndividualPkMapEstimate(
    clMultiplier: fit.clMultiplier,
    fvMultiplier: fit.fvMultiplier,
    etaCl: fit.etaCl,
    etaFv: fit.etaFv,
    usedObsCount: fit.usedObsCount,
    objectiveValue: fit.objectiveValue,
    calibratedOutput: SimulationOutput(
      timeH: bestSim.timeH,
      concentrations: calibratedConc,
      drugName: bestSim.drugName,
      zhName: bestSim.zhName,
      groupId: bestSim.groupId,
      displayUnit: bestSim.displayUnit,
      molecularWeight: bestSim.molecularWeight,
    ),
  );
}

double _computeMolarFactor(
  DrugRecord drug,
  Map<String, DrugRecord> drugsById,
) {
  final eq = drug.parameters['equivalence_factor'];
  if (eq != null && eq > 0) return eq;
  if (drug.groupId.isEmpty || drug.molecularWeight <= 0) return 1.0;

  for (final other in drugsById.values) {
    if (other.groupId == drug.groupId &&
        other.drugId != drug.drugId &&
        !other.depotModel &&
        other.molecularWeight > 0) {
      return other.molecularWeight / drug.molecularWeight;
    }
  }
  return 1.0;
}

DrugRecord _resolveGroupParent(
  String groupId,
  List<({DoseRecord dose, DrugRecord drug})> items,
  Map<String, DrugRecord> drugsById,
) {
  if (groupId.isNotEmpty) {
    for (final drug in drugsById.values) {
      if (drug.groupId == groupId && !drug.depotModel && !drug.trackedOnly) {
        return drug;
      }
    }
  }
  return items.first.drug;
}

SimulationOutput? _simulateGroup({
  required String groupId,
  required List<({DoseRecord dose, DrugRecord drug})> items,
  required Map<String, DrugRecord> drugsById,
  required double weightKg,
}) {
  if (items.isEmpty) return null;

  final activeItems = items
      .where(
        (it) =>
            !it.drug.trackedOnly &&
            it.drug.modelType != ModelType.trackedOnly,
      )
      .toList();
  if (activeItems.isEmpty) return null;

  final parent = _resolveGroupParent(
    activeItems.first.drug.groupId,
    activeItems,
    drugsById,
  );
  final drugName = activeItems.first.drug.groupId.isNotEmpty
      ? activeItems.first.drug.groupId
      : (parent.name.isNotEmpty ? parent.name : groupId);
  final zhName = parent.zhName ?? activeItems.first.drug.zhName;
  final displayUnit = parent.displayUnit.isNotEmpty
      ? parent.displayUnit
      : (activeItems.first.drug.displayUnit.isNotEmpty
            ? activeItems.first.drug.displayUnit
            : 'mg/L');
  final molecularWeight = parent.molecularWeight > 0
      ? parent.molecularWeight
      : activeItems.first.drug.molecularWeight;

  if (parent.modelType == ModelType.widmarkBac) {
    var minT = double.infinity;
    var maxT = double.negativeInfinity;
    final widmarkDoses = <DoseRecord>[];
    for (final item in activeItems) {
      if (item.dose.doseAmount <= 0) continue;
      widmarkDoses.add(item.dose);
      if (item.dose.timestamp < minT) minT = item.dose.timestamp;
      if (item.dose.timestamp > maxT) maxT = item.dose.timestamp;
    }
    if (widmarkDoses.isEmpty) return null;
    final startTime = minT - 6.0;
    final endTime = maxT + 36.0;
    final span = math.max(1.0, endTime - startTime);
    final steps = math.min(3000, math.max(400, (span / 0.25).ceil()));
    final stepSize = span / (steps - 1);
    final timeH = List<double>.generate(
      steps,
      (i) => startTime + i * stepSize,
    );
    final concentrations = simulateWidmarkAlcohol(
      timeH,
      widmarkDoses,
      weightKg,
      parent.parameters,
    );
    return SimulationOutput(
      timeH: timeH,
      concentrations: concentrations,
      drugName: drugName,
      zhName: zhName,
      groupId: groupId,
      displayUnit: displayUnit.isNotEmpty ? displayUnit : 'mg/dL',
      molecularWeight: molecularWeight,
    );
  }

  final vdPerKg =
      parent.parameters['volume_of_distribution'] ??
      activeItems.first.drug.parameters['volume_of_distribution'] ??
      1.0;
  final vdMl = vdPerKg * weightKg * 1000.0;
  if (vdMl <= 0) return null;

  final patchWearMap = pairPatchRemovals(
    activeItems.map((x) => x.dose).toList(),
    (d) {
      final dr = drugsById[d.drugId];
      if (dr == null) return d.drugId;
      return resolveDrugGroupId(dr);
    },
  );

  var anyLongActing = false;
  var anyUltraLong = false;
  var anyFastRoute = false;
  var maxHalfLifeH = 0.0;
  var minT = double.infinity;
  var maxT = double.negativeInfinity;
  for (final item in activeItems) {
    final route = (item.dose.route.isEmpty ? 'oral' : item.dose.route)
        .toLowerCase();
    if ((item.drug.depotModel && (route == 'injection' || route == 'sc')) ||
        route == 'patchapply' ||
        route == 'pellet') {
      anyLongActing = true;
      if ((item.drug.parameters['k1_slow'] ?? 1.0) < 0.003 ||
          route == 'pellet') {
        anyUltraLong = true;
      }
    } else {
      anyFastRoute = true;
    }
    final rp = item.drug.routeParams?[route];
    final hl = rp?['half_life'] ?? item.drug.parameters['half_life'] ?? 0.0;
    final kClear = rp?['k_clear'] ?? item.drug.parameters['k_clear'] ?? 0.0;
    final beta = rp?['beta'] ?? item.drug.parameters['beta'] ?? 0.0;
    final estHalfLife = hl > 0
        ? hl
        : (beta > 0
              ? math.ln2 / beta
              : (kClear > 0 ? math.ln2 / kClear : 0.0));
    if (estHalfLife.isFinite && estHalfLife > maxHalfLifeH) {
      maxHalfLifeH = estHalfLife;
    }
    final ts = item.dose.timestamp;
    if (ts < minT) minT = ts;
    if (ts > maxT) maxT = ts;
  }

  const padBefore = 24.0;
  final basePadAfter = anyUltraLong
      ? 24.0 * 30.0
      : (anyLongActing ? 24.0 * 14.0 : 24.0 * 7.0);
  // Ensure the simulation window extends far enough (~16 half-lives, capped at
  // 45 days) for exponential clearance to reach effectively zero instead of
  // truncating mid-tail.
  final halfLifePad = maxHalfLifeH > 0
      ? math.min(24.0 * 45.0, maxHalfLifeH * 16.0)
      : 0.0;
  final padAfter = math.max(basePadAfter, halfLifePad);
  final startTime = minT - padBefore;
  final endTime = maxT + padAfter;
  final span = math.max(1.0, endTime - startTime);

  final desiredMaxStep = anyFastRoute ? 0.5 : 2.0;
  final rawSteps = (span / desiredMaxStep).ceil();
  final steps = math.min(3000, math.max(400, rawSteps));
  final stepSize = span / (steps - 1);
  final invStep = 1.0 / stepSize;

  final unitFactor = mgPerMlToUnitFactor(displayUnit, molecularWeight);
  final scale = unitFactor / vdMl;

  final kernelCache =
      <
        String,
        ({
          double Function(double tau, double doseMg) evalAmount,
          double maxTau,
        })
      >{};
  final molarCache = <String, double>{};

  ({double Function(double tau, double doseMg) evalAmount, double maxTau})
  getKernel(DrugRecord drug, DoseRecord dose, double wearH) {
    final route = (dose.route.isEmpty ? 'oral' : dose.route).toLowerCase();
    final ex = dose.extras;
    final exKey = ex != null
        ? '${ex.sublingualTier?.id ?? ''}|${ex.sublingualHoldMin ?? ''}|${ex.sublingualTheta ?? ''}|${ex.gelSite?.id ?? ''}|${ex.releaseRateUgDay ?? ''}|$wearH'
        : '|$wearH';
    final cacheKey = '${drug.drugId}::$route::$exKey';
    final cached = kernelCache[cacheKey];
    if (cached != null) return cached;

    final molarFactor = molarCache.putIfAbsent(
      drug.drugId,
      () => _computeMolarFactor(drug, drugsById),
    );
    final alloFactor = drug.allometricWeight
        ? allometricClearanceFactor(weightKg)
        : 1.0;

    final built = _buildDoseKernel(
      drug,
      route,
      molarFactor,
      ex,
      wearH,
      alloFactor,
    );
    kernelCache[cacheKey] = built;
    return built;
  }

  final totalMg = Float64List(steps);

  for (final item in activeItems) {
    final route = (item.dose.route.isEmpty ? 'oral' : item.dose.route)
        .toLowerCase();
    if (route == 'patchremove') continue;

    final doseAmt = item.dose.doseAmount;
    final inUnitLower = item.dose.inputUnit?.toLowerCase() ?? '';
    final releaseRate =
        item.dose.extras?.releaseRateUgDay ??
        (inUnitLower.contains('/d') ? doseAmt * 1000.0 : 0.0);

    final hasPatchRate =
        (route == 'patchapply' || route == 'pellet') && releaseRate > 0;
    final hasPelletDefault =
        route == 'pellet' &&
        (item.drug.parameters['default_rate_mg_h'] ?? 0) > 0;
    if (doseAmt <= 0 && !hasPatchRate && !hasPelletDefault) continue;

    final rp = item.drug.routeParams?[route];
    final defaultRateMgH =
        rp?['default_rate_mg_h'] ??
        item.drug.parameters['default_rate_mg_h'] ??
        0.0;
    final exhaustionWearH =
        route == 'pellet' &&
            releaseRate <= 0 &&
            defaultRateMgH > 0 &&
            doseAmt > 0
        ? doseAmt / defaultRateMgH
        : 0.0;
    final wearH =
        patchWearMap[item.dose.doseId] ??
        item.dose.extras?.patchWearH ??
        (exhaustionWearH > 0 ? exhaustionWearH : null) ??
        rp?['default_wear_h'] ??
        (route == 'patchapply' ? 84.0 : (route == 'pellet' ? 2160.0 : 0.0));

    final normalizedDose = releaseRate > 0
        ? DoseRecord(
            doseId: item.dose.doseId,
            drugId: item.dose.drugId,
            doseAmount: item.dose.doseAmount,
            timestamp: item.dose.timestamp,
            route: item.dose.route,
            inputUnit: item.dose.inputUnit,
            extras: (item.dose.extras ?? const DoseExtras()).copyWith(
              releaseRateUgDay: releaseRate,
            ),
          )
        : item.dose;

    final kernel = getKernel(item.drug, normalizedDose, wearH);
    if (kernel.maxTau <= 0) continue;

    final t0 = item.dose.timestamp;
    final iStart = math.max(0, ((t0 - startTime) * invStep).ceil());
    final iEnd = math.min(
      steps - 1,
      ((t0 + kernel.maxTau - startTime) * invStep).floor(),
    );

    for (var i = iStart; i <= iEnd; i++) {
      final tau = startTime + i * stepSize - t0;
      if (tau >= 0) {
        totalMg[i] += kernel.evalAmount(tau, doseAmt);
      }
    }
  }

  final timeH = List<double>.generate(steps, (i) => startTime + i * stepSize);
  final concentrations = List<double>.generate(
    steps,
    (i) => totalMg[i] * scale,
  );

  return SimulationOutput(
    timeH: timeH,
    concentrations: concentrations,
    drugName: drugName,
    zhName: zhName,
    groupId: groupId,
    displayUnit: displayUnit,
    molecularWeight: molecularWeight,
  );
}

({double Function(double tau, double doseMg) evalAmount, double maxTau})
_buildDoseKernel(
  DrugRecord drug,
  String route,
  double molarFactor,
  DoseExtras? extras,
  double wearH,
  double alloFactor,
) {
  if (route == 'patchremove' ||
      drug.trackedOnly ||
      drug.modelType == ModelType.trackedOnly) {
    return (evalAmount: (_, _) => 0.0, maxTau: 0.0);
  }

  final routeOverride = drug.routeParams?[route];
  final mergedParams = routeOverride != null
      ? {...drug.parameters, ...routeOverride}
      : drug.parameters;

  double horizonFromRate(double minRate, [double floorH = 168.0]) {
    if (!minRate.isFinite || minRate <= 0) return 24.0 * 60.0;
    return math.max(floorH, math.min(24.0 * 240.0, 16.0 / minRate));
  }

  if (route == 'patchapply' ||
      route == 'pellet' ||
      routeOverride?['zero_order_patch'] == 1 ||
      drug.modelType == ModelType.zeroOrderPatch) {
    final baseK3 = mergedParams['k_clear'] ?? 0.41;
    final k3 = baseK3 * alloFactor;
    final rateUgDay = extras?.releaseRateUgDay ?? 0.0;
    final safeWear = wearH > 0
        ? wearH
        : (mergedParams['default_wear_h'] ?? 84.0);
    final isPellet = route == 'pellet';
    final explicitRouteBio = routeOverride?['bioavailability'];
    final rawKSkin = mergedParams['k_skin'];
    final rawSkinHl = mergedParams['skin_depot_half_life'];
    final effectiveKSkin = (rawKSkin != null && rawKSkin.isFinite && rawKSkin >= 0)
        ? rawKSkin
        : ((rawSkinHl != null && rawSkinHl.isFinite && rawSkinHl > 0)
              ? math.ln2 / rawSkinHl
              : (isPellet ? 0.0 : kDefaultPatchKSkin));
    final minTailRate = [
      k3,
      if (effectiveKSkin > 0) effectiveKSkin,
      if (mergedParams['patch_k1'] != null && mergedParams['patch_k1']! > 0)
        mergedParams['patch_k1']!,
    ].reduce(math.min);
    return (
      evalAmount: (tau, doseMg) => patchOrPelletAmount(
        tau,
        doseMg,
        mergedParams,
        molarFactor,
        safeWear,
        rateUgDay,
        k3,
        routeBioavailability: explicitRouteBio,
        isPellet: isPellet,
      ),
      maxTau: safeWear + horizonFromRate(minTailRate, 72.0),
    );
  }

  if (route == 'sublingual' && routeOverride?['sublingual_dual'] == 1) {
    final k3 =
        (mergedParams['k_clear'] ?? drug.parameters['k_clear'] ?? 0.41) *
        alloFactor;
    final oralK2 = mergedParams['oral_k2'];
    final slowRates = [
      mergedParams['oral_ka'] ?? 0.32,
      (oralK2 != null && oralK2 > 0) ? oralK2 : double.infinity,
      k3,
    ];
    return (
      evalAmount: (tau, doseMg) => sublingualDualAmount(
        tau,
        doseMg,
        mergedParams,
        molarFactor,
        extras,
        k3,
      ),
      maxTau: horizonFromRate(slowRates.reduce(math.min), 24.0 * 7),
    );
  }

  if (route == 'gel' && mergedParams['gel_arm'] != null) {
    final ka = mergedParams['ka'] ?? 0.0193;
    final k3 = (mergedParams['k_clear'] ?? 0.41) * alloFactor;
    final f = gelSiteBioavailability(mergedParams, extras) * molarFactor;
    return (
      evalAmount: (tau, doseMg) => stable2StepAmount(tau, doseMg, f, ka, k3),
      maxTau: horizonFromRate(math.min(ka, k3), 24.0 * 7),
    );
  }

  if (route == 'intravenous' || mergedParams['iv_bolus'] == 1) {
    final hl = mergedParams['half_life'] ?? 0.0;
    final ke =
        (hl > 0 ? math.ln2 / hl : (mergedParams['k_clear'] ?? 0.41)) *
        alloFactor;
    final f = (mergedParams['bioavailability'] ?? 1.0) * molarFactor;
    return (
      evalAmount: (tau, doseMg) => ivBolusAmount(tau, doseMg, ke, f),
      maxTau: horizonFromRate(ke, 24.0 * 7),
    );
  }

  if (drug.depotModel) {
    if (route == 'injection' || route == 'sc') {
      final k1Scale = route == 'sc'
          ? (routeOverride?['sc_k1_scale'] ?? 0.5)
          : 1.0;
      final k3 =
          (mergedParams['depot_clearance'] ??
              mergedParams['k_clear'] ??
              0.041) *
          alloFactor;
      final candidates = <double>[
        if (mergedParams['k1_fast'] != null && mergedParams['k1_fast']! > 0)
          mergedParams['k1_fast']! * k1Scale,
        if (mergedParams['k1_slow'] != null && mergedParams['k1_slow']! > 0)
          mergedParams['k1_slow']! * k1Scale,
        if (mergedParams['hydrolysis_k2'] != null &&
            mergedParams['hydrolysis_k2']! > 0)
          mergedParams['hydrolysis_k2']!,
        if (k3 > 0) k3,
      ];
      final minRate = candidates.isNotEmpty
          ? candidates.reduce(math.min)
          : 0.005;
      return (
        evalAmount: (tau, doseMg) => depotInjectionAmount(
          tau,
          doseMg,
          mergedParams,
          molarFactor,
          k3Override: k3,
          k1Scale: k1Scale,
        ),
        maxTau: horizonFromRate(minRate, 24.0 * 21),
      );
    }

    if (route == 'oral') {
      final k3 =
          (mergedParams['oral_ke'] ?? mergedParams['k_clear'] ?? 0.41) *
          alloFactor;
      final oralK2 = mergedParams['oral_k2'];
      final rates = [
        mergedParams['oral_ka'] ?? mergedParams['ka'] ?? 0.32,
        (oralK2 != null && oralK2 > 0) ? oralK2 : double.infinity,
        k3,
      ];
      return (
        evalAmount: (tau, doseMg) => depotOralAmount(
          tau,
          doseMg,
          mergedParams,
          molarFactor,
          k3Override: k3,
        ),
        maxTau: horizonFromRate(rates.reduce(math.min), 24.0 * 7),
      );
    }

    if (routeOverride != null) {
      final scaledParams = _withAllometricKe(mergedParams, alloFactor);
      final model = createOneCompartment(scaledParams);
      final minRate = math.min(
        model.ka > 0 ? model.ka : double.infinity,
        model.ke > 0 ? model.ke : double.infinity,
      );
      return (
        evalAmount: (tau, doseMg) =>
            oneCompartmentAmount(tau, doseMg * molarFactor, model),
        maxTau: horizonFromRate(minRate, 24.0 * 7),
      );
    }

    final k3 =
        (mergedParams['oral_ke'] ?? mergedParams['k_clear'] ?? 0.41) *
        alloFactor;
    return (
      evalAmount: (tau, doseMg) => depotOralAmount(
        tau,
        doseMg,
        mergedParams,
        molarFactor,
        k3Override: k3,
      ),
      maxTau: horizonFromRate(
        math.min(mergedParams['oral_ka'] ?? 0.32, k3),
        24.0 * 7,
      ),
    );
  }

  if (route == 'oral' && (mergedParams['oral_k2'] ?? 0) > 0) {
    final k3 =
        (mergedParams['oral_ke'] ?? mergedParams['k_clear'] ?? 0.41) *
        alloFactor;
    return (
      evalAmount: (tau, doseMg) => depotOralAmount(
        tau,
        doseMg,
        mergedParams,
        molarFactor,
        k3Override: k3,
      ),
      maxTau: horizonFromRate(
        math.min(
          math.min(mergedParams['oral_ka'] ?? 0.32, mergedParams['oral_k2']!),
          k3,
        ),
        24.0 * 7,
      ),
    );
  }

  if (drug.modelType == ModelType.biExponential) {
    final hl = mergedParams['half_life'] ?? 0.0;
    final beta =
        mergedParams['beta'] ?? (hl > 0 ? math.ln2 / hl : math.ln2 / 43.9);
    final minRate = math.min(
      math.min(mergedParams['ka'] ?? 0.5, mergedParams['alpha'] ?? 0.25),
      beta,
    );
    return (
      evalAmount: (tau, doseMg) =>
          biExponentialAmount(tau, doseMg, mergedParams, molarFactor),
      maxTau: horizonFromRate(minRate, 24.0 * 7),
    );
  }

  if (drug.modelType == ModelType.twoCompartment) {
    final model = createTwoCompartment(
      _withAllometricKe(mergedParams, alloFactor),
    );
    final minRate = math.min(
      math.min(
        model.ka > 0 ? model.ka : double.infinity,
        model.alpha > 0 ? model.alpha : double.infinity,
      ),
      model.beta > 0 ? model.beta : double.infinity,
    );
    return (
      evalAmount: (tau, doseMg) =>
          twoCompartmentAmount(tau, doseMg * molarFactor, model),
      maxTau: horizonFromRate(minRate, 24.0 * 7),
    );
  }

  final model = createOneCompartment(
    _withAllometricKe(mergedParams, alloFactor),
  );
  final minRate = math.min(
    model.ka > 0 ? model.ka : double.infinity,
    model.ke > 0 ? model.ke : double.infinity,
  );
  return (
    evalAmount: (tau, doseMg) =>
        oneCompartmentAmount(tau, doseMg * molarFactor, model),
    maxTau: horizonFromRate(minRate, 24.0 * 7),
  );
}

Map<String, double> _withAllometricKe(
  Map<String, double> params,
  double alloFactor,
) {
  if ((alloFactor - 1.0).abs() < 1e-9) return params;
  final out = Map<String, double>.from(params);
  if ((out['half_life'] ?? 0) > 0) {
    out['half_life'] = out['half_life']! / alloFactor;
  }
  if ((out['k_clear'] ?? 0) > 0) {
    out['k_clear'] = out['k_clear']! * alloFactor;
  }
  return out;
}
