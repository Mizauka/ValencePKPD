import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

DrugRecord _caffeineDrug() => DrugRecord.fromRawJson({
  'drug_id': 'journal_caffeine',
  'name': 'Caffeine',
  'zh_name': '咖啡因',
  'category': 'Stimulant',
  'ddi_class': 'caffeine',
  'pd_mode': 'acute_tolerance',
  'model_type': 'one_compartment',
  'group_id': 'caffeine',
  'dose_unit': 'mg',
  'routes': [
    {'route': 'oral', 'unit': 'mg'},
  ],
  'display_unit': 'mg/L',
  'molecular_weight': 194.19,
  'depot_model': false,
  'parameters': {'ka': 2.0, 'half_life': 5.0, 'vd': 40.0, 'f': 0.99},
  'duration_phases': {
    'onset_h': 0.25,
    'comeup_h': 0.5,
    'peak_h': 2.5,
    'offset_h': 2.0,
    'total_h': 5.0,
  },
});

DrugRecord _clonazepamDrug() => DrugRecord.fromRawJson({
  'drug_id': 'journal_clonazepam',
  'name': 'Clonazepam',
  'zh_name': '氯硝西泮',
  'category': 'Depressant',
  'ddi_class': 'benzodiazepine',
  'pd_mode': 'acute_tolerance',
  'model_type': 'one_compartment',
  'group_id': 'clonazepam',
  'dose_unit': 'mg',
  'routes': [
    {'route': 'oral', 'unit': 'mg'},
  ],
  'display_unit': 'ng/mL',
  'molecular_weight': 315.71,
  'depot_model': false,
  'parameters': {'ka': 1.2, 'half_life': 35.0, 'vd': 180.0, 'f': 0.9},
});

DrugRecord _alcoholDrug() => DrugRecord.fromRawJson({
  'drug_id': 'journal_alcohol',
  'name': 'Alcohol',
  'zh_name': '酒精',
  'category': 'Depressant',
  'ddi_class': 'alcohol_ghb',
  'pd_mode': 'acute_tolerance',
  'model_type': 'widmark_bac',
  'group_id': 'alcohol',
  'dose_unit': 'g',
  'routes': [
    {'route': 'oral', 'unit': 'g'},
  ],
  'display_unit': 'mg/dL',
  'molecular_weight': 46.07,
  'depot_model': false,
  'parameters': {'r_widmark': 0.68, 'beta_elim': 15.0},
});

DrugRecord _sertralineDrug() => DrugRecord.fromRawJson({
  'drug_id': 'journal_sertraline',
  'name': 'Sertraline',
  'zh_name': '舍曲林',
  'category': 'Antidepressant',
  'ddi_class': 'ssri',
  'pd_mode': 'occupancy',
  'model_type': 'one_compartment',
  'group_id': 'sertraline',
  'dose_unit': 'mg',
  'routes': [
    {'route': 'oral', 'unit': 'mg'},
  ],
  'display_unit': 'ng/mL',
  'molecular_weight': 306.23,
  'depot_model': false,
  'parameters': {'ka': 0.5, 'half_life': 26.0, 'vd': 1200.0, 'f': 0.44},
});

