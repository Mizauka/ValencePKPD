import 'dart:convert';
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
import 'uuid.dart';

const Map<String, String> _kHrtShortCodeAliases = {
  'E2': 'hrt_e2',
  'EB': 'hrt_eb',
  'EV': 'hrt_ev',
  'EC': 'hrt_ec',
  'EN': 'hrt_en',
  'EU': 'hrt_eu',
  'CPA': 'hrt_cpa',
  'BICA': 'hrt_bica',
  'T': 'hrt_t',
  'TC': 'hrt_tc',
  'TE': 'hrt_te',
  'TU': 'hrt_tu',
  'P4': 'hrt_p4',
  'SPIRO': 'hrt_spiro',
  'MPA': 'hrt_mpa',
  'LEUP': 'hrt_leup',
  'TRIP': 'hrt_trip',
  'RLX': 'hrt_rlx',
};

DrugRecord normalizeDrugRecord(Map<String, dynamic> raw) =>
    DrugRecord.fromRawJson(raw);

class ValenceEngine {
  final Map<String, DrugRecord> _drugs = {};
  final List<DoseRecord> _doses = [];
  double _weightKg = 60.0;
  CalibrationModelType _calibModel = CalibrationModelType.ratio;
  final List<LabResult> _labResults = [];

  void setWeight(double kg) {
    if (kg.isFinite && kg > 0) {
      _weightKg = kg;
    }
  }

  double getWeight() => _weightKg;

  DrugRecord registerDrug(Map<String, dynamic> raw) {
    final rec = normalizeDrugRecord(raw);
    _drugs[rec.drugId] = rec;
    return rec;
  }

  void registerDrugRecord(DrugRecord rec) {
    _drugs[rec.drugId] = rec;
  }

  void registerDrugRecords(Iterable<DrugRecord> records) {
    for (final rec in records) {
      _drugs[rec.drugId] = rec;
    }
  }

  void registerDrugs(List<dynamic> list) {
    for (final raw in list) {
      if (raw is Map) {
        registerDrug(Map<String, dynamic>.from(raw));
      }
    }
  }

  bool removeDrug(String drugId) => _drugs.remove(drugId) != null;

  DrugRecord? getDrug(String drugId) => _drugs[drugId];

  List<DrugRecord> getAllDrugs() => _drugs.values.toList();

  String? resolveDrugId(String drugIdOrName) {
    if (drugIdOrName.isEmpty) return null;
    if (_drugs.containsKey(drugIdOrName)) return drugIdOrName;

    final shortCodeId =
        _kHrtShortCodeAliases[drugIdOrName.trim().toUpperCase()];
    if (shortCodeId != null && _drugs.containsKey(shortCodeId)) {
      return shortCodeId;
    }

    final lower = drugIdOrName.trim().toLowerCase();
    for (final d in _drugs.values) {
      if (d.name.toLowerCase() == lower) return d.drugId;
      if (d.zhName != null && d.zhName!.toLowerCase() == lower) return d.drugId;
      if (d.aliases.any((a) => a.toLowerCase() == lower)) return d.drugId;
    }
    return null;
  }

  void addDose(DoseRecord dose) {
    final idx = _doses.indexWhere((d) => d.doseId == dose.doseId);
    if (idx >= 0) {
      _doses[idx] = dose;
    } else {
      _doses.add(dose);
    }
  }

  bool updateDose(DoseRecord dose) {
    final idx = _doses.indexWhere((d) => d.doseId == dose.doseId);
    if (idx < 0) return false;
    _doses[idx] = dose;
    return true;
  }

  bool removeDose(String doseId) {
    final before = _doses.length;
    _doses.removeWhere((d) => d.doseId == doseId);
    return _doses.length != before;
  }

  List<DoseRecord> getAllDoses() =>
      [..._doses]..sort((a, b) => a.timestamp.compareTo(b.timestamp));

  void clearDoses() => _doses.clear();

  void setCalibrationModel(CalibrationModelType model) {
    _calibModel = model;
  }

  CalibrationModelType getCalibrationModel() => _calibModel;

  void addLabResult(LabResult lab) {
    final rec = LabResult(
      id: lab.id.isNotEmpty ? lab.id : generateUuid(),
      timeH: lab.timeH,
      concValue: lab.concValue,
      unit: lab.unit.isNotEmpty ? lab.unit : 'pg/mL',
      groupId: lab.groupId,
    );
    final idx = _labResults.indexWhere((l) => l.id == rec.id);
    if (idx >= 0) {
      _labResults[idx] = rec;
    } else {
      _labResults.add(rec);
    }
  }

  bool removeLabResult(String id) {
    final before = _labResults.length;
    _labResults.removeWhere((l) => l.id == id);
    return _labResults.length != before;
  }

  void clearLabResults() => _labResults.clear();

  List<LabResult> getLabResults() =>
      [..._labResults]..sort((a, b) => b.timeH.compareTo(a.timeH));

  String serializeUserData() => const JsonEncoder.withIndent('  ').convert({
    'weight_kg': _weightKg,
    'calib_model': _calibModel.id,
    'lab_results': _labResults.map((l) => l.toJson()).toList(),
  });

