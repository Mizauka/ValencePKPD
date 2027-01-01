import 'dart:math' as math;
import 'dart:typed_data';

import 'calibration.dart';
import 'pd/effect_curve.dart';
import 'pd/mechanistic_cyp_and_depression.dart';
import 'physiology.dart';
import 'pk/depot.dart';
import 'pk/formulation_and_saturable.dart';
import 'pk/math.dart';
import 'pk/one_comp.dart';
import 'pk/special.dart';
import 'pk/two_comp.dart';
import 'types.dart';
import 'units.dart';

export 'pk/formulation_and_saturable.dart';

/// Resolves the canonical simulation group key for [drug].
String resolveDrugGroupId(DrugRecord drug) =>
    drug.groupId.isNotEmpty ? drug.groupId : drug.drugId;

/// Pure, stateless, isolate-safe pharmacokinetic simulation kernel.
///
/// Accepts plain immutable inputs ([doses], [drugsById], [weightKg], and
/// optional [physiology] with height/BMI/body fat) and computes plasma
/// concentration curves grouped by active moiety. Pass [onlyGroupIds] to
/// recompute solely a dirty subset of substance groups without repeating work
/// for untouched curves.
///
/// When [enableDynamicCypModulation] is `true` (default) and multiple active
/// drugs carry overlapping `cyp_roles` (§30.17), automatically computes
/// time-resolved enzyme inhibition/induction `clMult(t)` and `prodrugActMult(t)`
/// and re-integrates modulated substrate curves.
List<SimulationOutput> simulatePk({
  required List<DoseRecord> doses,
  required Map<String, DrugRecord> drugsById,
  double? weightKg,
  UserPhysiology? physiology,
  bool excludeEffectDrugs = false,
  Set<String>? onlyGroupIds,
  bool enableDynamicCypModulation = true,
}) {
  final effectiveWeight = weightKg ?? physiology?.safeWeightKg ?? 0.0;
  if (doses.isEmpty || !effectiveWeight.isFinite || effectiveWeight <= 0) {
    return const [];
  }
  if (onlyGroupIds != null && onlyGroupIds.isEmpty) return const [];

  final effectivePhys = physiology != null
      ? ((weightKg != null && (physiology.weightKg - weightKg).abs() > 1e-9)
            ? physiology.copyWith(weightKg: effectiveWeight)
            : physiology)
      : UserPhysiology.fromWeight(effectiveWeight);

  final grouped = <String, List<({DoseRecord dose, DrugRecord drug})>>{};
  var anyCypRoles = false;
  for (final dose in doses) {
    // Alias entries (brand/salt/prodrug duplicates) simulate on their canonical
    // record so historical doses merge, while preserving the dosed salt/prodrug
    // molar equivalence factor (§30.14, e.g. Li2CO3 -> Li+, sodium oxybate -> GHB,
    // clorazepate dipotassium -> clorazepate).
    final origDrug = drugsById[dose.drugId];
    final drug = resolveAlias(dose.drugId, drugsById);
    if (drug == null) continue;
    if (excludeEffectDrugs && isEffectJournalDrug(drug)) continue;
    final gid = resolveDrugGroupId(drug);
    if (onlyGroupIds != null && !onlyGroupIds.contains(gid)) continue;
    if (drug.cypRoles.isNotEmpty) anyCypRoles = true;
    var effectiveDose = dose;
    if (origDrug != null &&
        origDrug.drugId != drug.drugId &&
        dose.doseAmount > 0) {
      final aliasScale = _computeAliasDoseEquivalenceScale(
        origDrug: origDrug,
        canonicalDrug: drug,
        drugsById: drugsById,
      );
      if ((aliasScale - 1.0).abs() > 1e-9) {
        effectiveDose = DoseRecord(
          doseId: dose.doseId,
          drugId: dose.drugId,
          doseAmount: dose.doseAmount * aliasScale,
          timestamp: dose.timestamp,
          route: dose.route,
          inputUnit: dose.inputUnit,
          extras: dose.extras,
          memberId: dose.memberId,
        );
      }
    }
    grouped.putIfAbsent(gid, () => []).add((dose: effectiveDose, drug: drug));
  }

  final sortedKeys = grouped.keys.toList()..sort();
  final results = <SimulationOutput>[];
  for (final key in sortedKeys) {
    final out = _simulateGroup(
      groupId: key,
      items: grouped[key]!,
      drugsById: drugsById,
      physiology: effectivePhys,
    );
    if (out != null) results.add(out);
  }

  if (!enableDynamicCypModulation || !anyCypRoles || results.length < 2) {
    return results;
  }

  final cypMod = computeDynamicCypModulation(
    baselineSims: results,
    drugsById: drugsById,
    weightKg: effectiveWeight,
  );
  if (cypMod == null || !cypMod.hasAnyModulation) {
    return results;
  }

  final modulatedResults = <SimulationOutput>[];
  for (var i = 0; i < results.length; i++) {
    final base = results[i];
    if (!cypMod.clMultByGroupId.containsKey(base.groupId) &&
        !cypMod.prodrugActMultByGroupId.containsKey(base.groupId)) {
      modulatedResults.add(base);
      continue;
    }
    final modOut = _simulateGroup(
      groupId: base.groupId,
      items: grouped[base.groupId]!,
      drugsById: drugsById,
      physiology: effectivePhys,
      cypModulation: cypMod,
    );
    modulatedResults.add(modOut ?? base);
  }
  return modulatedResults;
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
  double clMultiplier, {
  bool halfLifeApparent = false,
}) {
  final out = Map<String, double>.from(params);
  // An apparent (flip-flop / release-limited) half-life is not systemic
  // elimination: MAP clearance scaling must not move it, otherwise the fit
  // would read a release rate as identified clearance. Explicit systemic
  // rates below (k_clear, depot_clearance, ...) still scale.
  final hl = out['half_life'];
  if (!halfLifeApparent && hl != null && hl > 0) {
    out['half_life'] = hl / clMultiplier;
  }
  final kClear = out['k_clear'];
  if (kClear != null && kClear > 0) {
    out['k_clear'] = kClear * clMultiplier;
  }
  final depotCl = out['depot_clearance'];
  if (depotCl != null && depotCl > 0) {
    out['depot_clearance'] = depotCl * clMultiplier;
  }
  final oralKe = out['oral_ke'];
  if (oralKe != null && oralKe > 0) {
    out['oral_ke'] = oralKe * clMultiplier;
  }
  // Note: no route-specific elimination scaling (e.g. a legacy `sl_k_elim`):
  // systemic clearance is route-independent (see sublingualDualAmount).
  // Two-compartment distribution rates scale homogeneously with the terminal
  // rate (half_life above): scaling betaTarget alone while holding k21 fixed
  // would drive betaTarget toward/past k21, where the derived k10 diverges
  // and then degrades to one compartment. Homogeneous scaling preserves the
  // k21 / betaTarget ratio (and AUC = F*Dose/CL scaling) at every MAP step,
  // so MAP can never manufacture a betaTargetUnreachable degradation that
  // was absent at baseline.
  for (final key in const ['k12', 'k21']) {
    final v = out[key];
    if (v != null && v > 0) {
      out[key] = v * clMultiplier;
    }
  }
  final k3 = out['k3'];
  if (k3 != null && k3 > 0) {
    out['k3'] = k3 * clMultiplier;
  }
  final k10 = out['k10'];
  if (k10 != null && k10 > 0) {
    out['k10'] = k10 * clMultiplier;
  }
  // `beta` scales unconditionally: the two-compartment k10 path ignores
  // a stated beta (it derives its own), while the bi-exponential path
  // reads beta directly even when k10 is present for its AUC weight
  // derivation — gating beta scaling on k10's absence left that path's
  // terminal slope unmoved by MAP.
  final beta = out['beta'];
  if (beta != null && beta > 0) {
    out['beta'] = beta * clMultiplier;
  }
  // Widmark ethanol elimination is Michaelis-Menten: clearance scaling
  // moves Vmax (mg/dL/h); Km is a concentration and does not scale.
  final widmarkVmax = out['widmark_vmax_mg_dl_h'];
  if (widmarkVmax != null && widmarkVmax > 0) {
    out['widmark_vmax_mg_dl_h'] = widmarkVmax * clMultiplier;
  }
  final alpha = out['alpha'];
  if (alpha != null && alpha > 0) {
    out['alpha'] = alpha * clMultiplier;
  }
  final clTotal = out['cl_l_per_h'];
  if (clTotal != null && clTotal > 0) {
    out['cl_l_per_h'] = clTotal * clMultiplier;
  }
  final clPerKg = out['cl_per_kg'];
  if (clPerKg != null && clPerKg > 0) {
    out['cl_per_kg'] = clPerKg * clMultiplier;
  }
  return out;
}

