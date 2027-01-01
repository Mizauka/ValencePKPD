import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

DdiConfig _fixtureDdiConfig() => DdiConfig.fromJson({
  'journal_only_classes': ['psychedelic', 'opioid'],
  'classes': [
    {
      'id': 'benzodiazepine',
      'zh_cn': '苯二氮䓬',
      'zh_tw': '苯二氮䓬',
      'en': 'Benzodiazepine',
      'ja': 'ベンゾジアゼピン',
      'examples': 'Clonazepam',
    },
    {
      'id': 'alcohol_ghb',
      'zh_cn': '酒精/GHB',
      'zh_tw': '酒精/GHB',
      'en': 'Alcohol/GHB',
      'ja': 'アルコール',
      'examples': 'Alcohol',
    },
    {
      'id': 'lithium',
      'zh_cn': '锂盐',
      'zh_tw': '鋰鹽',
      'en': 'Lithium',
      'ja': 'リチウム',
      'examples': 'Lithium',
    },
    {
      'id': 'psychedelic',
      'zh_cn': '致幻剂',
      'zh_tw': '致幻劑',
      'en': 'Psychedelic',
      'ja': 'サイケデリクス',
      'examples': 'LSD',
    },
    {
      'id': 'antipsychotic',
      'zh_cn': '抗精神病药',
      'zh_tw': '抗精神病藥',
      'en': 'Antipsychotic',
      'ja': '抗精神病薬',
      'examples': 'Risperidone',
    },
    {
      'id': 'opioid',
      'zh_cn': '阿片类',
      'zh_tw': '鴉片類',
      'en': 'Opioid',
      'ja': 'オピオイド',
      'examples': 'Oxycodone',
    },
  ],
  'interactions': [
    {
      'a': 'benzodiazepine',
      'b': 'alcohol_ghb',
      'severity': 'danger',
      'zh_cn': '严重呼吸抑制风险',
      'zh_tw': '嚴重呼吸抑制風險',
      'en': 'Severe respiratory depression',
      'ja': '重篤な呼吸抑制',
      'sources': ['FDA Boxed Warning (Benzodiazepines)', 'TripSit Drug Combinations'],
      'reviewed_at': '2026-12',
    },
    {
      'a': 'lithium',
      'b': 'psychedelic',
      'severity': 'danger',
      'zh_cn': '癫痫与意识丧失极高风险',
      'zh_tw': '癲癇與意識喪失極高風險',
      'en': 'High seizure risk',
      'ja': '発作の極めて高いリスク',
      'sources': ['Nayak et al., Pharmacopsychiatry 2021', 'TripSit Drug Combinations'],
      'reviewed_at': '2026-12',
    },
    {
      'a': 'antipsychotic',
      'b': 'opioid',
      'severity': 'unsafe',
      'zh_cn': '叠加镇静与低血压风险',
      'zh_tw': '疊加鎮靜與低血壓風險',
      'en': 'Additive sedation and hypotension',
      'ja': '鎮静と低血圧の相加作用',
      'sources': ['FDA CNS Depressant Drug Safety Communication', "Stockley's Drug Interactions"],
      'reviewed_at': '2026-12',
    },
  ],
}, strict: true);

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
  'parameters': {
    'ka': 2.0,
    'half_life': 5.0,
    'volume_of_distribution': 0.65,
    'bioavailability': 0.99,
  },
  'duration_phases': {
    'oral': {
      'onset_h': 0.25,
      'comeup_h': 0.5,
      'peak_h': 2.5,
      'offset_h': 2.0,
      'total_h': 5.0,
    },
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
  'parameters': {
    'ka': 1.2,
    'half_life': 35.0,
    'volume_of_distribution': 3.0,
    'bioavailability': 0.9,
  },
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
  'parameters': {
    'widmark_r': 0.615,
    'widmark_vmax_mg_dl_h': 15.0,
    'widmark_km_mg_dl': 5.0,
    'ka': 2.5,
    'half_life': 3.0,
    'volume_of_distribution': 0.615,
    'bioavailability': 1.0,
  },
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
  'parameters': {
    'ka': 0.5,
    'half_life': 26.0,
    'volume_of_distribution': 20.0,
    'bioavailability': 0.44,
  },
});

