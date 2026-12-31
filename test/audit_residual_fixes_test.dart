import 'dart:math' as math;

import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

DrugRecord _drug({
  required String id,
  String modelType = 'one_compartment',
  String displayUnit = 'ng/mL',
  double molecularWeight = 300.0,
  Map<String, double> parameters = const {
    'half_life': 6.0,
    'ka': 1.0,
    'volume_of_distribution': 1.0,
    'bioavailability': 0.9,
  },
  Map<String, dynamic>? extra,
}) => DrugRecord.fromRawJson({
  'drug_id': id,
  'name': id,
  'model_type': modelType,
  'group_id': id,
  'dose_unit': 'mg',
  'display_unit': displayUnit,
  'molecular_weight': molecularWeight,
  'routes': [
    {'route': 'oral', 'unit': 'mg'},
  ],
  'parameters': parameters,
  ...?extra,
});

List<DoseRecord> _dose(String drugId, {double amount = 10.0}) => [
  DoseRecord(
    doseId: 'd1',
    drugId: drugId,
    doseAmount: amount,
    timestamp: 1000.0,
    route: 'oral',
  ),
];

double _trapz(double Function(double tau) f, double tMax, double dt) {
  var sum = 0.0;
  var prev = f(0.0);
  for (var t = dt; t <= tMax + 1e-12; t += dt) {
    final cur = f(t);
    sum += 0.5 * (prev + cur) * dt;
    prev = cur;
  }
  return sum;
}