/// Returns [drug] with every systemic clearance parameter scaled by
/// [clMultiplier] (the MAP clearance step): half-life, `k_clear`/`k10`/
/// `beta`/`alpha`, distribution rates, depot/oral elimination, CL
/// totals, Widmark `Vmax`, saturable `Vmax`, and the active metabolite's
/// half-life. Apparent half-lives, `Km`, absorption/release rates, tiers and
/// their markers, `vd_basis`, and estimated-parameter flags are preserved.
DrugRecord scaleDrugClearance(DrugRecord drug, double clMultiplier) {
  final scaledRouteParams = drug.routeParams == null
      ? null
      : {
          for (final entry in drug.routeParams!.entries)
            entry.key: _scaleClearanceParamMap(
              entry.value,
              clMultiplier,
              halfLifeApparent: drug.isHalfLifeApparentForRoute(entry.key),
            ),
        };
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
    parameters: _scaleClearanceParamMap(
      drug.parameters,
      clMultiplier,
      halfLifeApparent: drug.halfLifeApparent,
    ),
    routeParams: scaledRouteParams,
    durationPhases: drug.durationPhases,
    dosageTiers: drug.dosageTiers,
    routeDosageTiers: drug.routeDosageTiers,
    // Tier markers must survive MAP rebuilding: dropping them made a
    // scaled record lose its explicit no-tiers declaration and fall
    // back to synthesized tiers.
    tiersNotApplicable: drug.tiersNotApplicable,
    tiersStatus: drug.tiersStatus,
    // The active metabolite's elimination is clearance too: its
    // half-life scales inversely with the MAP multiplier, like the
    // parent's. (Formation follows the parent pole, already scaled.)
    activeMetabolite: drug.activeMetabolite?.copyWith(
      halfLife: drug.activeMetabolite!.halfLife / clMultiplier,
    ),
    ddiWashoutH: drug.ddiWashoutH,
    vdScalingMode: drug.vdScalingMode,
    logP: drug.logP,
    releaseProfile: drug.releaseProfile,
    mealLagScale: drug.mealLagScale,
    saturableKinetics: drug.saturableKinetics?.copyWith(
      vmaxMgHKg: drug.saturableKinetics!.vmaxMgHKg * clMultiplier,
      parentRenalKe: drug.saturableKinetics!.parentRenalKe * clMultiplier,
    ),
    cypRoles: drug.cypRoles,
    toleranceModel: drug.toleranceModel,
    sleepPharmacology: drug.sleepPharmacology,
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
  double? weightKg,
  UserPhysiology? physiology,
  required String groupId,
  required List<LabResult> labResults,
  IndividualPkMapParams params = kDefaultIndividualPkMapParams,
}) {
  final effectiveWeight = weightKg ?? physiology?.safeWeightKg ?? 0.0;
  if (doses.isEmpty ||
      labResults.isEmpty ||
      !effectiveWeight.isFinite ||
      effectiveWeight <= 0) {
    return null;
  }

  final baselineList = simulatePk(
    doses: doses,
    drugsById: drugsById,
    weightKg: effectiveWeight,
    physiology: physiology,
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
            ? scaleDrugClearance(entry.value, clMult)
            : entry.value,
    };
    final out = simulatePk(
      doses: doses,
      drugsById: scaledDrugs,
      weightKg: effectiveWeight,
      physiology: physiology,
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
  final calibratedMet = bestSim.metaboliteConcentrations == null
      ? null
      : [
          for (final c in bestSim.metaboliteConcentrations!)
            c > 0 && c.isFinite ? c * fit.fvMultiplier : 0.0,
        ];
  final calibratedEff = bestSim.effectConcentrations == null
      ? null
      : [
          for (final c in bestSim.effectConcentrations!)
            c > 0 && c.isFinite ? c * fit.fvMultiplier : 0.0,
        ];
  return IndividualPkMapEstimate(
    clMultiplier: fit.clMultiplier,
    fvMultiplier: fit.fvMultiplier,
    etaCl: fit.etaCl,
    etaFv: fit.etaFv,
    usedObsCount: fit.usedObsCount,
    objectiveValue: fit.objectiveValue,
    betaTargetUnreachable: bestSim.betaTargetUnreachable,
    betaTargetNearSingular: bestSim.betaTargetNearSingular,
    halfLifeApparent: bestSim.halfLifeApparent,
    calibratedOutput: SimulationOutput(
      timeH: bestSim.timeH,
      concentrations: calibratedConc,
      drugName: bestSim.drugName,
      zhName: bestSim.zhName,
      groupId: bestSim.groupId,
      displayUnit: bestSim.displayUnit,
      molecularWeight: bestSim.molecularWeight,
      metaboliteConcentrations: calibratedMet,
      effectConcentrations: calibratedEff,
      activeMetaboliteName: bestSim.activeMetaboliteName,
      betaTargetUnreachable: bestSim.betaTargetUnreachable,
      betaTargetNearSingular: bestSim.betaTargetNearSingular,
      halfLifeApparent: bestSim.halfLifeApparent,
    ),
  );
}

DrugRecord? _findDeterministicGroupParent(
  String groupId,
  Map<String, DrugRecord> drugsById,
) {
  if (groupId.isEmpty) return null;
  final candidates = <DrugRecord>[];
  for (final drug in drugsById.values) {
    if (drug.groupId == groupId && !drug.trackedOnly) {
      candidates.add(drug);
    }
  }
  if (candidates.isEmpty) return null;

  // 1. Explicit `is_parent: true` marker always wins (tie-break by drugId).
  final explicit = candidates.where((d) => d.isParent).toList()
    ..sort((a, b) => a.drugId.compareTo(b.drugId));
  if (explicit.isNotEmpty) return explicit.first;

  // 2. Otherwise pick the non-depot member with the lowest positive MW
  //    (free base/acid parent is lighter than salts/esters), breaking ties
  //    deterministically by drugId instead of Map insertion order.
  final nonDepot = candidates.where((d) => !d.depotModel).toList();
  if (nonDepot.isNotEmpty) {
    nonDepot.sort((a, b) {
      final mwA = a.molecularWeight > 0 ? a.molecularWeight : double.infinity;
      final mwB = b.molecularWeight > 0 ? b.molecularWeight : double.infinity;
      final cmp = mwA.compareTo(mwB);
      if (cmp != 0) return cmp;
      return a.drugId.compareTo(b.drugId);
    });
    return nonDepot.first;
  }
  return null;
}

double _computeMolarFactor(
  DrugRecord drug,
  Map<String, DrugRecord> drugsById,
) {
  final eq = drug.parameters['equivalence_factor'];
  if (eq != null && eq > 0) return eq;
  if (drug.groupId.isEmpty || drug.molecularWeight <= 0) return 1.0;

  final parent = _findDeterministicGroupParent(drug.groupId, drugsById);
  if (parent == null ||
      parent.drugId == drug.drugId ||
      parent.molecularWeight <= 0) {
    return 1.0;
  }
  final stoich = drug.parameters['molar_stoichiometry'];
  final mult = (stoich != null && stoich.isFinite && stoich > 0) ? stoich : 1.0;
  return (parent.molecularWeight * mult) / drug.molecularWeight;
}

double _computeAliasDoseEquivalenceScale({
  required DrugRecord origDrug,
  required DrugRecord canonicalDrug,
  required Map<String, DrugRecord> drugsById,
}) {
  final canonYield = _computeMolarFactor(canonicalDrug, drugsById);
  final safeCanonYield =
      (canonYield.isFinite && canonYield > 0) ? canonYield : 1.0;
  final origEq = origDrug.parameters['equivalence_factor'];
  if (origEq != null && origEq.isFinite && origEq > 0) {
    return origEq / safeCanonYield;
  }
  if (origDrug.molecularWeight > 0 && canonicalDrug.molecularWeight > 0) {
    final origStoich = origDrug.parameters['molar_stoichiometry'];
    final canonStoich = canonicalDrug.parameters['molar_stoichiometry'];
    final multOrig =
        (origStoich != null && origStoich.isFinite && origStoich > 0)
            ? origStoich
            : 1.0;
    final multCanon =
        (canonStoich != null && canonStoich.isFinite && canonStoich > 0)
            ? canonStoich
            : 1.0;
    return (canonicalDrug.molecularWeight * multOrig) /
        (origDrug.molecularWeight * multCanon);
  }
  return 1.0;
}

DrugRecord _resolveGroupParent(
  String groupId,
  List<({DoseRecord dose, DrugRecord drug})> items,
  Map<String, DrugRecord> drugsById,
) {
  final found = _findDeterministicGroupParent(groupId, drugsById);
  if (found != null) return found;
  return items.first.drug;
}

const int _kMaxAdaptiveGridPoints = 3600;
const int _kMinAdaptiveGridPoints = 400;
const int _kRecentFullDetailEvents = 120;

const List<double> _kFastRouteAnchorOffsets = [
  -0.02,
  0.0,
  0.02,
  0.06,
  0.12,
  0.25,
  0.5,
  1.0,
  1.75,
  3.0,
  6.0,
  12.0,
];

const List<double> _kStandardRouteAnchorOffsets = [
  -0.02,
  0.0,
  0.15,
  0.4,
  0.85,
  1.5,
  2.5,
  4.5,
  8.0,
  16.0,
];

const List<double> _kDepotInjectionAnchorOffsets = [
  -0.02,
  0.0,
  0.5,
  2.0,
  6.0,
  18.0,
  48.0,
  120.0,
];

const List<double> _kPatchApplyAnchorOffsets = [
  -0.02,
  0.0,
  0.25,
  1.0,
  3.0,
  8.0,
  24.0,
];

const List<double> _kPatchRemoveAnchorOffsets = [
  -0.05,
  0.0,
  0.25,
  0.75,
  1.5,
  3.0,
  6.0,
  12.0,
  24.0,
];

const List<double> _kAlcoholAnchorOffsets = [
  -0.02,
  0.0,
  0.1,
  0.25,
  0.5,
  1.0,
  2.0,
  4.0,
  8.0,
];

bool _isFastPeakRoute(String route, DrugRecord drug) {
  if (drug.depotModel && (route == 'injection' || route == 'sc' || route == 'im')) {
    return false;
  }
  switch (route) {
    case 'iv':
    case 'intravenous':
    case 'sublingual':
    case 'buccal':
    case 'insufflated':
    case 'snorted':
    case 'inhaled':
    case 'smoked':
    case 'vaped':
    case 'rectal':
    case 'im':
    case 'sc':
    case 'injection':
      return true;
    default:
      return false;
  }
}

int _lowerBound(List<double> sorted, double target) {
  var lo = 0;
  var hi = sorted.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (sorted[mid] < target) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo;
}

int _upperBound(List<double> sorted, double target) {
  var lo = 0;
  var hi = sorted.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (sorted[mid] <= target) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo;
}

/// Builds a strictly increasing adaptive time grid combining a sparse
/// background lattice over `[startTime, endTime]` with dense local anchors
/// around dosing and removal events, while staying within a bounded point
/// budget for multi-year high-frequency timelines.
List<double> _buildAdaptiveTimeGrid({
  required double startTime,
  required double endTime,
  required double desiredMaxBgStep,
  required List<({double timeH, List<double> offsets, double coarsePeakOffset})>
      anchorEvents,
}) {
  final span = math.max(1.0, endTime - startTime);
  final bgMax = anchorEvents.isEmpty ? 2000 : 1400;
  final rawBg = (span / math.max(0.05, desiredMaxBgStep)).ceil() + 1;
  final bgSteps = math.min(bgMax, math.max(_kMinAdaptiveGridPoints, rawBg));
  final bgStep = span / (bgSteps - 1);

  final points = <double>[
    for (var i = 0; i < bgSteps; i++) startTime + i * bgStep,
  ];

  if (anchorEvents.isNotEmpty) {
    final sortedEvents = [...anchorEvents]
      ..sort((a, b) => a.timeH.compareTo(b.timeH));
    final anchorBudget = math.max(0, _kMaxAdaptiveGridPoints - bgSteps);

    void addClamped(double t) {
      if (t >= startTime && t <= endTime) {
        points.add(t);
      }
    }

    final totalEvents = sortedEvents.length;
    final fullDetailStart = math.max(0, totalEvents - _kRecentFullDetailEvents);

    var usedBudget = 0;
    // Always grant full-resolution local anchors to the most recent events.
    for (var idx = fullDetailStart; idx < totalEvents; idx++) {
      final ev = sortedEvents[idx];
      for (final off in ev.offsets) {
        if (usedBudget >= anchorBudget) break;
        addClamped(ev.timeH + off);
        usedBudget++;
      }
    }

    // Distribute remaining anchor budget across older historical events.
    final olderCount = fullDetailStart;
    final remainingBudget = anchorBudget - usedBudget;
    if (olderCount > 0 && remainingBudget > 0) {
      final ptsPerEvent = remainingBudget >= olderCount * 2 ? 2 : 1;
      final stride = math.max(
        1,
        (olderCount * ptsPerEvent / remainingBudget).ceil(),
      );
      for (var idx = 0; idx < olderCount; idx += stride) {
        final ev = sortedEvents[idx];
        addClamped(ev.timeH);
        if (ptsPerEvent >= 2 && ev.coarsePeakOffset > 0) {
          addClamped(ev.timeH + ev.coarsePeakOffset);
        }
      }
    }
  }

  points.sort();
  final dedupEps = math.max(1e-4, span * 1e-9);
  final out = <double>[];
  for (final t in points) {
    if (out.isEmpty || (t - out.last) >= dedupEps) {
      out.add(t);
    }
  }
  if (out.isEmpty || (endTime - out.last) > 1e-9) {
    out.add(endTime);
  }
  return out;
}

/// Estimates dynamic post-last-dose clearance horizon (hours) for Widmark
/// Michaelis-Menten alcohol kinetics so heavy sessions decay all the way to 0.
double _estimateWidmarkClearanceHorizonH(
  List<DoseRecord> sortedDoses,
  double weightKg,
  Map<String, double> parameters, {
  double? widmarkROverride,
}) {
  final safeWeight = math.max(1.0, weightKg > 0 ? weightKg : 60.0);
  final rawR = parameters['widmark_r'];
  final widmarkR =
      (widmarkROverride != null &&
          widmarkROverride.isFinite &&
          widmarkROverride > 0)
      ? widmarkROverride
      : ((rawR != null && rawR > 0) ? rawR : 0.615);
  final vdDl = widmarkR * safeWeight * 10.0;
  final rawKa = parameters['ka'];
  final ka = (rawKa != null && rawKa > 0) ? rawKa : 2.5;
  final rawVmax = parameters['widmark_vmax_mg_dl_h'];
  final vmax = (rawVmax != null && rawVmax > 0) ? rawVmax : 15.0;
  final rawKm = parameters['widmark_km_mg_dl'];
  final km = (rawKm != null && rawKm > 0) ? rawKm : 5.0;
  final rawBio = parameters['bioavailability'];
  final f = (rawBio != null && rawBio > 0) ? rawBio : 1.0;

  var upperBac = 0.0;
  var prevT = sortedDoses.first.timestamp;
  for (final d in sortedDoses) {
    final dt = math.max(0.0, d.timestamp - prevT);
    // Conservative lower-bound clearance (75% of Vmax) between drinks.
    upperBac = math.max(0.0, upperBac - 0.75 * vmax * dt);
    upperBac += (d.doseAmount * f) / vdDl;
    prevT = d.timestamp;
  }

  // Exact Michaelis-Menten clearance time from upperBac down to 0.05 mg/dL.
  final mmClearH = upperBac > 0.05
      ? (upperBac + km * math.log(math.max(1.0, upperBac / 0.05))) / vmax
      : 0.0;
  final absorptionTailH = 8.0 / ka;
  final dynamicTail = mmClearH + absorptionTailH + 6.0;
  return dynamicTail.clamp(36.0, 24.0 * 14.0);
}

/// Per-dose amount kernel plus diagnostics raised while building it.
typedef _DoseKernel = ({
  double Function(double tau, double doseMg) evalAmount,
  double maxTau,
  bool betaTargetUnreachable,
  bool betaTargetNearSingular,
});

SimulationOutput? _simulateGroup({
  required String groupId,
  required List<({DoseRecord dose, DrugRecord drug})> items,
  required Map<String, DrugRecord> drugsById,
  required UserPhysiology physiology,
  DynamicCypModulationProfile? cypModulation,
}) {
  if (items.isEmpty) return null;
  final weightKg = physiology.safeWeightKg;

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
    final widmarkDoses = <DoseRecord>[];
    for (final item in activeItems) {
      if (item.dose.doseAmount <= 0) continue;
      widmarkDoses.add(item.dose);
    }
    if (widmarkDoses.isEmpty) return null;
    widmarkDoses.sort((a, b) => a.timestamp.compareTo(b.timestamp));

    final rawR = parent.parameters['widmark_r'];
    final baseR = (rawR != null && rawR > 0) ? rawR : 0.615;
    final effectiveWidmarkR = physiology.effectiveWidmarkR(baseR: baseR);

    final startTime = widmarkDoses.first.timestamp - 6.0;
    final clearanceTailH = _estimateWidmarkClearanceHorizonH(
      widmarkDoses,
      weightKg,
      parent.parameters,
      widmarkROverride: effectiveWidmarkR,
    );
    final endTime = widmarkDoses.last.timestamp + clearanceTailH;
    final timeH = _buildAdaptiveTimeGrid(
      startTime: startTime,
      endTime: endTime,
      desiredMaxBgStep: 0.25,
      anchorEvents: [
        for (final d in widmarkDoses)
          (
            timeH: d.timestamp,
            offsets: _kAlcoholAnchorOffsets,
            coarsePeakOffset: 0.75,
          ),
      ],
    );
    final rawConcMgDl = simulateWidmarkAlcohol(
      timeH,
      widmarkDoses,
      weightKg,
      parent.parameters,
      widmarkROverride: effectiveWidmarkR,
    );
    final resolvedUnit = displayUnit.isNotEmpty ? displayUnit : 'mg/dL';
    // Strict: an unrecognized displayUnit (or molar unit without MW) throws
    // instead of silently labelling mg/dL values with the wrong unit.
    final unitFactor = normalizeUnitKey(resolvedUnit) == 'mg/dl'
        ? 1.0
        : convertConcentration(1.0, 'mg/dL', resolvedUnit, molecularWeight);
    final concentrations = (unitFactor - 1.0).abs() > 1e-12
        ? [for (final c in rawConcMgDl) c * unitFactor]
        : rawConcMgDl;
    return SimulationOutput(
      timeH: timeH,
      concentrations: concentrations,
      drugName: drugName,
      zhName: zhName,
      groupId: groupId,
      displayUnit: resolvedUnit,
      molecularWeight: molecularWeight,
    );
  }

  final parentBodyComp = resolveDrugBodyCompositionProfile(parent);
  final effectiveVdWeightKg = physiology.effectiveVdWeightKg(parentBodyComp);
  // Restore true Vd when the stated value is apparent Vd/F (see
  // VdBasis): kernels already carry F_route, so dividing by Vd/F as
  // well would count F twice. No vd_basis -> stated value, unchanged.
  final vdPerKg =
      parent.effectiveVdPerKg() ??
      activeItems.first.drug.effectiveVdPerKg() ??
      1.0;
  final vdMl = vdPerKg * effectiveVdWeightKg * 1000.0;
  if (vdMl <= 0) return null;

  double minCypClMult = 1.0;
  if (cypModulation != null) {
    final clArr = cypModulation.clMultByGroupId[groupId];
    if (clArr != null) {
      for (final m in clArr) {
        if (m.isFinite && m > 0 && m < minCypClMult) {
          minCypClMult = m;
        }
      }
    }
  }
  final cypTailStretch = (1.0 / math.max(0.08, minCypClMult)).clamp(1.0, 4.0);

  // General capacity-limited Michaelis-Menten RK4 simulation (§30.16):
  // supports both saturable systemic elimination (phenytoin, GHB) and
  // saturable prodrug bioactivation (codeine -> morphine, LDX -> d-AMPH).
  final saturableSpec =
      parent.saturableKinetics ??
      activeItems
          .map((it) => it.drug.saturableKinetics)
          .whereType<SaturableKineticsSpec>()
          .firstOrNull;
  if (saturableSpec != null) {
    final satDoses =
        <({double effectiveOnsetH, double absorbedParentMg, double ka})>[];
    final anchorEvents =
        <({double timeH, List<double> offsets, double coarsePeakOffset})>[];
    var minOnset = double.infinity;
    var maxOnset = double.negativeInfinity;
    var totalAbsorbedMg = 0.0;
    var minKa = double.infinity;

    for (final item in activeItems) {
      final route = (item.dose.route.isEmpty ? 'oral' : item.dose.route)
          .toLowerCase();
      if (route == 'patchremove' || item.dose.doseAmount <= 0) continue;
      final routeOverride = item.drug.routeParams?[route];
      final mergedParams = routeOverride != null
          ? {...item.drug.parameters, ...routeOverride}
          : item.drug.parameters;
      final molarFactor = _computeMolarFactor(item.drug, drugsById);
      final isIv =
          route == 'intravenous' ||
          route == 'iv' ||
          mergedParams['iv_bolus'] == 1;
      final isParenteralDepot =
          route == 'im' ||
          route == 'intramuscular' ||
          route == 'sc' ||
          route == 'subcutaneous';
      final defaultRouteF = isIv ? 1.0 : (isParenteralDepot ? 0.90 : 1.0);
      final f =
          (isIv
              ? 1.0
              : (mergedParams['bioavailability'] ?? defaultRouteF)) *
          molarFactor;
      if (f <= 0) continue;
      final rawKa = mergedParams['ka'];
      final ka = isIv
          ? 60.0
          : ((rawKa != null && rawKa.isFinite && rawKa > 0) ? rawKa : 1.0);
      if (ka < minKa) minKa = ka;

      final mealLagH = resolveMealOnsetLagH(
        route: route,
        drug: item.drug,
        extras: item.dose.extras,
      );
      final consumptionH = math.max(
        0.0,
        item.dose.extras?.consumptionDurationH ?? 0.0,
      );
      final baseOnset = item.dose.timestamp + mealLagH;
      final absorbedMg = item.dose.doseAmount * f;
      totalAbsorbedMg += absorbedMg;

      if (consumptionH > 1e-4) {
        const subSlices = 6;
        for (var s = 0; s < subSlices; s++) {
          final onset = baseOnset + ((s + 0.5) / subSlices) * consumptionH;
          satDoses.add((
            effectiveOnsetH: onset,
            absorbedParentMg: absorbedMg / subSlices,
            ka: ka,
          ));
          if (onset < minOnset) minOnset = onset;
          if (onset > maxOnset) maxOnset = onset;
        }
      } else {
        satDoses.add((
          effectiveOnsetH: baseOnset,
          absorbedParentMg: absorbedMg,
          ka: ka,
        ));
        if (baseOnset < minOnset) minOnset = baseOnset;
        if (baseOnset > maxOnset) maxOnset = baseOnset;
      }

      anchorEvents.add((
        timeH: baseOnset,
        offsets: isIv ? _kFastRouteAnchorOffsets : _kStandardRouteAnchorOffsets,
        coarsePeakOffset: isIv ? 0.1 : 1.25,
      ));
    }

    if (satDoses.isEmpty || !minOnset.isFinite) return null;
    final metSpec =
        parent.activeMetabolite ??
        activeItems
            .map((it) => it.drug.activeMetabolite)
            .whereType<ActiveMetaboliteSpec>()
            .firstOrNull;
    final alloFactor = physiology.effectiveEliminationRateFactor(
      parentBodyComp,
      allometricWeight: parent.allometricWeight,
    );
    final satTailH =
        estimateSaturableHorizonH(
          totalAbsorbedMg: totalAbsorbedMg,
          spec: saturableSpec,
          effectiveWeightKg: weightKg,
          minKa: minKa.isFinite ? minKa : 1.0,
          metaboliteSpec: metSpec,
          alloFactor: alloFactor,
        ) *
        cypTailStretch;
    final timeH = _buildAdaptiveTimeGrid(
      startTime: minOnset - 24.0,
      endTime: maxOnset + math.min(24.0 * 60.0, satTailH),
      desiredMaxBgStep: 0.5,
      anchorEvents: anchorEvents,
    );
    final satRes = simulateSaturableRk4(
      timeH: timeH,
      doses: satDoses,
      spec: saturableSpec,
      vdParentL: vdMl / 1000.0,
      effectiveWeightKg: weightKg,
      alloFactor: alloFactor,
      metaboliteSpec: metSpec,
      parentMolecularWeight: molecularWeight,
      dynamicClMultAt: cypModulation != null
          ? (t) => cypModulation.clMultAt(groupId, t)
          : null,
      dynamicActMultAt: cypModulation != null
          ? (t) => cypModulation.prodrugActMultAt(groupId, t)
          : null,
    );

    // 1 mg/L = 1e-3 mg/mL.
    final parentUnitPerMgL =
        mgPerMlToUnitFactor(displayUnit, molecularWeight) * 1e-3;
    final steps = timeH.length;

    if (metSpec != null && satRes.metaboliteMgL != null) {
      final metMw =
          (metSpec.molecularWeight != null && metSpec.molecularWeight! > 0)
          ? metSpec.molecularWeight!
          : molecularWeight;
      final metUnitPerMgL = mgPerMlToUnitFactor(displayUnit, metMw) * 1e-3;
      final includeInPk = metSpec.includeInPkSum;
      final potency = metSpec.potencyRatio;

      final concentrations = List<double>.filled(steps, 0.0);
      final metaboliteConcentrations = List<double>.filled(steps, 0.0);
      final effectConcentrations = List<double>.filled(steps, 0.0);
      for (var i = 0; i < steps; i++) {
        final pConc = satRes.parentMgL[i] * parentUnitPerMgL;
        final mConc = satRes.metaboliteMgL![i] * metUnitPerMgL;
        metaboliteConcentrations[i] = mConc;
        concentrations[i] = includeInPk ? (pConc + mConc) : pConc;
        effectConcentrations[i] = pConc + mConc * potency;
      }
      return SimulationOutput(
        timeH: timeH,
        concentrations: concentrations,
        drugName: drugName,
        zhName: zhName,
        groupId: groupId,
        displayUnit: displayUnit,
        molecularWeight: molecularWeight,
        metaboliteConcentrations: metaboliteConcentrations,
        effectConcentrations: effectConcentrations,
        activeMetaboliteName: metSpec.name,
      );
    }

    final concentrations = List<double>.generate(
      steps,
      (i) => satRes.parentMgL[i] * parentUnitPerMgL,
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

  final patchWearMap = pairPatchRemovals(
    activeItems.map((x) => x.dose).toList(),
    (d) {
      final dr = drugsById[d.drugId];
      if (dr == null) return d.drugId;
      return resolveDrugGroupId(dr);
    },
  );

  final kernelCache = <String, _DoseKernel>{};
  final metKernelCache = <String, _DoseKernel?>{};
  final molarCache = <String, double>{};

  _DoseKernel getKernel(DrugRecord drug, DoseRecord dose, double wearH) {
    final route = (dose.route.isEmpty ? 'oral' : dose.route).toLowerCase();
    final ex = dose.extras;
    final exKey = ex != null
        ? '${ex.sublingualTier?.id ?? ''}|${ex.sublingualHoldMin ?? ''}|${ex.sublingualTheta ?? ''}|${ex.gelSite?.id ?? ''}|${ex.releaseRateUgDay ?? ''}|${ex.mealState?.id ?? ''}|${ex.consumptionDurationH ?? ''}|$wearH'
        : '|$wearH';
    final cacheKey = '${drug.drugId}::$route::$exKey';
    final cached = kernelCache[cacheKey];
    if (cached != null) return cached;

    final molarFactor = molarCache.putIfAbsent(
      drug.drugId,
      () => _computeMolarFactor(drug, drugsById),
    );
    // Systemic Vd and elimination rate k_e = CL / Vd both belong to the
    // active moiety (`parentBodyComp`) so prodrug esters sharing a group keep
    // CL = k_e * Vd conserved even when esters specify their own `log_p`.
    final alloFactor = physiology.effectiveEliminationRateFactor(
      parentBodyComp,
      allometricWeight: drug.allometricWeight,
    );

    final built = _buildDoseKernel(
      drug,
      route,
      molarFactor,
      ex,
      wearH,
      alloFactor,
      // Pass raw `weightKg` (not `effectiveVdWeightKg`): `alloFactor` already
      // incorporates `W_cl / W_vd`, avoiding quadratic `W_vd^2` scaling in
      // `biExponentialAmount` when `cl_l_per_h` is set without `w_slow`.
      weightKg,
    );
    kernelCache[cacheKey] = built;
    return built;
  }

  _DoseKernel? getMetaboliteKernel(
    DrugRecord drug,
    String route,
    DoseExtras? extras,
  ) {
    if (drug.activeMetabolite == null) return null;
    final mealKey =
        '${extras?.mealState?.id ?? ''}|${extras?.consumptionDurationH ?? ''}';
    final cacheKey = '${drug.drugId}::$route::$mealKey';
    if (metKernelCache.containsKey(cacheKey)) return metKernelCache[cacheKey];
    final molarFactor = molarCache.putIfAbsent(
      drug.drugId,
      () => _computeMolarFactor(drug, drugsById),
    );
    final alloFactor = physiology.effectiveEliminationRateFactor(
      parentBodyComp,
      allometricWeight: drug.allometricWeight,
    );
    final built = _buildActiveMetaboliteKernel(
      drug: drug,
      route: route,
      extras: extras,
      molarFactor: molarFactor,
      alloFactor: alloFactor,
      parentVdPerKg: vdPerKg,
      displayUnit: displayUnit,
      parentMolecularWeight: molecularWeight,
    );
    metKernelCache[cacheKey] = built;
    return built;
  }

  var anyLongActing = false;
  var anyUltraLong = false;
  var anyFastRoute = false;
  var maxHalfLifeH = 0.0;
  var minT = double.infinity;
  var maxT = double.negativeInfinity;

  final preparedDoses =
      <
        ({
          double timestamp,
          double doseAmt,
          double wearH,
          String route,
          DoseExtras? extras,
          DrugRecord drug,
          _DoseKernel kernel,
          _DoseKernel? metKernel,
        })
      >[];

  for (final item in activeItems) {
    final route = (item.dose.route.isEmpty ? 'oral' : item.dose.route)
        .toLowerCase();
    final ts = item.dose.timestamp;
    if (ts < minT) minT = ts;
    if (ts > maxT) maxT = ts;

    if ((item.drug.depotModel && (route == 'injection' || route == 'sc')) ||
        route == 'patchapply' ||
        route == 'pellet') {
      anyLongActing = true;
      if ((item.drug.parameters['k1_slow'] ?? 1.0) < 0.003 ||
          route == 'pellet') {
        anyUltraLong = true;
      }
    } else if (route != 'patchremove') {
      anyFastRoute = true;
    }

    final rp = item.drug.routeParams?[route];
    final hl = rp?['half_life'] ?? item.drug.parameters['half_life'] ?? 0.0;
    final kClear = rp?['k_clear'] ?? item.drug.parameters['k_clear'] ?? 0.0;
    final beta = rp?['beta'] ?? item.drug.parameters['beta'] ?? 0.0;
    final itemAllo = physiology.effectiveEliminationRateFactor(
      parentBodyComp,
      allometricWeight: item.drug.allometricWeight,
    );
    final hlStretch = (itemAllo.isFinite && itemAllo > 1e-6 && itemAllo < 1.0)
        ? (1.0 / itemAllo)
        : 1.0;
    final parentHlStretch =
        (hl > 0 && item.drug.isHalfLifeApparentForRoute(route))
        ? 1.0
        : hlStretch;
    final estHalfLife =
        (hl > 0
            ? hl
            : (beta > 0
                  ? math.ln2 / beta
                  : (kClear > 0 ? math.ln2 / kClear : 0.0))) *
        parentHlStretch;
    if (estHalfLife.isFinite && estHalfLife > maxHalfLifeH) {
      maxHalfLifeH = estHalfLife;
    }
    if (item.drug.releaseProfile != null &&
        (route == 'oral' || route == 'po')) {
      for (final phase in item.drug.releaseProfile!.phases) {
        if (phase.halfLifeH != null && phase.halfLifeH! > maxHalfLifeH) {
          maxHalfLifeH = phase.halfLifeH!;
        }
      }
    }
    final metHl = (item.drug.activeMetabolite?.halfLife ?? 0.0) * hlStretch;
    if (metHl.isFinite && metHl > maxHalfLifeH) {
      maxHalfLifeH = metHl;
    }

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
    final metKernel = getMetaboliteKernel(
      item.drug,
      route,
      normalizedDose.extras,
    );
    if (kernel.maxTau <= 0 && (metKernel == null || metKernel.maxTau <= 0)) {
      continue;
    }

    preparedDoses.add((
      timestamp: ts,
      doseAmt: doseAmt,
      wearH: wearH,
      route: route,
      extras: normalizedDose.extras,
      drug: item.drug,
      kernel: kernel,
      metKernel: metKernel,
    ));
  }

  const padBefore = 24.0;
  final basePadAfter = anyUltraLong
      ? 24.0 * 30.0
      : (anyLongActing ? 24.0 * 14.0 : 24.0 * 7.0);
  // Ensure the simulation window extends far enough (~16 half-lives, capped at
  // 180 days for ultra-long depots/amiodarone) and never truncates patch wear.
  final halfLifePad = maxHalfLifeH > 0
      ? math.min(24.0 * 180.0, maxHalfLifeH * 16.0 * cypTailStretch)
      : 0.0;
  final padAfter = math.max(basePadAfter, halfLifePad);

  var endTime = maxT + padAfter;
  for (final d in preparedDoses) {
    if (d.wearH > 0) {
      final wearTail = math.max(
        d.wearH + math.max(72.0, math.min(24.0 * 30.0, halfLifePad)),
        halfLifePad,
      );
      final candidateEnd = d.timestamp + wearTail;
      if (candidateEnd > endTime) {
        endTime = candidateEnd;
      }
    }
  }
  final startTime = minT - padBefore;

  final anchorEvents =
      <({double timeH, List<double> offsets, double coarsePeakOffset})>[];
  for (final d in preparedDoses) {
    final mealLag = resolveMealOnsetLagH(
      route: d.route,
      drug: d.drug,
      extras: d.extras,
    );
    final onsetT = d.timestamp + mealLag;
    if (d.wearH > 0) {
      anchorEvents.add((
        timeH: d.timestamp,
        offsets: _kPatchApplyAnchorOffsets,
        coarsePeakOffset: math.min(24.0, d.wearH * 0.5),
      ));
      anchorEvents.add((
        timeH: d.timestamp + d.wearH,
        offsets: _kPatchRemoveAnchorOffsets,
        coarsePeakOffset: 2.0,
      ));
    } else if (d.drug.depotModel &&
        (d.route == 'injection' || d.route == 'sc' || d.route == 'im')) {
      anchorEvents.add((
        timeH: d.timestamp,
        offsets: _kDepotInjectionAnchorOffsets,
        coarsePeakOffset: 24.0,
      ));
    } else if (_isFastPeakRoute(d.route, d.drug)) {
      anchorEvents.add((
        timeH: onsetT,
        offsets: _kFastRouteAnchorOffsets,
        coarsePeakOffset: 0.25,
      ));
    } else {
      anchorEvents.add((
        timeH: onsetT,
        offsets: _kStandardRouteAnchorOffsets,
        coarsePeakOffset: 1.5,
      ));
      final rp = d.drug.releaseProfile;
      if (rp != null && (d.route == 'oral' || d.route == 'po')) {
        for (final phase in rp.phases) {
          if (phase.lagH > 0) {
            anchorEvents.add((
              timeH: onsetT + phase.lagH,
              offsets: _kStandardRouteAnchorOffsets,
              coarsePeakOffset: phase.tmaxH ?? 1.5,
            ));
          }
          if (phase.kind == ReleasePhaseKind.zeroOrder &&
              phase.durationH != null) {
            anchorEvents.add((
              timeH: onsetT + phase.lagH + phase.durationH!,
              offsets: _kPatchRemoveAnchorOffsets,
              coarsePeakOffset: 0.5,
            ));
          }
        }
      }
    }
  }

  final desiredMaxBgStep = anyFastRoute ? 0.5 : 2.0;
  final timeH = _buildAdaptiveTimeGrid(
    startTime: startTime,
    endTime: endTime,
    desiredMaxBgStep: desiredMaxBgStep,
    anchorEvents: anchorEvents,
  );
  final steps = timeH.length;

  final unitFactor = mgPerMlToUnitFactor(displayUnit, molecularWeight);
  final scale = unitFactor / vdMl;
  final parentPhysMg = Float64List(steps);
  Float64List? metPhysMg;
  var includeMetInPkSum = false;
  var metPotency = 1.0;
  ActiveMetaboliteSpec? groupMetSpec;
  String? activeMetName;

  for (final d in preparedDoses) {
    final t0 = d.timestamp;
    if (d.kernel.maxTau > 0) {
      final maxSpan = d.kernel.maxTau * cypTailStretch;
      final iStart = _lowerBound(timeH, t0);
      final iEndExclusive = _upperBound(timeH, t0 + maxSpan);
      final iEnd = math.min(steps - 1, iEndExclusive - 1);

      for (var i = iStart; i <= iEnd; i++) {
        final tau = timeH[i] - t0;
        if (tau >= 0) {
          parentPhysMg[i] += d.kernel.evalAmount(tau, d.doseAmt);
        }
      }
    }

    final metKernel = d.metKernel;
    final metSpec = d.drug.activeMetabolite;
    if (metKernel != null &&
        metSpec != null &&
        metKernel.maxTau > 0 &&
        d.doseAmt > 0) {
      metPhysMg ??= Float64List(steps);
      groupMetSpec ??= metSpec;
      activeMetName ??= metSpec.name;
      includeMetInPkSum = metSpec.includeInPkSum;
      metPotency = metSpec.potencyRatio;
      final maxSpan = metKernel.maxTau * cypTailStretch;
      final iStart = _lowerBound(timeH, t0);
      final iEndExclusive = _upperBound(timeH, t0 + maxSpan);
      final iEnd = math.min(steps - 1, iEndExclusive - 1);
      for (var i = iStart; i <= iEnd; i++) {
        final tau = timeH[i] - t0;
        if (tau >= 0) {
          metPhysMg[i] += metKernel.evalAmount(tau, d.doseAmt);
        }
      }
    }
  }

  // Apply time-resolved dynamic CYP clearance / prodrug-activation modulation
  // (`spec/30` §30.17) while preserving exact total absorbed mass and complete
  // physical-vs-effect decoupling.
  if (cypModulation != null &&
      (cypModulation.clMultByGroupId.containsKey(groupId) ||
          cypModulation.prodrugActMultByGroupId.containsKey(groupId))) {
    final parentAllo = physiology.effectiveEliminationRateFactor(
      parentBodyComp,
      allometricWeight: parent.allometricWeight,
    );
    final baseKe = _systemicKe(
      parent.parameters,
      alloFactor: parentAllo,
      halfLifeApparent: parent.halfLifeApparent,
    );
    final fmConv = (groupMetSpec?.formationFrac ?? 0.0).clamp(0.0, 1.0);
    _modulateCompartmentTimeline(
      timeH: timeH,
      unmodulatedMg: parentPhysMg,
      baseKe: baseKe,
      influxMultAt: (_) => 1.0,
      keMultAt: (t) {
        final clM = cypModulation.clMultAt(groupId, t);
        final actM = cypModulation.prodrugActMultAt(groupId, t);
        final convBlock = (1.0 - fmConv) + fmConv * actM;
        return math.max(0.08, clM * convBlock);
      },
    );

    if (metPhysMg != null && groupMetSpec != null) {
      final baseMetKe =
          (math.ln2 / math.max(1e-4, groupMetSpec.halfLife)) * parentAllo;
      _modulateCompartmentTimeline(
        timeH: timeH,
        unmodulatedMg: metPhysMg,
        baseKe: baseMetKe,
        influxMultAt: (t) => cypModulation.prodrugActMultAt(groupId, t),
        keMultAt: (_) => 1.0,
      );
    }
  }

  final concentrations = List<double>.generate(
    steps,
    (i) =>
        (parentPhysMg[i] +
            (metPhysMg != null && includeMetInPkSum ? metPhysMg[i] : 0.0)) *
        scale,
  );
  final metaboliteConcentrations = metPhysMg == null
      ? null
      : List<double>.generate(steps, (i) => metPhysMg![i] * scale);
  final effectConcentrations = metPhysMg == null
      ? null
      : List<double>.generate(
          steps,
          (i) => (parentPhysMg[i] + metPhysMg![i] * metPotency) * scale,
        );

  return SimulationOutput(
    timeH: timeH,
    concentrations: concentrations,
    drugName: drugName,
    zhName: zhName,
    groupId: groupId,
    displayUnit: displayUnit,
    molecularWeight: molecularWeight,
    metaboliteConcentrations: metaboliteConcentrations,
    effectConcentrations: effectConcentrations,
    activeMetaboliteName: activeMetName,
    betaTargetUnreachable: preparedDoses.any(
      (d) => d.kernel.betaTargetUnreachable,
    ),
    betaTargetNearSingular: preparedDoses.any(
      (d) => d.kernel.betaTargetNearSingular,
    ),
    halfLifeApparent: preparedDoses.any(
      (d) => d.drug.isHalfLifeApparentForRoute(d.route),
    ),
  );
}

/// Re-integrates a linear compartment mass trajectory [unmodulatedMg] in-place
/// under time-varying influx multiplier [influxMultAt] and elimination rate
/// multiplier [keMultAt].
///
/// Reproduces [unmodulatedMg] to machine precision when both multipliers are
/// `1.0`, conserves total absorbed systemic mass `int I_0(t) dt` across any
/// clearance inhibition/induction trajectory, and remains strictly `>= 0`.
void _modulateCompartmentTimeline({
  required List<double> timeH,
  required Float64List unmodulatedMg,
  required double baseKe,
  required double Function(double tMid) influxMultAt,
  required double Function(double tMid) keMultAt,
}) {
  final n = timeH.length;
  if (n < 2 || !baseKe.isFinite || baseKe <= 0) return;

  var prevBase = unmodulatedMg[0];
  var curMod = math.max(0.0, prevBase);
  unmodulatedMg[0] = curMod;

  for (var i = 1; i < n; i++) {
    final nextBase = unmodulatedMg[i];
    final dt = timeH[i] - timeH[i - 1];
    if (dt <= 1e-12) {
      prevBase = nextBase;
      unmodulatedMg[i] = curMod;
      continue;
    }

    final decay0 = math.exp(-baseKe * dt);
    final oneMinus0 = 1.0 - decay0;
    // Exact piecewise-constant influx rate I_0 (mg/h) on [t_{i-1}, t_i] that
    // produced nextBase from prevBase under baseline elimination baseKe.
    final i0Rate = oneMinus0 > 1e-8
        ? baseKe * (nextBase - prevBase * decay0) / oneMinus0
        : (nextBase - prevBase) / dt + baseKe * 0.5 * (prevBase + nextBase);

    final tMid = 0.5 * (timeH[i - 1] + timeH[i]);
    final inMult = influxMultAt(tMid);
    final keEff = math.max(1e-6, baseKe * keMultAt(tMid));
    final decayEff = math.exp(-keEff * dt);
    final oneMinusEff = 1.0 - decayEff;
    final gainEff = oneMinusEff > 1e-8 ? (oneMinusEff / keEff) : dt;

    // Scale positive absorption/formation influx by inMult; preserve any tiny
    // negative two-compartment distribution redistribution unscaled.
    final effRate = i0Rate >= 0 ? i0Rate * inMult : i0Rate;
    curMod = math.max(0.0, curMod * decayEff + effRate * gainEff);
    unmodulatedMg[i] = curMod;
    prevBase = nextBase;
  }
}

_DoseKernel _wrapLagAndConsumption(
  _DoseKernel base,
  double lagH,
  double consumptionH,
) {
  if (lagH <= 1e-9 && consumptionH <= 1e-6) return base;
  return (
    evalAmount: (tau, doseMg) => convolveOverConsumption(
      tau: tau - lagH,
      consumptionDurationH: consumptionH,
      evalBolus: (u) => base.evalAmount(u, doseMg),
    ),
    maxTau: base.maxTau > 0 ? base.maxTau + lagH + consumptionH : 0.0,
    betaTargetUnreachable: base.betaTargetUnreachable,
    betaTargetNearSingular: base.betaTargetNearSingular,
  );
}

/// Systemic elimination rate for routes whose kernel takes an explicit
/// `k3` (patch/pellet, sublingual dual, gel, depot).
///
/// Priority: explicit systemic rates (`k_clear`, then `k10`/`beta`),
/// then the stated half-life, then [fallback]. The historical code read
/// only `k_clear` and fell straight to the 0.41 /h default, so a record
/// stating only `half_life` (e.g. 24 h) was eliminated at a 1.7 h
/// half-life on those routes. A half-life-derived rate respects
/// [halfLifeApparent]: an apparent (release-limited) value takes no
/// allometric clearance scaling, explicit rates always do.
double _systemicKe(
  Map<String, double> params, {
  required double alloFactor,
  bool halfLifeApparent = false,
  double fallback = 0.41,
  List<String> preferredKeys = const ['k_clear'],
}) {
  for (final key in preferredKeys) {
    final v = params[key];
    if (v != null && v.isFinite && v > 0) return v * alloFactor;
  }
  for (final key in const ['k_clear', 'k10', 'beta']) {
    final v = params[key];
    if (v != null && v.isFinite && v > 0) return v * alloFactor;
  }
  final hl = params['half_life'];
  if (hl != null && hl.isFinite && hl > 0) {
    return (math.ln2 / hl) * (halfLifeApparent ? 1.0 : alloFactor);
  }
  return fallback * alloFactor;
}

_DoseKernel _buildDoseKernel(
  DrugRecord drug,
  String route,
  double molarFactor,
  DoseExtras? extras,
  double wearH,
  double alloFactor,
  double weightKg,
) {
  if (route == 'patchremove' ||
      drug.trackedOnly ||
      drug.modelType == ModelType.trackedOnly) {
    return (
      evalAmount: (_, _) => 0.0,
      maxTau: 0.0,
      betaTargetUnreachable: false,
      betaTargetNearSingular: false,
    );
  }

  final routeOverride = drug.routeParams?[route];
  var mergedParams = routeOverride != null
      ? {...drug.parameters, ...routeOverride}
      : drug.parameters;
  final halfLifeApparent = drug.isHalfLifeApparentForRoute(route);
  // Apparent Vd/F: kernels that read volume_of_distribution directly
  // (bi-exponential AUC weight derivation) must see the restored true
  // Vd, matching the group concentration scale (see VdBasis).
  if (drug.vdBasisForRoute(route) == VdBasis.vdOverF) {
    final effVd = drug.effectiveVdPerKg(route: route);
    if (effVd != null) {
      mergedParams = {...mergedParams, 'volume_of_distribution': effVd};
    }
  }

  final mealLagH = resolveMealOnsetLagH(
    route: route,
    drug: drug,
    extras: extras,
  );
  final consumptionH = math.max(0.0, extras?.consumptionDurationH ?? 0.0);

  double horizonFromRate(double minRate, [double floorH = 168.0]) {
    if (!minRate.isFinite || minRate <= 0) return 24.0 * 60.0;
    return math.max(floorH, math.min(24.0 * 240.0, 16.0 / minRate));
  }

  if (route == 'patchapply' ||
      route == 'pellet' ||
      routeOverride?['zero_order_patch'] == 1 ||
      drug.modelType == ModelType.zeroOrderPatch) {
    final k3 = _systemicKe(
      mergedParams,
      alloFactor: alloFactor,
      halfLifeApparent: halfLifeApparent,
    );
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
      betaTargetUnreachable: false,
      betaTargetNearSingular: false,
    );
  }

  // Multi-phase oral extended-release formulation (`spec/30` §30.15):
  // dual-bead XR (Adderall XR, Focalin XR, Ritalin LA), triple-bead
  // (Mydayis), OROS ascending zero-order (Concerta), and slow-prodrug combos
  // (Azstarys).
  if ((route == 'oral' || route == 'po') && drug.releaseProfile != null) {
    final profile = drug.releaseProfile!;
    final ke = _systemicKe(
      mergedParams,
      alloFactor: alloFactor,
      halfLifeApparent: halfLifeApparent,
    );
    final rawKa = mergedParams['ka'];
    final baseKa = (rawKa != null && rawKa.isFinite && rawKa > 0) ? rawKa : 1.2;
    final baseF = mergedParams['bioavailability'] ?? 1.0;
    final bounds = releaseProfileHorizonBounds(
      profile: profile,
      baseKa: baseKa,
      ke: ke,
      mealLagH: mealLagH,
      consumptionDurationH: consumptionH,
    );
    return (
      evalAmount: (tau, doseMg) => releaseProfileAmount(
        tau: tau,
        doseMg: doseMg,
        profile: profile,
        baseKa: baseKa,
        ke: ke,
        baseF: baseF,
        molarFactor: molarFactor,
        mealLagH: mealLagH,
        consumptionDurationH: consumptionH,
      ),
      maxTau:
          bounds.maxLagPlusSpanH + horizonFromRate(bounds.minRate, 24.0 * 7),
      betaTargetUnreachable: false,
      betaTargetNearSingular: false,
    );
  }

  if (route == 'sublingual' && routeOverride?['sublingual_dual'] == 1) {
    final k3 = _systemicKe(
      mergedParams,
      alloFactor: alloFactor,
      halfLifeApparent: halfLifeApparent,
    );
    final oralK2 = mergedParams['oral_k2'];
    final slowRates = [
      mergedParams['oral_ka'] ?? 0.32,
      (oralK2 != null && oralK2 > 0) ? oralK2 : double.infinity,
      k3,
    ];
    return _wrapLagAndConsumption(
      (
        evalAmount: (tau, doseMg) => sublingualDualAmount(
          tau,
          doseMg,
          mergedParams,
          molarFactor,
          extras,
          k3,
        ),
        maxTau: horizonFromRate(slowRates.reduce(math.min), 24.0 * 7),
        betaTargetUnreachable: false,
        betaTargetNearSingular: false,
      ),
      mealLagH,
      consumptionH,
    );
  }

  if (route == 'gel' && mergedParams['gel_arm'] != null) {
    final ka = mergedParams['ka'] ?? 0.0193;
    final k3 = _systemicKe(
      mergedParams,
      alloFactor: alloFactor,
      halfLifeApparent: halfLifeApparent,
    );
    final f = gelSiteBioavailability(mergedParams, extras) * molarFactor;
    return _wrapLagAndConsumption(
      (
        evalAmount: (tau, doseMg) => stable2StepAmount(tau, doseMg, f, ka, k3),
        maxTau: horizonFromRate(math.min(ka, k3), 24.0 * 7),
        betaTargetUnreachable: false,
        betaTargetNearSingular: false,
      ),
      mealLagH,
      consumptionH,
    );
  }

  if (route == 'intravenous' || mergedParams['iv_bolus'] == 1) {
    final hl = mergedParams['half_life'] ?? 0.0;
    // Apparent half-life: release-limited, not systemic ke — no allometric
    // clearance scaling. An explicit k_clear remains systemic and scales.
    final ke = hl > 0
        ? (math.ln2 / hl) * (halfLifeApparent ? 1.0 : alloFactor)
        : _systemicKe(mergedParams, alloFactor: alloFactor);
    final f = (mergedParams['bioavailability'] ?? 1.0) * molarFactor;
    return _wrapLagAndConsumption(
      (
        evalAmount: (tau, doseMg) => ivBolusAmount(tau, doseMg, ke, f),
        maxTau: horizonFromRate(ke, 24.0 * 7),
        betaTargetUnreachable: false,
        betaTargetNearSingular: false,
      ),
      mealLagH,
      consumptionH,
    );
  }

  if (drug.depotModel) {
    if (route == 'injection' || route == 'sc') {
      final k1Scale = route == 'sc'
          ? (routeOverride?['sc_k1_scale'] ?? 0.5)
          : 1.0;
      final k3 = _systemicKe(
        mergedParams,
        alloFactor: alloFactor,
        halfLifeApparent: halfLifeApparent,
        fallback: 0.041,
        preferredKeys: const ['depot_clearance', 'k_clear'],
      );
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
      return _wrapLagAndConsumption(
        (
          evalAmount: (tau, doseMg) => depotInjectionAmount(
            tau,
            doseMg,
            mergedParams,
            molarFactor,
            k3Override: k3,
            k1Scale: k1Scale,
          ),
          maxTau: horizonFromRate(minRate, 24.0 * 21),
          betaTargetUnreachable: false,
          betaTargetNearSingular: false,
        ),
        mealLagH,
        consumptionH,
      );
    }

    if (route == 'oral') {
      final k3 = _systemicKe(
        mergedParams,
        alloFactor: alloFactor,
        halfLifeApparent: halfLifeApparent,
        preferredKeys: const ['oral_ke', 'k_clear'],
      );
      final oralK2 = mergedParams['oral_k2'];
      final rates = [
        mergedParams['oral_ka'] ?? mergedParams['ka'] ?? 0.32,
        (oralK2 != null && oralK2 > 0) ? oralK2 : double.infinity,
        k3,
      ];
      return _wrapLagAndConsumption(
        (
          evalAmount: (tau, doseMg) => depotOralAmount(
            tau,
            doseMg,
            mergedParams,
            molarFactor,
            k3Override: k3,
          ),
          maxTau: horizonFromRate(rates.reduce(math.min), 24.0 * 7),
          betaTargetUnreachable: false,
          betaTargetNearSingular: false,
        ),
        mealLagH,
        consumptionH,
      );
    }

    if (routeOverride != null) {
      final scaledParams = _withAllometricKe(
        mergedParams,
        alloFactor,
        halfLifeApparent: halfLifeApparent,
      );
      final model = createOneCompartment(scaledParams);
      final minRate = math.min(
        model.ka > 0 ? model.ka : double.infinity,
        model.ke > 0 ? model.ke : double.infinity,
      );
      return _wrapLagAndConsumption(
        (
          evalAmount: (tau, doseMg) =>
              oneCompartmentAmount(tau, doseMg * molarFactor, model),
          maxTau: horizonFromRate(minRate, 24.0 * 7),
          betaTargetUnreachable: false,
          betaTargetNearSingular: false,
        ),
        mealLagH,
        consumptionH,
      );
    }

    final k3 = _systemicKe(
      mergedParams,
      alloFactor: alloFactor,
      halfLifeApparent: halfLifeApparent,
      preferredKeys: const ['oral_ke', 'k_clear'],
    );
    return _wrapLagAndConsumption(
      (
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
        betaTargetUnreachable: false,
        betaTargetNearSingular: false,
      ),
      mealLagH,
      consumptionH,
    );
  }

  if (route == 'oral' && (mergedParams['oral_k2'] ?? 0) > 0) {
    final k3 = _systemicKe(
      mergedParams,
      alloFactor: alloFactor,
      halfLifeApparent: halfLifeApparent,
      preferredKeys: const ['oral_ke', 'k_clear'],
    );
    return _wrapLagAndConsumption(
      (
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
        betaTargetUnreachable: false,
        betaTargetNearSingular: false,
      ),
      mealLagH,
      consumptionH,
    );
  }

  if (drug.modelType == ModelType.biExponential) {
    final hl = mergedParams['half_life'] ?? 0.0;
    final alpha = (mergedParams['alpha'] ?? 0.25) * alloFactor;
    final explicitBeta = mergedParams['beta'];
    final beta = explicitBeta != null
        ? explicitBeta * alloFactor
        : (hl > 0 ? math.ln2 / hl : math.ln2 / 43.9) *
              (halfLifeApparent ? 1.0 : alloFactor);
    final minRate = math.min(
      math.min(mergedParams['ka'] ?? 0.5, alpha),
      beta,
    );
    return _wrapLagAndConsumption(
      (
        evalAmount: (tau, doseMg) => biExponentialAmount(
          tau,
          doseMg,
          mergedParams,
          molarFactor,
          weightKg: weightKg,
          alloFactor: alloFactor,
          halfLifeApparent: halfLifeApparent,
        ),
        maxTau: horizonFromRate(minRate, 24.0 * 7),
        betaTargetUnreachable: false,
        betaTargetNearSingular: false,
      ),
      mealLagH,
      consumptionH,
    );
  }

  if (drug.modelType == ModelType.twoCompartment) {
    final model = createTwoCompartment(
      mergedParams,
      alloFactor: alloFactor,
      halfLifeApparent: halfLifeApparent,
    );
    final minRate = math.min(
      math.min(
        model.ka > 0 ? model.ka : double.infinity,
        model.alpha > 0 ? model.alpha : double.infinity,
      ),
      model.beta > 0 ? model.beta : double.infinity,
    );
    return _wrapLagAndConsumption(
      (
        evalAmount: (tau, doseMg) =>
            twoCompartmentAmount(tau, doseMg * molarFactor, model),
        maxTau: horizonFromRate(minRate, 24.0 * 7),
        betaTargetUnreachable: model.betaTargetUnreachable,
        betaTargetNearSingular: model.betaTargetNearSingular,
      ),
      mealLagH,
      consumptionH,
    );
  }

  final model = createOneCompartment(
    _withAllometricKe(
      mergedParams,
      alloFactor,
      halfLifeApparent: halfLifeApparent,
    ),
  );
  final minRate = math.min(
    model.ka > 0 ? model.ka : double.infinity,
    model.ke > 0 ? model.ke : double.infinity,
  );
  return _wrapLagAndConsumption(
    (
      evalAmount: (tau, doseMg) =>
          oneCompartmentAmount(tau, doseMg * molarFactor, model),
      maxTau: horizonFromRate(minRate, 24.0 * 7),
      betaTargetUnreachable: false,
      betaTargetNearSingular: false,
    ),
    mealLagH,
    consumptionH,
  );
}

_DoseKernel? _buildActiveMetaboliteKernel({
  required DrugRecord drug,
  required String route,
  DoseExtras? extras,
  required double molarFactor,
  required double alloFactor,
  required double parentVdPerKg,
  required String displayUnit,
  required double parentMolecularWeight,
}) {
  final met = drug.activeMetabolite;
  if (met == null ||
      route == 'patchremove' ||
      drug.trackedOnly ||
      drug.modelType == ModelType.trackedOnly) {
    return null;
  }

  final routeOverride = drug.routeParams?[route];
  final mergedParams = routeOverride != null
      ? {...drug.parameters, ...routeOverride}
      : drug.parameters;

  final isIvBolus = route == 'intravenous' || mergedParams['iv_bolus'] == 1;
  final parentF = (mergedParams['bioavailability'] ?? 1.0) * molarFactor;
  final rawKa = mergedParams['ka'];
  final ka = isIvBolus ? 0.0 : ((rawKa != null && rawKa > 0) ? rawKa : 1.0);

  final parentHl = mergedParams['half_life'] ?? 0.0;
  final parentKeBase = parentHl > 0
      ? math.ln2 / parentHl
      : (mergedParams['k_clear'] ??
            mergedParams['k10'] ??
            mergedParams['beta'] ??
            0.1);
  // With an apparent parent half-life the formation pole is the release
  // rate, not systemic clearance, so it takes no allometric scaling.
  final parentKe =
      parentKeBase *
      ((parentHl > 0 && drug.isHalfLifeApparentForRoute(route))
          ? 1.0
          : alloFactor);
  final kElimMet = (math.ln2 / met.halfLife) * alloFactor;

  final metMw =
      (met.molecularWeight != null && met.molecularWeight! > 0)
          ? met.molecularWeight!
          : parentMolecularWeight;
  final mwRatio = (metMw > 0 && parentMolecularWeight > 0)
      ? (metMw / parentMolecularWeight)
      : 1.0;

  final parentUnitFactor = mgPerMlToUnitFactor(
    displayUnit,
    parentMolecularWeight,
  );
  final metUnitFactor = mgPerMlToUnitFactor(displayUnit, metMw);
  final unitRatio = parentUnitFactor > 0
      ? (metUnitFactor / parentUnitFactor)
      : 1.0;

  // Convert metabolite mass amount (mg in Vd_met) into unweighted physical
  // amount in parent Vd basis so multiplication by `scale = parentUnitFactor / Vd_parent`
  // yields exact physical metabolite concentration in displayUnit (both mass & molar).
  final physicalMassScale =
      (parentVdPerKg / met.volumeOfDistribution) * unitRatio;

  const enteralFirstPassRoutes = {'oral', 'rectal', 'sublingual'};
  final usePresystemic =
      met.presystemic && !isIvBolus && enteralFirstPassRoutes.contains(route);
  final effectiveFa = met.oralAbsorptionFrac.clamp(0.0, 1.0) * molarFactor;

  final rates = <double>[
    if (!isIvBolus && ka > 0) ka,
    parentKe,
    kElimMet,
  ];
  final minRate = rates.reduce(math.min);
  final maxTau = (!minRate.isFinite || minRate <= 0)
      ? 24.0 * 60.0
      : math.max(24.0 * 7.0, math.min(24.0 * 240.0, 16.0 / minRate));

  final mealLagH = resolveMealOnsetLagH(
    route: route,
    drug: drug,
    extras: extras,
  );
  final consumptionH = math.max(0.0, extras?.consumptionDurationH ?? 0.0);

  return _wrapLagAndConsumption(
    (
      evalAmount: (tau, doseMg) =>
          activeMetaboliteAmount(
            tau: tau,
            doseMg: doseMg,
            parentF: parentF,
            ka: ka,
            parentKe: parentKe,
            kElimMet: kElimMet,
            formationFrac: met.formationFrac,
            molarMassRatio: mwRatio,
            isIvBolus: isIvBolus,
            presystemic: usePresystemic,
            oralAbsorptionFrac: effectiveFa,
          ) *
          physicalMassScale,
      maxTau: maxTau,
      betaTargetUnreachable: false,
      betaTargetNearSingular: false,
    ),
    mealLagH,
    consumptionH,
  );
}

Map<String, double> _withAllometricKe(
  Map<String, double> params,
  double alloFactor, {
  bool halfLifeApparent = false,
}) {
  if ((alloFactor - 1.0).abs() < 1e-9) return params;
  final out = Map<String, double>.from(params);
  // Apparent half-life is release-limited: body-size clearance scaling
  // applies to systemic k_clear below, never to the apparent value.
  if (!halfLifeApparent && (out['half_life'] ?? 0) > 0) {
    out['half_life'] = out['half_life']! / alloFactor;
  }
  if ((out['k_clear'] ?? 0) > 0) {
    out['k_clear'] = out['k_clear']! * alloFactor;
  }
  return out;
}