void main() {
  group('Strict Parsing & DDI SSOT Invariants', () {
    test('DdiConfig.empty contains zero hardcoded rules (JSON SSOT)', () {
      expect(DdiConfig.empty.isEmpty, isTrue);
      expect(DdiConfig.empty.classes, isEmpty);
      expect(DdiConfig.empty.interactions, isEmpty);
    });

    test('DdiConfig.fromJson(strict: true) rejects malformed or dangling rules', () {
      expect(
        () => DdiConfig.fromJson(const {}, strict: true),
        throwsFormatException,
      );
      expect(
        () => DdiConfig.fromJson({
          'classes': [
            {'id': 'a', 'en': 'A'},
          ],
          'interactions': [
            {'a': 'a', 'b': 'missing_class', 'severity': 'danger', 'en': 'Bad'},
          ],
        }, strict: true),
        throwsFormatException,
      );
      expect(
        () => DdiConfig.fromJson({
          'classes': [
            {'id': 'a', 'en': 'A'},
            {'id': 'b', 'en': 'B'},
          ],
          'interactions': [
            {
              'a': 'a',
              'b': 'b',
              'severity': 'typo_level',
              'en': 'Bad',
              'sources': ['Ref'],
              'reviewed_at': '2026-12',
            },
          ],
        }, strict: true),
        throwsFormatException,
      );
      expect(
        () => DdiConfig.fromJson({
          'classes': [
            {'id': 'a', 'en': 'A'},
            {'id': 'b', 'en': 'B'},
          ],
          'interactions': [
            {'a': 'a', 'b': 'b', 'severity': 'danger', 'en': 'No provenance'},
          ],
        }, strict: true),
        throwsFormatException,
      );
    });

    test('DrugRecord.fromRawJson fails loudly on missing/invalid fields by default', () {
      expect(
        () => DrugRecord.fromRawJson({
          'name': 'No ID',
          'model_type': 'one_compartment',
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {'half_life': 4, 'ka': 1},
        }),
        throwsFormatException,
      );
      expect(
        () => DrugRecord.fromRawJson({
          'drug_id': 'bad_model',
          'name': 'Bad Model',
          'model_type': '1-compartment',
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {'half_life': 4, 'ka': 1},
        }),
        throwsFormatException,
      );
      expect(
        () => DrugRecord.fromRawJson({
          'drug_id': 'no_routes',
          'name': 'No Routes',
          'model_type': 'one_compartment',
          'routes': const [],
          'parameters': {'half_life': 4, 'ka': 1},
        }),
        throwsFormatException,
      );
      expect(
        () => DrugRecord.fromRawJson({
          'drug_id': 'neg_hl',
          'name': 'Negative Half-Life',
          'model_type': 'one_compartment',
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {'half_life': -2, 'ka': 1},
        }),
        throwsFormatException,
      );
      expect(
        () => DrugRecord.fromRawJson({
          'drug_id': 'bad_bio',
          'name': 'Over 100% Bio',
          'model_type': 'one_compartment',
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {'half_life': 4, 'ka': 1, 'bioavailability': 1.5},
        }),
        throwsFormatException,
      );
      // Explicit non-strict escape hatch still works when requested
      final lenient = DrugRecord.fromRawJson(
        {'drug_id': 'legacy_id', 'name': 'Legacy'},
        strict: false,
      );
      expect(lenient.modelType, ModelType.oneCompartment);
      expect(lenient.routes.first.route, 'oral');
    });
  });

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

  group('PD Occupancy, Tolerance ODE, DDI & Snapshot', () {
    final ddiConfig = _fixtureDdiConfig();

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
        config: ddiConfig,
        nowH: t0 + 1.0,
      );
      expect(warnings, isNotEmpty);
      expect(warnings.first.severity, DdiSeverity.danger);
      expect(isHighRiskDdi(warnings.first.severity), isTrue);
      expect(warnings.first.reviewedAt, '2026-12');
      expect(warnings.first.sources, isNotEmpty);

      // Without rules (DdiConfig.empty), zero warnings are fabricated
      expect(
        evaluateActiveInteractions(doses, (id) => byId[id], nowH: t0 + 1.0),
        isEmpty,
      );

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
        ddiConfig: ddiConfig,
      );
      expect(snap.hasHighRiskDdi, isTrue);
      expect(snap.hasElevatedHarmRisk, isTrue);
      expect(snap.recentDosesWithin24h.length, 2);
      expect(snap.recentDosesForMember('alter_1').length, 1);
      expect(
        snap.doseLoadFor('journal_clonazepam')?.evaluation.tier,
        DoseSeverityTier.common,
      );
      expect(snap.effectFor('journal_clonazepam')?.isActive, isTrue);
      expect(
        snap.concentrationForGroup('clonazepam')?.effective,
        greaterThan(0),
      );
    });

    test(
      'buildPharmacologicalSnapshotAt uses calibrated PK tails for DDI while preserving raw predicted concentrations',
      () {
        final engine = ValenceEngine();
        engine.registerDrugRecords([_clonazepamDrug(), _alcoholDrug()]);
        const t0 = 500000.0;
        engine.addDose(
          const DoseRecord(
            doseId: 'cal-s1',
            drugId: 'journal_clonazepam',
            doseAmount: 1.0,
            timestamp: t0,
            route: 'oral',
          ),
        );
        engine.addDose(
          const DoseRecord(
            doseId: 'cal-s2',
            drugId: 'journal_alcohol',
            doseAmount: 28000.0,
            timestamp: t0 + 180.0,
            route: 'oral',
          ),
        );
        final sim = engine.runSimulation();
        final clonSim = sim.firstWhere((r) => r.groupId == 'clonazepam');
        final rawAt24 = interpolateConcentration(
          clonSim.timeH,
          clonSim.concentrations,
          t0 + 24.0,
        )!;
        final band = computeCalibrationBand(
          model: CalibrationModelType.ratio,
          sim: clonSim,
          labResults: [
            LabResult(
              id: 'lab-high',
              timeH: t0 + 24.0,
              concValue: rawAt24 * 3.0,
              unit: clonSim.displayUnit,
              groupId: clonSim.groupId,
            ),
          ],
        )!;
        final bands = {clonSim.drugName: band};
        final calibratedPk = applyCalibrationsToSimulationOutputs(sim, bands);
        final evalH = t0 + 181.0;

        final expectedDdi = evaluateActiveInteractions(
          engine.getAllDoses(),
          engine.getDrug,
          config: ddiConfig,
          nowH: evalH,
          weightKg: engine.getWeight(),
          pkResults: calibratedPk,
        );

        final snapExplicit = buildPharmacologicalSnapshotAt(
          epochH: evalH,
          pkResults: sim,
          calibratedPkResults: calibratedPk,
          calibrationBands: bands,
          effectSeries: const [],
          toleranceStates: const [],
          allDoses: engine.getAllDoses(),
          resolveDrug: engine.getDrug,
          ddiConfig: ddiConfig,
          weightKg: engine.getWeight(),
        );
        final snapDerived = buildPharmacologicalSnapshotAt(
          epochH: evalH,
          pkResults: sim,
          calibrationBands: bands,
          effectSeries: const [],
          toleranceStates: const [],
          allDoses: engine.getAllDoses(),
          resolveDrug: engine.getDrug,
          ddiConfig: ddiConfig,
          weightKg: engine.getWeight(),
        );

        expect(
          snapExplicit.activeDdiWarnings.map((w) => w.id).toList(),
          equals(expectedDdi.map((w) => w.id).toList()),
        );
        expect(
          snapDerived.activeDdiWarnings.map((w) => w.id).toList(),
          equals(expectedDdi.map((w) => w.id).toList()),
        );
        if (expectedDdi.isNotEmpty) {
          expect(
            snapExplicit.activeDdiWarnings.first.activeUntilH,
            closeTo(expectedDdi.first.activeUntilH, 1e-6),
          );
          expect(
            snapDerived.activeDdiWarnings.first.activeUntilH,
            closeTo(expectedDdi.first.activeUntilH, 1e-6),
          );
        }

        final concPt = snapExplicit.concentrationForGroup('clonazepam')!;
        expect(concPt.hasCalibration, isTrue);
        expect(concPt.calibrated!, greaterThan(concPt.predicted));
      },
    );

    test(
      'detects Lithium + Psychedelic danger DDI, Antipsychotic + Opioid unsafe DDI, and 24h danger dose load',
      () {
        final lithium = DrugRecord.fromRawJson({
          'drug_id': 'journal_lithium',
          'name': 'Lithium',
          'category': 'Other',
          'model_type': 'one_compartment',
          'group_id': 'lithium',
          'dose_unit': 'mg',
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'display_unit': 'mg/L',
          'molecular_weight': 6.94,
          'depot_model': false,
          'parameters': {
            'ka': 1.0,
            'half_life': 24.0,
            'volume_of_distribution': 0.75,
            'bioavailability': 1.0,
          },
        });
        final lsd = DrugRecord.fromRawJson({
          'drug_id': 'journal_lsd',
          'name': 'LSD',
          'category': 'Psychedelic',
          'ddi_class': 'psychedelic',
          'model_type': 'one_compartment',
          'group_id': 'lsd',
          'dose_unit': 'µg',
          'routes': [
            {'route': 'oral', 'unit': 'µg'},
          ],
          'display_unit': 'ng/mL',
          'molecular_weight': 323.43,
          'depot_model': false,
          'parameters': {
            'ka': 1.2,
            'half_life': 3.6,
            'volume_of_distribution': 0.65,
            'bioavailability': 0.71,
          },
        });
        final risperidone = DrugRecord.fromRawJson({
          'drug_id': 'journal_risperidone',
          'name': 'Risperidone',
          'category': 'Antipsychotic',
          'model_type': 'one_compartment',
          'group_id': 'risperidone',
          'dose_unit': 'mg',
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'display_unit': 'ng/mL',
          'molecular_weight': 410.49,
          'depot_model': false,
          'parameters': {
            'ka': 1.5,
            'half_life': 20.0,
            'volume_of_distribution': 1.5,
            'bioavailability': 0.7,
          },
        });
        final oxycodone = DrugRecord.fromRawJson({
          'drug_id': 'journal_oxycodone',
          'name': 'Oxycodone',
          'category': 'Opioid',
          'ddi_class': 'opioid',
          'model_type': 'one_compartment',
          'group_id': 'oxycodone',
          'dose_unit': 'mg',
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'display_unit': 'ng/mL',
          'molecular_weight': 315.36,
          'depot_model': false,
          'parameters': {
            'ka': 1.5,
            'half_life': 4.0,
            'volume_of_distribution': 3.0,
            'bioavailability': 0.65,
          },
        });

        expect(classifyDrugDdiGroup(lithium), 'lithium');
        expect(classifyDrugDdiGroup(risperidone), 'antipsychotic');

        const t0 = 500000.0;
        final byId = {
          lithium.drugId: lithium,
          lsd.drugId: lsd,
          risperidone.drugId: risperidone,
          oxycodone.drugId: oxycodone,
        };
        final liLsdDdi = evaluateActiveInteractions(
          const [
            DoseRecord(
              doseId: 'li-1',
              drugId: 'journal_lithium',
              doseAmount: 600,
              timestamp: t0,
              route: 'oral',
            ),
            DoseRecord(
              doseId: 'lsd-1',
              drugId: 'journal_lsd',
              doseAmount: 0.1,
              timestamp: t0 + 1,
              route: 'oral',
            ),
          ],
          (id) => byId[id],
          config: ddiConfig,
          nowH: t0 + 2,
        );
        expect(liLsdDdi.any((w) => w.severity == DdiSeverity.danger), isTrue);

        final apOpiDdi = evaluateActiveInteractions(
          const [
            DoseRecord(
              doseId: 'ap-1',
              drugId: 'journal_risperidone',
              doseAmount: 2,
              timestamp: t0,
              route: 'oral',
            ),
            DoseRecord(
              doseId: 'op-1',
              drugId: 'journal_oxycodone',
              doseAmount: 50,
              timestamp: t0 + 1,
              route: 'oral',
            ),
          ],
          (id) => byId[id],
          config: ddiConfig,
          nowH: t0 + 2,
        );
        expect(apOpiDdi.any((w) => w.severity == DdiSeverity.unsafe), isTrue);

        final dangerSnap = buildPharmacologicalSnapshotAt(
          epochH: t0 + 2,
          pkResults: const [],
          calibrationBands: const {},
          effectSeries: const [],
          toleranceStates: const [],
          allDoses: const [
            DoseRecord(
              doseId: 'op-hi',
              drugId: 'journal_oxycodone',
              doseAmount: 50,
              timestamp: t0 + 1,
              route: 'oral',
            ),
          ],
          resolveDrug: (id) => byId[id],
          ddiConfig: ddiConfig,
        );
        expect(dangerSnap.hasDangerDose, isTrue);
        expect(dangerSnap.hasElevatedHarmRisk, isTrue);
        expect(dangerSnap.dangerDoseLoads.first.drugId, 'journal_oxycodone');
      },
    );

    test(
      'lithium carbonate and psychiatric prescriptions evaluate clinical dosage tiers accurately',
      () {
        final liCarb = DrugRecord.fromRawJson({
          'drug_id': 'journal_lithium_carbonate',
          'name': 'Lithium carbonate',
          'zh_name': '碳酸锂',
          'category': 'Antidepressant',
          'ddi_class': 'lithium',
          'pd_mode': 'occupancy',
          'model_type': 'one_compartment',
          'group_id': 'lithium_carbonate',
          'dose_unit': 'mg',
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'display_unit': 'mg/L',
          'molecular_weight': 73.89,
          'depot_model': false,
          'parameters': {
            'ka': 0.65,
            'half_life': 20.0,
            'volume_of_distribution': 0.8,
            'bioavailability': 1.0,
          },
        });
        final tiers = getDosageTiers(liCarb, 'oral');
        expect(tiers, isNotNull);
        expect(tiers!.scope, 'daily');
        expect(tiers.maxDaily, 1800);
        expect(tiers.common, 900);
        expect(tiers.strong, 1500);
        expect(tiers.danger, 2100);

        // 900 mg maintenance/acute lithium carbonate must be common (2 dots), NOT danger 12.0x
        final eval900 = evaluateDoseSeverity(900, tiers);
        expect(eval900.tier, DoseSeverityTier.common);
        expect(eval900.dots, 2);

        // 1500 mg acute upper limit is strong (3 dots), 2100+ mg triggers danger
        expect(
          evaluateDoseSeverity(1500, tiers).tier,
          DoseSeverityTier.strong,
        );
        expect(
          evaluateDoseSeverity(2100, tiers).tier,
          DoseSeverityTier.danger,
        );
      },
    );

    test(
      'data-driven JSON dosage_tiers (with per-route overrides) and DrugPackageInsert parse cleanly',
      () {
        final e2 = DrugRecord.fromRawJson({
          'drug_id': 'hrt_e2',
          'name': 'Estradiol',
          'zh_name': '雌二醇',
          'category': 'Endocrine',
          'model_type': 'one_compartment',
          'group_id': 'e2',
          'dose_unit': 'mg',
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
            {'route': 'patchApply', 'unit': 'µg/d'},
          ],
          'display_unit': 'pg/mL',
          'molecular_weight': 272.38,
          'depot_model': false,
          'parameters': {
            'ka': 0.32,
            'half_life': 13.0,
            'volume_of_distribution': 2.0,
            'bioavailability': 0.03,
          },
          'dosage_tiers': {
            'unit': 'mg',
            'light': 1,
            'common': 2,
            'strong': 6,
            'danger': 12,
            'max_daily': 8,
            'source': 'FDA DailyMed SPL / Endocrine Society',
            'routes': {
              'patchapply': {
                'unit': 'µg/d',
                'light': 25,
                'common': 100,
                'strong': 200,
                'danger': 400,
                'source': 'FDA DailyMed SPL',
              },
            },
          },
        });

        final oralTiers = getDosageTiers(e2, 'oral')!;
        expect(oralTiers.unit, 'mg');
        expect(oralTiers.common, 2);
        expect(oralTiers.maxDaily, 8);
        expect(oralTiers.source, 'FDA DailyMed SPL / Endocrine Society');

        final patchTiers = getDosageTiers(e2, 'patchApply')!;
        expect(patchTiers.unit, 'µg/d');
        expect(patchTiers.common, 100);
        expect(patchTiers.danger, 400);

        final insert = DrugPackageInsert.fromJson('hrt_e2', {
          'source': 'FDA DailyMed SPL',
          'source_type': 'fda_spl',
          'source_url': 'https://dailymed.nlm.nih.gov/dailymed/drugInfo.cfm?setid=abc',
          'indications': 'Estrogen replacement therapy.',
          'dosage_and_administration': 'Oral 1 to 2 mg daily.',
        });
        expect(insert.hasContent, isTrue);
        expect(insert.sourceType, 'fda_spl');
        expect(insert.toJson()['indications'], 'Estrogen replacement therapy.');
      },
    );
  });
}
