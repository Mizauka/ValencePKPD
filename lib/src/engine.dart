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
/// [computeCalibrationBand], and [ValenceUserData] primitives.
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

  DrugRecord? getDrug(String drugId) => _drugs[drugId];

  List<DrugRecord> getAllDrugs() => _drugs.values.toList();

  Map<String, DrugRecord> get drugsById => Map.unmodifiable(_drugs);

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

  ValenceUserData exportUserData() => ValenceUserData(
    weightKg: _weightKg,
    calibrationModel: _calibModel,
    labResults: List.unmodifiable(_labResults),
  );

  void applyUserData(ValenceUserData data) {
    setWeight(data.weightKg);
    _calibModel = data.calibrationModel;
    _labResults
      ..clear()
      ..addAll(data.labResults);
  }

  String serializeUserData() => exportUserData().encodeJsonString();

  void loadUserData(String jsonStr) {
    final parsed = ValenceUserData.tryDecodeJsonString(
      jsonStr,
      fallbackWeightKg: _weightKg,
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
    weightKg: _weightKg,
    excludeEffectDrugs: excludeEffectDrugs,
    onlyGroupIds: onlyGroupIds,
  );

  CalibrationBand? getCalibrationBand(SimulationOutput sim) =>
      computeCalibrationBand(
        model: _calibModel,
        sim: sim,
        labResults: _labResults,
      );
}