void main() {
  group('ValenceEngine PK & Calibration', () {
    test('simulates one-compartment PK curve and OU-Kalman calibration band', () {
      final engine = ValenceEngine();
      engine.setWeight(60.0);
      engine.registerDrugRecords([_caffeineDrug()]);
      const t0 = 500000.0;
      engine.addDose(
        const DoseRecord(
          doseId: 'd1',
          drugId: 'journal_caffeine',
          doseAmount: 200.0,
          timestamp: t0,
          route: 'oral',
        ),
      );

      final sim = engine.runSimulation();
      expect(sim.length, 1);
      final out = sim.first;
      final peak = out.concentrations.reduce((a, b) => a > b ? a : b);
      expect(peak, greaterThan(1.0));
      final concAt2h = interpolateConcentration(
        out.timeH,
        out.concentrations,
        t0 + 2.0,
      );
      expect(concAt2h, isNotNull);
      expect(concAt2h!, greaterThan(0.5));

      engine.setCalibrationModel(CalibrationModelType.ouKalman);
      engine.addLabResult(
        LabResult(
          id: 'lab1',
          timeH: t0 + 2.0,
          concValue: concAt2h * 1.25,
          unit: 'mg/L',
          groupId: 'caffeine',
        ),
      );
      final band = engine.getCalibrationBand(out);
      expect(band, isNotNull);
      expect(band!.calibrated.length, out.timeH.length);
      final calAt2h = interpolateConcentration(
        out.timeH,
        band.calibrated,
        t0 + 2.0,
      );
      expect(calAt2h!, greaterThan(concAt2h));
    });
  });

  group('PD Occupancy, Tolerance ODE & DDI', () {
    test('separates steady-state occupancy from acute tolerance', () {
      final engine = ValenceEngine();
      engine.registerDrugRecords([_sertralineDrug(), _clonazepamDrug()]);
      const baseT = 500000.0;
      for (var day = 0; day < 7; day++) {
        engine.addDose(
          DoseRecord(
            doseId: 'sert-$day',
            drugId: 'journal_sertraline',
            doseAmount: 50.0,
            timestamp: baseT + day * 24.0,
            route: 'oral',
          ),
        );
      }
      engine.addDose(
        const DoseRecord(
          doseId: 'clonaz-1',
          drugId: 'journal_clonazepam',
          doseAmount: 2.0,
          timestamp: baseT + 6 * 24.0,
          route: 'oral',
        ),
      );

      final sim = engine.runSimulation();
      final rawEff = simulateEffectSeries(
        engine.getAllDoses(),
        engine.getDrug,
        pkResults: sim,
        weightKg: engine.getWeight(),
      );
      final tol = computeToleranceStates(
        doses: engine.getAllDoses(),
        resolveDrug: engine.getDrug,
        referenceTimeH: baseT + 6 * 24.0 + 3.0,
        pkResults: sim,
        effectSeries: rawEff,
        weightKg: engine.getWeight(),
      );

      final sertSeries = rawEff.firstWhere((e) => e.drugId == 'journal_sertraline');
      expect(sertSeries.pdMode, PdMode.occupancy);
      expect(
        sertSeries.interpolateIntensity(baseT + 6 * 24.0 + 4.0),
        greaterThan(0.5),
      );
      // Maintenance occupancy drugs do not suffer acute tolerance loss
      expect(tol.any((t) => t.drugId == 'journal_sertraline'), isFalse);
      expect(tol.any((t) => t.drugId == 'journal_clonazepam'), isTrue);
    });

    test('detects high-risk DDI and evaluates dosage tiers', () {
      final clonaz = _clonazepamDrug();
      final alc = _alcoholDrug();
      final byId = {clonaz.drugId: clonaz, alc.drugId: alc};
      const t0 = 500000.0;
      final doses = const [
        DoseRecord(
          doseId: 'a',
          drugId: 'journal_clonazepam',
          doseAmount: 1.5,
          timestamp: t0,
          route: 'oral',
          memberId: 'host',
        ),
        DoseRecord(
          doseId: 'b',
          drugId: 'journal_alcohol',
          doseAmount: 28000.0,
          timestamp: t0 + 0.5,
          route: 'oral',
        ),
      ];
      final warnings = evaluateActiveInteractions(
        doses,
        (id) => byId[id],
        nowH: t0 + 1.0,
      );
      expect(warnings, isNotEmpty);
      expect(warnings.first.severity, DdiSeverity.danger);
      expect(isHighRiskDdi(warnings.first.severity), isTrue);

      final tiers = getDosageTiers(clonaz, 'oral')!;
      expect(evaluateDoseSeverity(0.25, tiers).tier, DoseSeverityTier.light);
      expect(evaluateDoseSeverity(1.5, tiers).tier, DoseSeverityTier.strong);
      expect(evaluateDoseSeverity(3.5, tiers).tier, DoseSeverityTier.danger);
    });

    test('DoseRecord.memberId round-trips and omits null/empty', () {
      const bare = DoseRecord(
        doseId: '1',
        drugId: 'journal_caffeine',
        doseAmount: 100,
        timestamp: 500000,
        route: 'oral',
      );
      expect(bare.toJson().containsKey('member_id'), isFalse);

      const tagged = DoseRecord(
        doseId: '2',
        drugId: 'journal_caffeine',
        doseAmount: 100,
        timestamp: 500000,
        route: 'oral',
        memberId: 'sys_alpha',
      );
      expect(tagged.toJson()['member_id'], 'sys_alpha');
      expect(DoseRecord.fromJson(tagged.toJson()).memberId, 'sys_alpha');
    });

    test('buildPharmacologicalSnapshotAt returns complete immutable snapshot', () {
      final engine = ValenceEngine();
      engine.registerDrugRecords([_clonazepamDrug(), _alcoholDrug()]);
      const t0 = 500000.0;
      engine.addDose(
        const DoseRecord(
          doseId: 's1',
          drugId: 'journal_clonazepam',
          doseAmount: 1.0,
          timestamp: t0,
          route: 'oral',
          memberId: 'alter_1',
        ),
      );
      engine.addDose(
        const DoseRecord(
          doseId: 's2',
          drugId: 'journal_alcohol',
          doseAmount: 28000.0,
          timestamp: t0 + 0.5,
          route: 'oral',
        ),
      );
      final sim = engine.runSimulation();
      final rawEff = simulateEffectSeries(
        engine.getAllDoses(),
        engine.getDrug,
        pkResults: sim,
        weightKg: engine.getWeight(),
      );
      final tol = computeToleranceStates(
        doses: engine.getAllDoses(),
        resolveDrug: engine.getDrug,
        referenceTimeH: t0 + 2.0,
        pkResults: sim,
        effectSeries: rawEff,
        weightKg: engine.getWeight(),
      );
      final eff = applyToleranceToEffectSeries(rawEff, tol);

      final snap = buildPharmacologicalSnapshotAt(
        epochH: t0 + 2.0,
        pkResults: sim,
        calibrationBands: const {},
        effectSeries: eff,
        toleranceStates: tol,
        allDoses: engine.getAllDoses(),
        resolveDrug: engine.getDrug,
      );
      expect(snap.hasHighRiskDdi, isTrue);
      expect(snap.recentDosesWithin24h.length, 2);
      expect(snap.effectFor('journal_clonazepam')?.isActive, isTrue);
      expect(snap.concentrationForGroup('clonazepam')?.effective, greaterThan(0));
    });
  });
}
