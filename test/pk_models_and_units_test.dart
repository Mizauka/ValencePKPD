import 'dart:convert';
import 'dart:math' as math;

import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

DrugRecord _e2Fixture() => DrugRecord.fromRawJson({
  'drug_id': 'hrt_e2',
  'name': 'Estradiol (E2)',
  'zh_name': '雌二醇',
  'source': 'hrt',
  'model_type': 'one_compartment',
  'group_id': 'E2',
  'dose_unit': 'mg',
  'display_unit': 'pg/mL',
  'molecular_weight': 272.38,
  'depot_model': false,
  'allometric_weight': true,
  'routes': [
    {'route': 'oral', 'unit': 'mg'},
    {'route': 'sublingual', 'unit': 'mg'},
    {'route': 'gel', 'unit': 'mg'},
    {'route': 'patchApply', 'unit': 'µg/d'},
    {'route': 'patchRemove', 'unit': 'mg'},
  ],
  'parameters': {
    'half_life': 13.0,
    'ka': 0.32,
    'k_clear': 0.41,
    'volume_of_distribution': 1.0,
    'bioavailability': 0.03,
  },
  'route_params': {
    'oral': {
      'oral_ka': 0.32,
      'oral_k2': 0.14,
      'oral_ke': 0.41,
      'oral_bioavailability': 0.03,
    },
    'sublingual': {
      'sublingual_dual': 1,
      'sublingual_ka': 1.8,
      'oral_ka': 0.32,
      'oral_k2': 0.14,
      'k_clear': 0.41,
      'oral_bioavailability': 0.03,
      'sublingual_bioavailability': 0.65,
    },
    'gel': {
      'ka': 0.0193,
      'k_clear': 0.41,
      'gel_arm': 0.05,
      'gel_thigh': 0.05,
      'gel_scrotal': 0.25,
    },
    'patchapply': {
      'bioavailability': 1.0,
      'zero_order_patch': 1,
      'k_clear': 0.41,
      'patch_k1': 0.0075,
      'default_wear_h': 84.0,
    },
  },
});

DrugRecord _evFixture() => DrugRecord.fromRawJson({
  'drug_id': 'hrt_ev',
  'name': 'Estradiol Valerate (EV)',
  'zh_name': '戊酸雌二醇',
  'source': 'hrt',
  'model_type': 'multi_compartment',
  'group_id': 'E2',
  'dose_unit': 'mg',
  'display_unit': 'pg/mL',
  'molecular_weight': 356.5,
  'depot_model': true,
  'allometric_weight': true,
  'routes': [
    {'route': 'injection', 'unit': 'mg'},
    {'route': 'sc', 'unit': 'mg'},
    {'route': 'oral', 'unit': 'mg'},
  ],
  'parameters': {
    'half_life': -1,
    'volume_of_distribution': 1.0,
    'equivalence_factor': 0.764,
    'frac_fast': 0.4,
    'k1_fast': 0.0216,
    'k1_slow': 0.0138,
    'hydrolysis_k2': 0.07,
    'formation_frac': 0.0623,
    'depot_clearance': 0.041,
    'oral_ka': 0.32,
    'oral_k2': 0.14,
    'oral_ke': 0.41,
    'oral_bioavailability': 0.03,
  },
});

DrugRecord _cpaFixture() => DrugRecord.fromRawJson({
  'drug_id': 'hrt_cpa',
  'name': 'Cyproterone Acetate (CPA)',
  'zh_name': '醋酸环丙孕酮',
  'source': 'hrt',
  'model_type': 'bi_exponential',
  'group_id': 'CPA',
  'dose_unit': 'mg',
  'display_unit': 'ng/mL',
  'molecular_weight': 416.94,
  'depot_model': false,
  'routes': [
    {'route': 'oral', 'unit': 'mg'},
  ],
  'parameters': {
    'half_life': 43.89,
    'volume_of_distribution': 14.0,
    'bioavailability': 0.88,
    'ka': 0.6,
    'alpha': 0.25,
    'beta': 0.0158,
    'w_fast': 0.72,
  },
});

DrugRecord _trackedOnlyFixture() => DrugRecord.fromRawJson({
  'drug_id': 'hrt_spiro',
  'name': 'Spironolactone',
  'source': 'hrt',
  'model_type': 'tracked_only',
  'tracked_only': true,
  'group_id': 'SPIRO',
  'dose_unit': 'mg',
  'display_unit': 'ng/mL',
  'molecular_weight': 416.57,
  'depot_model': false,
  'routes': [
    {'route': 'oral', 'unit': 'mg'},
  ],
  'parameters': const {},
});