  void loadUserData(String jsonStr) {
    final decoded = jsonDecode(jsonStr);
    if (decoded is! Map) return;
    final parsed = Map<String, dynamic>.from(decoded);

    final w = (parsed['weight_kg'] as num?)?.toDouble();
    if (w != null && w > 0) _weightKg = w;

    if (parsed['calib_model'] == 'ou-kalman' ||
        parsed['calib_model'] == 'ratio') {
      _calibModel = CalibrationModelType.fromId(
        parsed['calib_model']?.toString(),
      );
    }

    if (parsed['lab_results'] is List) {
      _labResults
        ..clear()
        ..addAll(
          (parsed['lab_results'] as List).map((item) {
            final m = Map<String, dynamic>.from(item as Map);
            final rawId = m['id']?.toString() ?? '';
            return LabResult(
              id: rawId.isNotEmpty ? rawId : generateUuid(),
              timeH: (m['time_h'] as num?)?.toDouble() ?? 0.0,
              concValue: (m['conc_value'] as num?)?.toDouble() ?? 0.0,
              unit: m['unit']?.toString().isNotEmpty == true
                  ? m['unit'].toString()
                  : 'pg/mL',
              groupId: m['group_id']?.toString() ?? '',
            );
          }),
        );
      return;
    }

    if (parsed['calibration'] is String &&
        (parsed['calibration'] as String).isNotEmpty) {
      try {
        final calib = Map<String, dynamic>.from(
          jsonDecode(parsed['calibration'] as String) as Map,
        );
        if (calib['model'] == 'ou-kalman' || calib['model'] == 'ratio') {
          _calibModel = CalibrationModelType.fromId(calib['model']?.toString());
        }
        if (calib['lab_results_json'] is String &&
            (calib['lab_results_json'] as String).isNotEmpty) {
          final labs = jsonDecode(calib['lab_results_json'] as String);
          if (labs is List) {
            _labResults
              ..clear()
              ..addAll(
                labs.map((item) {
                  final m = Map<String, dynamic>.from(item as Map);
                  final rawId = m['id']?.toString() ?? '';
                  return LabResult(
                    id: rawId.isNotEmpty ? rawId : generateUuid(),
                    timeH: (m['time_h'] as num?)?.toDouble() ?? 0.0,
                    concValue: (m['conc_value'] as num?)?.toDouble() ?? 0.0,
                    unit: m['unit']?.toString().isNotEmpty == true
                        ? m['unit'].toString()
                        : 'pg/mL',
                    groupId: m['group_id']?.toString() ?? '',
                  );
                }),
              );
          }
        }
      } catch (_) {}
    }
  }

  List<SimulationOutput> runSimulation({bool excludeEffectDrugs = false}) {
    if (_doses.isEmpty || _weightKg <= 0) return const [];

    final grouped = <String, List<({DoseRecord dose, DrugRecord drug})>>{};
    for (final dose in _doses) {
      final drug = _drugs[dose.drugId];
      if (drug == null) continue;
      if (excludeEffectDrugs && isEffectJournalDrug(drug)) continue;
      final gid = drug.groupId.isNotEmpty ? drug.groupId : drug.drugId;
      grouped.putIfAbsent(gid, () => []).add((dose: dose, drug: drug));
    }

    final sortedKeys = grouped.keys.toList()..sort();
    final results = <SimulationOutput>[];
    for (final key in sortedKeys) {
      final out = _simulateGroup(key, grouped[key]!);
      if (out != null) results.add(out);
    }
    return results;
  }

  CalibrationBand? getCalibrationBand(SimulationOutput sim) {
    if (sim.timeH.isEmpty || _labResults.isEmpty) return null;

    final matchingLabs = _labResults.where((l) {
      if (l.groupId.isEmpty) return true;
      final target = l.groupId.trim().toLowerCase();
      return target == sim.drugName.toLowerCase() ||
          target == sim.groupId.toLowerCase();
    }).toList();
    if (matchingLabs.isEmpty) return null;

    return generateCalibrationBand(
      _calibModel,
      sim.timeH,
      sim.concentrations,
      matchingLabs,
      sim.displayUnit,
      sim.molecularWeight,
    );
  }

  double _computeMolarFactor(DrugRecord drug) {
    final eq = drug.parameters['equivalence_factor'];
    if (eq != null && eq > 0) return eq;
    if (drug.groupId.isEmpty || drug.molecularWeight <= 0) return 1.0;

    for (final other in _drugs.values) {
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
  ) {
    if (groupId.isNotEmpty) {
      for (final drug in _drugs.values) {
        if (drug.groupId == groupId && !drug.depotModel && !drug.trackedOnly) {
          return drug;
        }
      }
    }
    return items.first.drug;
  }

  SimulationOutput? _simulateGroup(
    String groupId,
    List<({DoseRecord dose, DrugRecord drug})> items,
  ) {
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
        _weightKg,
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
    final vdMl = vdPerKg * _weightKg * 1000.0;
    if (vdMl <= 0) return null;

    final patchWearMap = pairPatchRemovals(
      activeItems.map((x) => x.dose).toList(),
      (d) {
        final dr = _drugs[d.drugId];
        if (dr == null) return d.drugId;
        return dr.groupId.isNotEmpty ? dr.groupId : dr.drugId;
      },
    );

    var anyLongActing = false;
    var anyUltraLong = false;
    var anyFastRoute = false;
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
      final ts = item.dose.timestamp;
      if (ts < minT) minT = ts;
      if (ts > maxT) maxT = ts;
    }

    const padBefore = 24.0;
    final padAfter = anyUltraLong
        ? 24.0 * 30.0
        : (anyLongActing ? 24.0 * 14.0 : 24.0 * 7.0);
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
        () => _computeMolarFactor(drug),
      );
      final alloFactor = drug.allometricWeight
          ? allometricClearanceFactor(_weightKg)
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
      return (
        evalAmount: (tau, doseMg) => patchOrPelletAmount(
          tau,
          doseMg,
          mergedParams,
          molarFactor,
          safeWear,
          rateUgDay,
          k3,
        ),
        maxTau:
            safeWear +
            horizonFromRate(math.min(k3, mergedParams['patch_k1'] ?? k3), 72.0),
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
}