void main() {
  group('Unknown concentration unit hard-fails on the main path', () {
    test('mgPerMlToUnitFactor throws instead of assuming mg/L or MW=1000', () {
      expect(() => mgPerMlToUnitFactor('bogus/unit'), throwsArgumentError);
      expect(() => mgPerMlToUnitFactor(''), throwsArgumentError);
      expect(() => mgPerMlToUnitFactor('ng/mll'), throwsArgumentError);
      expect(() => mgPerMlToUnitFactor('nmol/L', 0), throwsArgumentError);
      expect(
        () => mgPerMlToUnitFactor('nmol/L', double.nan),
        throwsArgumentError,
      );
      // Legitimate units are unchanged.
      expect(mgPerMlToUnitFactor('mg/L'), closeTo(1e3, 1e-9));
      expect(mgPerMlToUnitFactor('pg/mL'), closeTo(1e9, 1.0));
      expect(
        mgPerMlToUnitFactor('nmol/L', 272.38),
        closeTo(1e9 / 272.38, 1e-3),
      );
    });

    test('simulatePk throws for a misspelled displayUnit', () {
      final drug = _drug(id: 'bad_unit', displayUnit: 'ng/mll');
      expect(
        () => simulatePk(
          doses: _dose('bad_unit'),
          drugsById: {'bad_unit': drug},
          weightKg: 70.0,
        ),
        throwsArgumentError,
      );
    });

    test(
      'simulatePk throws for molar displayUnit without MW, works with MW',
      () {
        final noMw = _drug(
          id: 'molar_no_mw',
          displayUnit: 'nmol/L',
          molecularWeight: 0.0,
        );
        expect(
          () => simulatePk(
            doses: _dose('molar_no_mw'),
            drugsById: {'molar_no_mw': noMw},
            weightKg: 70.0,
          ),
          throwsArgumentError,
        );

        final withMw = _drug(id: 'molar_mw', displayUnit: 'nmol/L');
        final out = simulatePk(
          doses: _dose('molar_mw'),
          drugsById: {'molar_mw': withMw},
          weightKg: 70.0,
        ).first;
        expect(out.concentrations.reduce(math.max), greaterThan(0));
      },
    );

    test('Widmark path throws for a misspelled displayUnit', () {
      final alcohol = _drug(
        id: 'alc_bad',
        modelType: 'widmark_bac',
        displayUnit: 'mg/dll',
        molecularWeight: 46.07,
        parameters: const {
          'half_life': 1.0,
          'volume_of_distribution': 0.615,
          'ka': 2.5,
          'bioavailability': 1.0,
          'widmark_r': 0.615,
        },
      );
      expect(
        () => simulatePk(
          doses: _dose('alc_bad', amount: 14000.0),
          drugsById: {'alc_bad': alcohol},
          weightKg: 70.0,
        ),
        throwsArgumentError,
      );
    });

    test('autoPick/format keep molar units and reject unknown units', () {
      expect(
        () => autoPickConcentrationUnit(10.0, 'bogus/unit'),
        throwsArgumentError,
      );
      final molar = autoPickConcentrationUnit(500.0, 'nmol/L');
      expect(molar.unit, 'nmol/L');
      expect(molar.factor, 1.0);
      expect(formatConcentration(500.0, 'nmol/L'), '500.0 nmol/L');
      // Recognized mass unit outside the candidate set rescales via mg/L:
      // 0.08 % BAC == 80 mg/dL == 800 mg/L, displayed in a mass unit whose
      // factor is relative to % BAC (800 / 0.08 = 10000 for mg/L).
      final bac = autoPickConcentrationUnit(0.08, '% BAC');
      expect(0.08 * bac.factor, closeTo(800.0, 1e-6));
      expect(bac.unit, 'mg/L');
    });
  });

  group('Sublingual branches conserve systemic clearance', () {
    // E2-like parameters; a legacy sl_k_elim in route_params must be ignored.
    const params = <String, double>{
      'sl_ka': 1.8,
      'hydrolysis_k2': 0.0,
      'oral_ka': 0.32,
      'oral_k2': 0.048269,
      'oral_bioavailability': 0.03,
      'k_clear': 0.41,
      'sl_k_elim': 99.0,
    };
    const k3 = 0.41;

    test('AUC per absorbed mg is 1/k3 for both mucosal and swallowed', () {
      final mucosalAuc = _trapz(
        (tau) => sublingualDualAmount(
          tau,
          1.0,
          params,
          1.0,
          const DoseExtras(sublingualTheta: 1.0),
          k3,
        ),
        200.0,
        0.01,
      );
      // 1 mg dose, theta=1, F=1: absorbed = 1 mg.
      expect(mucosalAuc, closeTo(1.0 / k3, (1.0 / k3) * 0.002));

      final swallowedAuc = _trapz(
        (tau) => sublingualDualAmount(
          tau,
          1.0,
          params,
          1.0,
          const DoseExtras(sublingualTheta: 0.0),
          k3,
        ),
        200.0,
        0.01,
      );
      // 1 mg dose, theta=0, oral F=0.03: absorbed = 0.03 mg.
      expect(
        swallowedAuc / 0.03,
        closeTo(1.0 / k3, (1.0 / k3) * 0.002),
      );
      expect(mucosalAuc, closeTo(swallowedAuc / 0.03, mucosalAuc * 0.002));
    });

    test('conservation also holds at depot-like k_clear (former 29x gap)', () {
      const slowK3 = 0.041;
      final mucosalAuc = _trapz(
        (tau) => sublingualDualAmount(
          tau,
          1.0,
          params,
          1.0,
          const DoseExtras(sublingualTheta: 1.0),
          slowK3,
        ),
        500.0,
        0.01,
      );
      expect(mucosalAuc, closeTo(1.0 / slowK3, (1.0 / slowK3) * 0.002));
    });

    test('legacy sl_k_elim parameter has no effect', () {
      const withoutLegacy = <String, double>{
        'sl_ka': 1.8,
        'hydrolysis_k2': 0.0,
        'oral_ka': 0.32,
        'oral_k2': 0.048269,
        'oral_bioavailability': 0.03,
        'k_clear': 0.41,
      };
      for (final tau in [0.1, 0.5, 1.0, 4.0, 24.0]) {
        expect(
          sublingualDualAmount(
            tau,
            2.0,
            params,
            1.0,
            const DoseExtras(sublingualTheta: 0.11),
            k3,
          ),
          sublingualDualAmount(
            tau,
            2.0,
            withoutLegacy,
            1.0,
            const DoseExtras(sublingualTheta: 0.11),
            k3,
          ),
        );
      }
    });
  });

  group('Diagnostic flags reach public results and the snapshot', () {
    DrugRecord twoComp(String id, double halfLife, double k21) => _drug(
      id: id,
      modelType: 'two_compartment',
      parameters: {
        'half_life': halfLife,
        'ka': 1.0,
        'k12': 0.1,
        'k21': k21,
        'volume_of_distribution': 1.0,
        'bioavailability': 0.9,
      },
    );

    test('betaTargetUnreachable propagates simulatePk -> snapshot', () {
      // betaTarget = ln2/13.86 = 0.05 > k21 = 0.04: unreachable, degrades.
      final degraded = twoComp('tc_degraded', 13.86, 0.04);
      final out = simulatePk(
        doses: _dose('tc_degraded'),
        drugsById: {'tc_degraded': degraded},
        weightKg: 70.0,
      ).first;
      expect(out.betaTargetUnreachable, isTrue);

      final snap = buildPharmacologicalSnapshotAt(
        epochH: 1002.0,
        pkResults: [out],
        calibrationBands: const {},
        effectSeries: const [],
        toleranceStates: const [],
        allDoses: const [],
        resolveDrug: (_) => null,
      );
      expect(snap.concentrations.single.betaTargetUnreachable, isTrue);
      expect(snap.anyBetaTargetUnreachable, isTrue);

      // Reachable two-compartment parameters stay clean.
      final ok = twoComp('tc_ok', 43.89, 0.04);
      final okOut = simulatePk(
        doses: _dose('tc_ok'),
        drugsById: {'tc_ok': ok},
        weightKg: 70.0,
      ).first;
      expect(okOut.betaTargetUnreachable, isFalse);
    });

    test('hasUncertaintyBand and CI bounds reach the snapshot point', () {
      const sim = SimulationOutput(
        timeH: [0.0, 1.0, 2.0],
        concentrations: [10.0, 20.0, 15.0],
        drugName: 'G',
        groupId: 'G',
        displayUnit: 'mg/L',
        molecularWeight: 200.0,
      );
      const labs = [
        LabResult(
          id: 'l1',
          timeH: 1.0,
          concValue: 30.0,
          unit: 'mg/L',
          groupId: 'G',
        ),
      ];

      final ratioBand = generateCalibrationBand(
        CalibrationModelType.ratio,
        sim.timeH,
        sim.concentrations,
        labs,
        'mg/L',
        200.0,
      )!;
      final ratioSnap = buildPharmacologicalSnapshotAt(
        epochH: 1.0,
        pkResults: const [sim],
        calibrationBands: {'G': ratioBand},
        effectSeries: const [],
        toleranceStates: const [],
        allDoses: const [],
        resolveDrug: (_) => null,
      );
      final ratioPoint = ratioSnap.concentrations.single;
      expect(ratioPoint.calibrated, closeTo(30.0, 1e-9));
      expect(ratioPoint.hasUncertaintyBand, isFalse);
      expect(ratioPoint.ci95Low, isNull);
      expect(ratioPoint.ci95High, isNull);
      expect(ratioSnap.anyCalibrationWithoutUncertaintyBand, isTrue);

      final ouBand = generateCalibrationBand(
        CalibrationModelType.ouKalman,
        sim.timeH,
        sim.concentrations,
        labs,
        'mg/L',
        200.0,
      )!;
      final ouSnap = buildPharmacologicalSnapshotAt(
        epochH: 1.0,
        pkResults: const [sim],
        calibrationBands: {'G': ouBand},
        effectSeries: const [],
        toleranceStates: const [],
        allDoses: const [],
        resolveDrug: (_) => null,
      );
      final ouPoint = ouSnap.concentrations.single;
      expect(ouPoint.hasUncertaintyBand, isTrue);
      expect(ouPoint.ci95Low, isNotNull);
      expect(ouPoint.ci95Low!, lessThan(ouPoint.calibrated!));
      expect(ouPoint.ci95High!, greaterThan(ouPoint.calibrated!));
      expect(ouPoint.ci68Low!, greaterThan(ouPoint.ci95Low!));
      expect(ouPoint.ci68High!, lessThan(ouPoint.ci95High!));
      expect(ouSnap.anyCalibrationWithoutUncertaintyBand, isFalse);
    });

    test('MAP clearance scaling cannot manufacture beta degradation', () {
      // Baseline near the boundary: beta = ln2/19 = 0.0365, k21 = 0.04.
      // Scaling betaTarget alone by a MAP clMultiplier of ~2 would cross
      // k21 and degrade; homogeneous disposition scaling must not.
      final base = _drug(
        id: 'map_tc',
        modelType: 'two_compartment',
        parameters: const {
          'half_life': 19.0,
          'ka': 1.2,
          'k12': 0.12,
          'k21': 0.04,
          'volume_of_distribution': 1.0,
          'bioavailability': 0.9,
        },
      );
      // "True" individual: homogeneous 2x disposition rates.
      final truth = _drug(
        id: 'map_tc',
        modelType: 'two_compartment',
        parameters: const {
          'half_life': 9.5,
          'ka': 1.2,
          'k12': 0.24,
          'k21': 0.08,
          'volume_of_distribution': 1.0,
          'bioavailability': 0.9,
        },
      );
      final doses = _dose('map_tc');
      final trueSim = simulatePk(
        doses: doses,
        drugsById: {'map_tc': truth},
        weightKg: 70.0,
      ).first;
      expect(trueSim.betaTargetUnreachable, isFalse);
      final labs = [
        for (final dt in [1.0, 2.0, 4.0, 8.0, 16.0, 32.0, 64.0])
          LabResult(
            id: 'lab_$dt',
            timeH: 1000.0 + dt,
            concValue: interpolateConcentration(
              trueSim.timeH,
              trueSim.concentrations,
              1000.0 + dt,
            )!,
            unit: 'ng/mL',
            groupId: 'map_tc',
          ),
      ];
      final est = estimateIndividualPkMap(
        doses: doses,
        drugsById: {'map_tc': base},
        weightKg: 70.0,
        groupId: 'map_tc',
        labResults: labs,
      );
      expect(est, isNotNull);
      expect(est!.clMultiplier, greaterThan(1.3));
      expect(est.clMultiplier, lessThan(2.6));
      expect(est.betaTargetUnreachable, isFalse);
      expect(est.calibratedOutput!.betaTargetUnreachable, isFalse);
    });

    test('MAP surfaces a baseline-unreachable diagnostic', () {
      final degraded = twoComp('map_degraded', 13.86, 0.04);
      final doses = _dose('map_degraded');
      final sim = simulatePk(
        doses: doses,
        drugsById: {'map_degraded': degraded},
        weightKg: 70.0,
      ).first;
      final labs = [
        for (final dt in [2.0, 8.0, 24.0])
          LabResult(
            id: 'lab_$dt',
            timeH: 1000.0 + dt,
            concValue: interpolateConcentration(
              sim.timeH,
              sim.concentrations,
              1000.0 + dt,
            )!,
            unit: 'ng/mL',
            groupId: 'map_degraded',
          ),
      ];
      final est = estimateIndividualPkMap(
        doses: doses,
        drugsById: {'map_degraded': degraded},
        weightKg: 70.0,
        groupId: 'map_degraded',
        labResults: labs,
      );
      expect(est, isNotNull);
      expect(est!.betaTargetUnreachable, isTrue);
      expect(est.calibratedOutput!.betaTargetUnreachable, isTrue);
    });
  });

  group('Legacy active-metabolite formation-rate field is dead', () {
    Map<String, dynamic> fluoxetineJson(double legacyKForm) => {
      'drug_id': 'journal_fluoxetine',
      'name': 'Fluoxetine',
      'model_type': 'one_compartment',
      'group_id': 'fluoxetine',
      'dose_unit': 'mg',
      'display_unit': 'ng/mL',
      'molecular_weight': 309.33,
      'routes': [
        {'route': 'oral', 'unit': 'mg'},
      ],
      'parameters': {
        'half_life': 48.0,
        'ka': 0.8,
        'volume_of_distribution': 25.0,
        'bioavailability': 0.72,
      },
      'active_metabolite': {
        'name': 'Norfluoxetine',
        'formation_frac': 0.75,
        'half_life': 240.0,
        'volume_of_distribution': 25.0,
        'molecular_weight': 295.30,
        // Legacy dataset field: must be ignored and not round-tripped.
        'k_form': legacyKForm,
      },
    };

    test('dataset k_form is ignored, not round-tripped, and inert', () {
      final a = DrugRecord.fromRawJson(fluoxetineJson(0.001), strict: true);
      final b = DrugRecord.fromRawJson(fluoxetineJson(5.0), strict: true);
      final rawMet = a.toRawJson()['active_metabolite'] as Map;
      expect(rawMet.containsKey('k_form'), isFalse);

      final doses = _dose('journal_fluoxetine', amount: 40.0);
      final simA = simulatePk(
        doses: doses,
        drugsById: {'journal_fluoxetine': a},
        weightKg: 70.0,
      ).first;
      final simB = simulatePk(
        doses: doses,
        drugsById: {'journal_fluoxetine': b},
        weightKg: 70.0,
      ).first;
      expect(simA.concentrations, equals(simB.concentrations));
      expect(
        simA.metaboliteConcentrations,
        equals(simB.metaboliteConcentrations),
      );
    });
  });
}