DrugRecord _alcoholFixture() => DrugRecord.fromRawJson({
  'drug_id': 'journal_alcohol',
  'name': 'Alcohol',
  'zh_name': '酒精',
  'model_type': 'widmark_bac',
  'group_id': 'Alcohol',
  'dose_unit': 'g',
  'display_unit': 'mg/dL',
  'molecular_weight': 46.07,
  'depot_model': false,
  'routes': [
    {'route': 'oral', 'unit': 'g'},
  ],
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

DrugRecord _morphineFixture() => DrugRecord.fromRawJson({
  'drug_id': 'journal_morphine',
  'name': 'Morphine',
  'model_type': 'one_compartment',
  'group_id': 'Morphine',
  'dose_unit': 'mg',
  'display_unit': 'ng/mL',
  'molecular_weight': 285.34,
  'depot_model': false,
  'routes': [
    {'route': 'oral', 'unit': 'mg'},
    {'route': 'intravenous', 'unit': 'mg'},
  ],
  'parameters': {
    'half_life': 2.5,
    'ka': 1.2,
    'volume_of_distribution': 3.3,
    'bioavailability': 0.3,
  },
  'route_params': {
    'intravenous': {'iv_bolus': 1, 'bioavailability': 1.0},
  },
});

void main() {
  group('Unit & Concentration Conversions', () {
    test('converts dose units accurately including g, µg, ng, mg/kg, µg/d, and mL', () {
      expect(doseToMg(2, 'g'), closeTo(2000, 1e-6));
      expect(doseToMg(500, 'µg'), closeTo(0.5, 1e-6));
      expect(doseToMg(100, 'ng'), closeTo(0.0001, 1e-8));
      expect(doseToMg(2, 'mL', densityGPerMl: 1.017), closeTo(2034, 1e-4));
      expect(doseToMg(2, 'mg/kg', weightKg: 75), closeTo(150, 1e-6));
      expect(doseToMg(100, 'µg/d'), closeTo(0.1, 1e-6));

      expect(mgToDoseUnit(2000, 'g'), closeTo(2, 1e-6));
      expect(mgToDoseUnit(0.5, 'µg'), closeTo(500, 1e-6));
      expect(mgToDoseUnit(2034, 'mL', densityGPerMl: 1.017), closeTo(2, 1e-4));
      expect(mgToDoseUnit(150, 'mg/kg', weightKg: 75), closeTo(2, 1e-6));
      expect(mgToDoseUnit(0.1, 'µg/d'), closeTo(100, 1e-6));
    });

    test('converts mass and molar concentration units case-insensitively using MW', () {
      final e2Pmol = convertConcentration(100, 'pg/mL', 'pmol/L', 272.38);
      expect(e2Pmol, closeTo(367.134, 0.01));
      expect(convertConcentration(e2Pmol, 'pmol/L', 'pg/mL', 272.38), closeTo(100, 1e-4));
      expect(convertConcentration(e2Pmol, 'pmol/l', 'pg/ml', 272.38), closeTo(100, 1e-4));

      final tNmol = convertConcentration(288.42, 'ng/dL', 'nmol/L', 288.42);
      expect(tNmol, closeTo(10, 1e-4));
      expect(convertConcentration(1, 'nmol/L', 'ng/dL', 288.42), closeTo(28.842, 0.001));

      expect(convertConcentration(100, 'mg/dL', 'g/L'), closeTo(1.0, 1e-5));
      expect(convertConcentration(100, 'mg/dL', '% BAC'), closeTo(0.1, 1e-5));
      expect(formatConcentration(2500, 'pg/mL'), '2.50 ng/mL');
    });
  });

  group('Analytic PK Kernels & Confluent L-Hopital Limits', () {
    test('computes 1-compartment Bateman and continuous confluent limit ka == ke', () {
      final m1 = createOneCompartment({'ka': 0.5, 'k_clear': 0.5, 'bioavailability': 0.8});
      final m2 = createOneCompartment({'ka': 0.5 + 1e-6, 'k_clear': 0.5, 'bioavailability': 0.8});
      expect(oneCompartmentAmount(2, 10, m1), closeTo(oneCompartmentAmount(2, 10, m2), 1e-4));
    });

    test('computes exact 2-compartment macro-rate constants and reduces to 1-comp when k12 == 0', () {
      final mDeg = createTwoCompartment({'half_life': 10, 'ka': 1.0, 'bioavailability': 0.9, 'k12': 0, 'k21': 0.04});
      final m1c = createOneCompartment({'half_life': 10, 'ka': 1.0, 'bioavailability': 0.9});
      for (final tau in [0.5, 2.0, 10.0, 40.0]) {
        expect(twoCompartmentAmount(tau, 12.5, mDeg), closeTo(oneCompartmentAmount(tau, 12.5, m1c), 1e-6));
      }

      final cpa = createTwoCompartment({'half_life': 43.89, 'ka': 0.6, 'bioavailability': 0.88, 'k12': 0.14421, 'k21': 0.04});
      final expectedBeta = math.ln2 / 43.89;
      expect(cpa.beta, closeTo(expectedBeta, 1e-6));
      final k10 = (cpa.alpha * cpa.beta) / cpa.k21;
      expect(cpa.alpha + cpa.beta, closeTo(k10 + 0.14421 + 0.04, 1e-6));
    });

    test('computes continuous L-Hopital confluent limits for 3-compartment depot cascade', () {
      const k = 0.05;
      final exactTriple = analytic3CompartmentCascade(10, 5, 1, k, k, k);
      final nearTriple = analytic3CompartmentCascade(10, 5, 1, k, k + 1e-5, k - 1e-5);
      expect(exactTriple, greaterThan(0));
      expect(exactTriple, closeTo(nearTriple, 1e-3));

      final exactDouble = analytic3CompartmentCascade(10, 5, 1, 0.05, 0.05, 0.02);
      final nearDouble = analytic3CompartmentCascade(10, 5, 1, 0.05, 0.05 + 1e-5, 0.02);
      expect(exactDouble, closeTo(nearDouble, 1e-3));
    });
  });

  group('Pure simulatePk, Route Models, Calibration, Migration & Perf Budget', () {
    final drugs = {
      'hrt_e2': _e2Fixture(),
      'hrt_ev': _evFixture(),
      'hrt_cpa': _cpaFixture(),
      'hrt_spiro': _trackedOnlyFixture(),
      'journal_alcohol': _alcoholFixture(),
      'journal_morphine': _morphineFixture(),
    };

    test('differentiates Estradiol oral, sublingual tiers, and gel sites', () {
      double runSingle(String route, double doseMg, [DoseExtras? extras]) {
        final out = simulatePk(
          doses: [
            DoseRecord(
              doseId: 'd1',
              drugId: 'hrt_e2',
              doseAmount: doseMg,
              timestamp: 1000,
              route: route,
              extras: extras,
            ),
          ],
          drugsById: drugs,
          weightKg: 60,
        ).first;
        return out.concentrations.reduce(math.max);
      }

      final oralPeak = runSingle('oral', 2);
      final slQuick = runSingle('sublingual', 1, const DoseExtras(sublingualTier: SublingualTier.quick));
      final slStandard = runSingle('sublingual', 1, const DoseExtras(sublingualTier: SublingualTier.standard));
      final slStrict = runSingle('sublingual', 1, const DoseExtras(sublingualTier: SublingualTier.strict));
      final gelArm = runSingle('gel', 1.5, const DoseExtras(gelSite: GelSite.arm));
      final gelScrotal = runSingle('gel', 1.5, const DoseExtras(gelSite: GelSite.scrotal));

      expect(slStandard, greaterThan(oralPeak * 3));
      expect(slStrict, greaterThan(slStandard));
      expect(slStandard, greaterThan(slQuick));
      expect(gelScrotal / gelArm, closeTo(5.0, 0.01));
    });

    test('pairs patchApply/patchRemove with removal cutoff and allometric weight scaling', () {
      final out70 = simulatePk(
        doses: const [
          DoseRecord(
            doseId: 'p1',
            drugId: 'hrt_e2',
            doseAmount: 0.1,
            timestamp: 1000,
            route: 'patchApply',
            inputUnit: 'µg/d',
            extras: DoseExtras(releaseRateUgDay: 100),
          ),
          DoseRecord(
            doseId: 'p2',
            drugId: 'hrt_e2',
            doseAmount: 0,
            timestamp: 1048,
            route: 'patchRemove',
          ),
        ],
        drugsById: drugs,
        weightKg: 70,
      ).first;

      final at12 = interpolateConcentration(out70.timeH, out70.concentrations, 1012)!;
      final at47 = interpolateConcentration(out70.timeH, out70.concentrations, 1047.5)!;
      final after8h = interpolateConcentration(out70.timeH, out70.concentrations, 1056)!;
      expect(at12, greaterThan(25));
      expect(at47, greaterThanOrEqualTo(at12));
      expect(after8h, lessThan(at47 * 0.1));

      final out50 = simulatePk(
        doses: const [
          DoseRecord(
            doseId: 'w50',
            drugId: 'hrt_e2',
            doseAmount: 0.1,
            timestamp: 1000,
            route: 'patchApply',
            inputUnit: 'µg/d',
            extras: DoseExtras(releaseRateUgDay: 100, patchWearH: 48),
          ),
        ],
        drugsById: drugs,
        weightKg: 50,
      ).first;
      final ss50 = interpolateConcentration(out50.timeH, out50.concentrations, 1047.5)!;
      expect(ss50 / at47, closeTo(math.pow(70 / 50, 0.75).toDouble(), 0.1));
    });

    test('models IV bolus, saturable Widmark Alcohol BAC, and skips tracked_only drugs', () {
      final mSim = simulatePk(
        doses: const [
          DoseRecord(doseId: 'm1', drugId: 'journal_morphine', doseAmount: 5, timestamp: 1000, route: 'intravenous'),
        ],
        drugsById: drugs,
        weightKg: 60,
      ).first;
      final idxDose = mSim.timeH.indexWhere((t) => t >= 1000);
      expect(mSim.concentrations[idxDose], greaterThan(mSim.concentrations[idxDose + 5]));

      final alcSingle = simulatePk(
        doses: const [
          DoseRecord(doseId: 'a1', drugId: 'journal_alcohol', doseAmount: 25000, timestamp: 1000, route: 'oral', inputUnit: 'g'),
        ],
        drugsById: drugs,
        weightKg: 60,
      ).first;
      final singlePeak = alcSingle.concentrations.reduce(math.max);
      expect(singlePeak, greaterThan(40));
      expect(singlePeak, lessThan(80));

      final alcDouble = simulatePk(
        doses: const [
          DoseRecord(doseId: 'a1', drugId: 'journal_alcohol', doseAmount: 25000, timestamp: 1000, route: 'oral', inputUnit: 'g'),
          DoseRecord(doseId: 'a2', drugId: 'journal_alcohol', doseAmount: 25000, timestamp: 1002, route: 'oral', inputUnit: 'g'),
        ],
        drugsById: drugs,
        weightKg: 60,
      ).first;
      expect(alcDouble.concentrations.reduce(math.max), greaterThan(singlePeak * 1.4));

      expect(
        simulatePk(
          doses: const [
            DoseRecord(doseId: 's1', drugId: 'hrt_spiro', doseAmount: 100, timestamp: 1000, route: 'oral'),
          ],
          drugsById: drugs,
          weightKg: 60,
        ),
        isEmpty,
      );
    });

    test('simulatePk supports dirty onlyGroupIds filtering matching full simulation bit-for-bit', () {
      const doses = [
        DoseRecord(doseId: 'e1', drugId: 'hrt_e2', doseAmount: 2, timestamp: 1000, route: 'oral'),
        DoseRecord(doseId: 'c1', drugId: 'hrt_cpa', doseAmount: 12.5, timestamp: 1000, route: 'oral'),
      ];
      final full = simulatePk(doses: doses, drugsById: drugs, weightKg: 60);
      final onlyCpa = simulatePk(
        doses: doses,
        drugsById: drugs,
        weightKg: 60,
        onlyGroupIds: const {'CPA'},
      );
      expect(full.length, 2);
      expect(onlyCpa.length, 1);
      expect(onlyCpa.first.groupId, 'CPA');
      final fullCpa = full.firstWhere((s) => s.groupId == 'CPA');
      expect(onlyCpa.first.concentrations, equals(fullCpa.concentrations));
    });

    test('calibrates correctly in pmol/L and preserves zero before first dose', () {
      final sim = simulatePk(
        doses: const [
          DoseRecord(doseId: 'ev1', drugId: 'hrt_ev', doseAmount: 5, timestamp: 1000, route: 'injection'),
        ],
        drugsById: drugs,
        weightKg: 60,
      ).first;
      expect(sim.concentrations.first, 0);

      final band = computeCalibrationBand(
        model: CalibrationModelType.ouKalman,
        sim: sim,
        labResults: const [
          LabResult(
            id: 'lab1',
            timeH: 1048,
            concValue: 300 * (1000 / 272.38),
            unit: 'pmol/L',
            groupId: 'E2',
          ),
        ],
      );
      expect(band, isNotNull);
      expect(band!.calibrated.first, 0);
      final mid = sim.timeH.length ~/ 2;
      expect(band.ci95Low[mid], lessThanOrEqualTo(band.ci68Low[mid]));
      expect(band.ci68Low[mid], lessThanOrEqualTo(band.calibrated[mid]));
      expect(band.calibrated[mid], lessThanOrEqualTo(band.ci68High[mid]));
      expect(band.ci68High[mid], lessThanOrEqualTo(band.ci95High[mid]));
    });

    test('ValenceUserData migrates legacy v1 WASM user.json and round-trips v2 cleanly', () {
      final legacy = jsonEncode({
        'weight_kg': 55,
        'calibration': jsonEncode({
          'model': 'ou-kalman',
          'lab_results_json': jsonEncode([
            {'id': '', 'time_h': 495000, 'conc_value': 200, 'unit': 'pg/mL', 'group_id': 'E2'},
          ]),
        }),
      });
      final engine = ValenceEngine()..loadUserData(legacy);
      expect(engine.getWeight(), 55);
      expect(engine.getCalibrationModel(), CalibrationModelType.ouKalman);
      expect(engine.getLabResults().length, 1);
      expect(engine.getLabResults().first.id.isNotEmpty, isTrue);

      final exported = engine.serializeUserData();
      final roundTrip = ValenceEngine()..loadUserData(exported);
      expect(roundTrip.getWeight(), 55);
      expect(roundTrip.getCalibrationModel(), CalibrationModelType.ouKalman);
      expect(roundTrip.getLabResults().length, 1);
      expect(roundTrip.getLabResults().first.concValue, closeTo(200, 1e-6));
    });

    test('simulates 1,600 multi-year doses smoothly within 200ms performance budget', () {
      const baseH = 480000.0;
      final doses = [
        for (var i = 0; i < 1600; i++)
          DoseRecord(
            doseId: 'stress-$i',
            drugId: i % 4 == 0 ? 'hrt_ev' : 'hrt_e2',
            doseAmount: i % 4 == 0 ? 5 : 2,
            timestamp: baseH + i * 12,
            route: i % 4 == 0 ? 'injection' : 'oral',
          ),
      ];

      final sw = Stopwatch()..start();
      final out = simulatePk(doses: doses, drugsById: drugs, weightKg: 60);
      sw.stop();

      expect(out.length, 1);
      expect(out.first.concentrations.length, greaterThanOrEqualTo(400));
      expect(out.first.concentrations.every((v) => v.isFinite && v >= 0), isTrue);
      expect(sw.elapsedMilliseconds, lessThan(200));
    });

    test('interpolateConcentration returns 0 beyond simulation horizon instead of clamping to stale tail', () {
      const times = [100.0, 110.0, 268.0];
      const concs = [0.0, 32.8, 0.00238];

      // Strictly before/after simulation bounds must decay to 0.0.
      expect(interpolateConcentration(times, concs, 50.0), 0.0);
      expect(interpolateConcentration(times, concs, 268.0), 0.00238);
      expect(interpolateConcentration(times, concs, 269.0), 0.0);
      expect(interpolateConcentration(times, concs, 900.0), 0.0);
    });

    test('autoPickConcentrationUnit excludes ng/dL auto-conversion and guards against exceeding 2x targetMax', () {
      // DXM 173.2 ng/mL (0.1732 mg/L) against Estradiol 700 pg/mL anchor stays in ng/mL (173.2), never 17320 ng/dL.
      final dxm = autoPickConcentrationUnit(0.1732, 'mg/L', targetMax: 700);
      expect(dxm.unit, 'ng/mL');
      expect(0.1732 * dxm.factor, closeTo(173.2, 1e-6));

      // Alprazolam 32.8 ng/mL against 900 pg/mL anchor stays in ng/mL (32.8), never 3280 ng/dL.
      final alp = autoPickConcentrationUnit(32.8, 'ng/mL', targetMax: 900);
      expect(alp.unit, 'ng/mL');
      expect(32.8 * alp.factor, closeTo(32.8, 1e-6));
      expect(32.8 * alp.factor, lessThanOrEqualTo(900 * 2.0));

      // Native ng/dL substances (e.g. Testosterone) retain ng/dL cleanly.
      final testo = autoPickConcentrationUnit(500, 'ng/dL', targetMax: 700);
      expect(testo.unit, 'ng/dL');
      expect(500 * testo.factor, closeTo(500, 1e-6));

      // Sub-display dust rounds cleanly to 0 in native unit instead of '0.000 pg/mL'.
      expect(formatConcentration(1e-10, 'ng/mL'), '0 ng/mL');
      expect(formatConcentration(0.0, 'ng/mL'), '0 ng/mL');
    });
  });
}
