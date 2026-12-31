import 'calibration.dart';
import 'hrt_shbg.dart';
import 'physiology.dart';
import 'pk_simulation.dart';
import 'types.dart';
import 'user_data.dart';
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

DrugRecord normalizeDrugRecord(
  Map<String, dynamic> raw, {
  bool strict = true,
}) => DrugRecord.fromRawJson(raw, strict: strict);

/// Stateful session facade around the pure [simulatePk],
/// [computeCalibrationBand], [predictE2HrtShbg], and [ValenceUserData]
/// primitives.
class ValenceEngine {
  final Map<String, DrugRecord> _drugs = {};
  final List<DoseRecord> _doses = [];
  UserPhysiology _physiology = const UserPhysiology();
  CalibrationModelType _calibModel = CalibrationModelType.ratio;
  final List<LabResult> _labResults = [];

  void setWeight(double kg) {
    if (kg.isFinite && kg > 0) {
      _physiology = _physiology.copyWith(weightKg: kg);
    }
  }

  double getWeight() => _physiology.safeWeightKg;

  void setPhysiology(UserPhysiology physiology) {
    final w = physiology.safeWeightKg;
    _physiology = physiology.copyWith(weightKg: w);
  }

  UserPhysiology getPhysiology() => _physiology;

  DrugRecord registerDrug(Map<String, dynamic> raw, {bool strict = true}) {
    final rec = normalizeDrugRecord(raw, strict: strict);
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

  void registerDrugs(List<dynamic> list, {bool strict = true}) {
    for (final raw in list) {
      if (raw is Map) {
        registerDrug(Map<String, dynamic>.from(raw), strict: strict);
      }
    }
  }

  bool removeDrug(String drugId) => _drugs.remove(drugId) != null;

  /// Alias-following lookup: an `alias_of` entry resolves to its canonical
  /// record (cycle-safe, see [resolveAlias]), so dose history recorded
  /// under a brand/salt duplicate id reads as the canonical drug.
  DrugRecord? getDrug(String drugId) => resolveAlias(drugId, _drugs);

  /// Exact lookup without alias following, for inspecting/editing the
  /// alias entry itself.
  DrugRecord? getDrugExact(String drugId) => _drugs[drugId];

  /// Canonical id for [drugId] after following `alias_of` (unchanged when
  /// the id is canonical or unknown).
  String canonicalDrugId(String drugId) => resolveAliasId(drugId, _drugs);

  List<DrugRecord> getAllDrugs() => _drugs.values.toList();

  Map<String, DrugRecord> get drugsById => Map.unmodifiable(_drugs);

  String? resolveDrugId(String drugIdOrName) {
    if (drugIdOrName.isEmpty) return null;
    if (_drugs.containsKey(drugIdOrName)) {
      return resolveAliasId(drugIdOrName, _drugs);
    }

    final shortCodeId =
        _kHrtShortCodeAliases[drugIdOrName.trim().toUpperCase()];
    if (shortCodeId != null && _drugs.containsKey(shortCodeId)) {
      return shortCodeId;
    }

    final lower = drugIdOrName.trim().toLowerCase();
    for (final d in _drugs.values) {
      if (d.name.toLowerCase() == lower ||
          (d.zhName != null && d.zhName!.toLowerCase() == lower) ||
          d.aliases.any((a) => a.toLowerCase() == lower)) {
        return resolveAliasId(d.drugId, _drugs);
      }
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

  ValenceUserData exportUserData() => ValenceUserData(
    weightKg: _physiology.safeWeightKg,
    physiology: _physiology,
    calibrationModel: _calibModel,
    labResults: List.unmodifiable(_labResults),
  );

  void applyUserData(ValenceUserData data) {
    setPhysiology(data.physiology.copyWith(weightKg: data.weightKg));
    _calibModel = data.calibrationModel;
    _labResults
      ..clear()
      ..addAll(data.labResults);
  }

  String serializeUserData() => exportUserData().encodeJsonString();

  void loadUserData(String jsonStr) {
    final parsed = ValenceUserData.tryDecodeJsonString(
      jsonStr,
      fallbackWeightKg: _physiology.safeWeightKg,
      fallbackPhysiology: _physiology,
      fallbackModel: _calibModel,
    );
    if (parsed != null) {
      applyUserData(parsed);
    }
  }

  List<SimulationOutput> runSimulation({
    bool excludeEffectDrugs = false,
    Set<String>? onlyGroupIds,
  }) => simulatePk(
    doses: _doses,
    drugsById: _drugs,
    weightKg: _physiology.safeWeightKg,
    physiology: _physiology,
    excludeEffectDrugs: excludeEffectDrugs,
    onlyGroupIds: onlyGroupIds,
  );

  CalibrationBand? getCalibrationBand(SimulationOutput sim) =>
      computeCalibrationBand(
        model: _calibModel,
        sim: sim,
        labResults: _labResults,
      );

  /// Convenience facade computing dynamic SHBG and Vermeulen Free/Bioavailable
  /// E2 predictions for active E2 HRT regimens.
  E2ShbgPrediction? predictE2Shbg({
    List<SimulationOutput>? pkResults,
    Map<String, CalibrationBand>? calibrationBands,
    double? nowH,
  }) {
    final sims = pkResults ?? runSimulation();
    SimulationOutput? e2Sim;
    SimulationOutput? tSim;
    for (final s in sims) {
      final g = s.groupId.trim().toUpperCase();
      if (g == 'E2') e2Sim = s;
      if (g == 'T') tSim = s;
    }
    if (e2Sim == null) return null;

    var effectiveE2 = e2Sim;
    var isCalibrated = false;
    final band =
        calibrationBands?[e2Sim.drugName] ??
        calibrationBands?[e2Sim.groupId] ??
        getCalibrationBand(e2Sim);
    if (band != null && band.calibrated.length == e2Sim.timeH.length) {
      effectiveE2 = applyCalibrationsToSimulationOutputs(
        [e2Sim],
        {e2Sim.drugName: band},
      ).first;
      isCalibrated = true;
    }

    SimulationOutput? effectiveT = tSim;
    if (tSim != null) {
      final tBand =
          calibrationBands?[tSim.drugName] ??
          calibrationBands?[tSim.groupId] ??
          getCalibrationBand(tSim);
      if (tBand != null && tBand.calibrated.length == tSim.timeH.length) {
        effectiveT = applyCalibrationsToSimulationOutputs(
          [tSim],
          {tSim.drugName: tBand},
        ).first;
      }
    }

    return predictE2HrtShbg(
      doses: _doses,
      drugsById: _drugs,
      e2Simulation: effectiveE2,
      tSimulation: effectiveT,
      physiology: _physiology,
      labResults: _labResults,
      nowH: nowH,
      isE2Calibrated: isCalibrated,
    );
  }
}
