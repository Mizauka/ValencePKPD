import 'dart:math' as math;

import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

void main() {
  group('Pharmacology audit engine remediation (0.3.0-alpha.5)', () {
    test(
      '#1 MAP clearance calibration scales depot_clearance, oral_ke, and sl_k_elim',
      () {
        final ev = DrugRecord.fromRawJson({
          'drug_id': 'hrt_ev',
          'name': 'Estradiol Valerate',
          'model_type': 'multi_compartment',
          'group_id': 'E2',
          'dose_unit': 'mg',
          'display_unit': 'pg/mL',
          'molecular_weight': 356.5,
          'depot_model': true,
          'routes': [
            {'route': 'injection', 'unit': 'mg'},
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {
            'half_life': -1,
            'volume_of_distribution': 2.0,
            'equivalence_factor': 0.764,
            'frac_fast': 0.4,
            'k1_fast': 0.0216,
            'k1_slow': 0.0138,
            'hydrolysis_k2': 0.07,
            'formation_frac': 0.0623,
            'depot_clearance': 0.041,
            'oral_ka': 0.05,
            'oral_ke': 0.41,
            'oral_bioavailability': 0.03,
          },
        });
        final doses = [
          const DoseRecord(
            doseId: 'd1',
            drugId: 'hrt_ev',
            doseAmount: 5.0,
            timestamp: 100.0,
            route: 'injection',
          ),
        ];

        // Generate synthetic labs from a slower clearance (0.6x) user
        final slowerEv = DrugRecord.fromRawJson({
          ...ev.toRawJson(),
          'parameters': {
            ...ev.parameters,
            'depot_clearance': 0.041 * 0.6,
          },
        });
        final trueSim = simulatePk(
          doses: doses,
          drugsById: {'hrt_ev': slowerEv},
          weightKg: 60.0,
        ).first;
        final labs = [
          for (final t in [112.0, 148.0, 220.0, 280.0])
            LabResult(
              id: 'l_$t',
              timeH: t,
              concValue: interpolateConcentration(
                trueSim.timeH,
                trueSim.concentrations,
                t,
              )!,
              unit: 'pg/mL',
              groupId: 'E2',
            ),
        ];

        final est = estimateIndividualPkMap(
          groupId: 'E2',
          doses: doses,
          drugsById: {'hrt_ev': ev},
          labResults: labs,
          weightKg: 60.0,
        );
        expect(est, isNotNull);
        expect(est!.clMultiplier, lessThan(0.85));
      },
    );

    test(
      '#2 Parent moiety and molar factor are invariant to Map iteration order and honor is_parent',
      () {
        final ester = DrugRecord.fromRawJson({
          'drug_id': 'a_estradiol_ester',
          'name': 'Estradiol Ester',
          'model_type': 'one_compartment',
          'group_id': 'E2',
          'dose_unit': 'mg',
          'display_unit': 'pg/mL',
          'molecular_weight': 356.5,
          'depot_model': false,
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {
            'half_life': 2.0,
            'volume_of_distribution': 2.0,
            'ka': 0.5,
            'bioavailability': 0.1,
          },
        });
        final parent = DrugRecord.fromRawJson({
          'drug_id': 'z_estradiol_base',
          'name': 'Estradiol Base',
          'model_type': 'one_compartment',
          'group_id': 'E2',
          'dose_unit': 'mg',
          'display_unit': 'pg/mL',
          'molecular_weight': 272.38,
          'depot_model': false,
          'is_parent': true,
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {
            'half_life': 2.0,
            'volume_of_distribution': 2.0,
            'ka': 0.5,
            'bioavailability': 0.1,
          },
        });
        expect(parent.isParent, isTrue);
        expect(parent.toRawJson()['is_parent'], isTrue);

        final dose = [
          const DoseRecord(
            doseId: 'd1',
            drugId: 'z_estradiol_base',
            doseAmount: 2.0,
            timestamp: 100.0,
            route: 'oral',
          ),
        ];

        // Put ester FIRST in drugsById map: parent dose must NOT be inflated by 356.5/272.38
        final simEsterFirst = simulatePk(
          doses: dose,
          drugsById: {ester.drugId: ester, parent.drugId: parent},
          weightKg: 60.0,
        ).first;
        final simParentOnly = simulatePk(
          doses: dose,
          drugsById: {parent.drugId: parent},
          weightKg: 60.0,
        ).first;

        final peakBoth = simEsterFirst.concentrations.reduce(math.max);
        final peakOnly = simParentOnly.concentrations.reduce(math.max);
        expect(peakBoth, closeTo(peakOnly, 1e-9));
      },
    );

    test(
      '#3 Concentration units support mg/mL, g/dL, mol/L, reject unknown units cleanly, and convert Widmark displayUnit',
      () {
        expect(tryConvertConcentration(1.0, 'mg/mL', 'mg/L'), closeTo(1000.0, 1e-9));
        expect(tryConvertConcentration(1.0, 'g/dL', 'mg/dL'), closeTo(1000.0, 1e-9));
        expect(
          tryConvertConcentration(1.0, 'mol/L', 'mmol/L', 180.0),
          closeTo(1000.0, 1e-9),
        );
        expect(tryConvertConcentration(10.0, 'bogus/unit', 'mg/L'), isNull);
        expect(tryConvertConcentration(10.0, 'mg/L', 'bogus/unit'), isNull);
        expect(tryMgPerMlToUnitFactor('bogus/unit'), isNull);
        expect(tryMgPerMlToUnitFactor('nmol/L', 0), isNull);

        final alcoholPctBac = DrugRecord.fromRawJson({
          'drug_id': 'alc_pct',
          'name': 'Alcohol',
          'model_type': 'widmark_bac',
          'group_id': 'ALC',
          'dose_unit': 'g',
          'display_unit': '% BAC',
          'molecular_weight': 46.07,
          'depot_model': false,
          'routes': [
            {'route': 'oral', 'unit': 'g'},
          ],
          'parameters': {
            'half_life': 1.0,
            'volume_of_distribution': 0.615,
            'ka': 2.5,
            'bioavailability': 1.0,
            'widmark_r': 0.615,
          },
        });
        final alcoholMgDl = DrugRecord.fromRawJson({
          ...alcoholPctBac.toRawJson(),
          'drug_id': 'alc_mgdl',
          'display_unit': 'mg/dL',
        });
        final dosesPct = [
          const DoseRecord(
            doseId: 'a1',
            drugId: 'alc_pct',
            doseAmount: 14000.0,
            timestamp: 100.0,
            route: 'oral',
          ),
        ];
        final dosesMgDl = [
          const DoseRecord(
            doseId: 'a2',
            drugId: 'alc_mgdl',
            doseAmount: 14000.0,
            timestamp: 100.0,
            route: 'oral',
          ),
        ];
        final outPct = simulatePk(
          doses: dosesPct,
          drugsById: {'alc_pct': alcoholPctBac},
          weightKg: 70.0,
        ).first;
        final outMgDl = simulatePk(
          doses: dosesMgDl,
          drugsById: {'alc_mgdl': alcoholMgDl},
          weightKg: 70.0,
        ).first;
        final peakPct = outPct.concentrations.reduce(math.max);
        final peakMgDl = outMgDl.concentrations.reduce(math.max);
        expect(peakPct, closeTo(peakMgDl / 1000.0, 1e-6));
      },
    );

    test(
      '#4 Two-compartment k21 <= betaTarget flags betaTargetUnreachable and preserves requested half-life',
      () {
        final targetHl = 13.86;
        final params = createTwoCompartment({
          'half_life': targetHl,
          'ka': 1.0,
          'bioavailability': 0.9,
          'k12': 0.1,
          'k21': 0.04,
        });
        expect(params.betaTargetUnreachable, isTrue);
        expect(params.isOneCompDegenerate, isTrue);
        expect(math.ln2 / params.beta, closeTo(targetHl, 1e-6));
      },
    );

    test(
      '#6 Active metabolite uses parentKe pole when kForm differs from parentKe',
      () {
        // Parent ke = 0.4 h^-1, metabolite k_elim = 0.1 h^-1, ka = 1.5 h^-1, fm = 0.5.
        // If kForm = 0.2 (= fm * parentKe), the true ODE peak time depends on parentKe=0.4, NOT 0.2.
        final atFastPole = activeMetaboliteAmount(
          tau: 2.0,
          doseMg: 100.0,
          parentF: 1.0,
          ka: 1.5,
          kForm: 0.2,
          parentKe: 0.4,
          kElimMet: 0.1,
          formationFrac: 0.5,
        );
        final expectedExact = stable3StepAmount(2.0, 100.0, 0.5, 1.5, 0.4, 0.1);
        final wrongPole = stable3StepAmount(2.0, 100.0, 0.5, 1.5, 0.2, 0.1);
        expect(atFastPole, closeTo(expectedExact, 1e-12));
        expect((atFastPole - wrongPole).abs(), greaterThan(5.0));
      },
    );

    test(
      '#8 EC50 flip-flop peak fraction is not clamped to 0.25 and respects equivalence_factor',
      () {
        final flipFlop = DrugRecord.fromRawJson({
          'drug_id': 'ff_test',
          'name': 'FlipFlop',
          'model_type': 'one_compartment',
          'group_id': 'FF',
          'dose_unit': 'mg',
          'display_unit': 'mg/L',
          'molecular_weight': 300.0,
          'depot_model': false,
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'dosage_tiers': {
            'unit': 'mg',
            'light': 5,
            'common': 10,
            'strong': 20,
            'danger': 40,
          },
          'parameters': {
            'half_life': 0.693147, // ke = 1.0
            'volume_of_distribution': 1.0,
            'ka': 0.02, // flip-flop: true peakFrac ~ 0.0185
            'bioavailability': 1.0,
          },
        });
        final sim = simulatePk(
          doses: [
            const DoseRecord(
              doseId: 'f1',
              drugId: 'ff_test',
              doseAmount: 10.0,
              timestamp: 100.0,
              route: 'oral',
            ),
          ],
          drugsById: {'ff_test': flipFlop},
          weightKg: 70.0,
        ).first;
        final ec50 = estimateSubstanceEc50(
          drug: flipFlop,
          pk: sim,
          weightKg: 70.0,
        );
        final simPeak = sim.concentrations.reduce(math.max);
        // Should closely match actual 70kg common-dose peak rather than 13.5x inflated value
        expect(ec50, closeTo(simPeak, simPeak * 0.08));
      },
    );

    test(
      '#9 Smooth SHBG androgen curve, biExponential negative wSlow AUC conservation, ratio CI flag, solveKaFromTmax bounds, and intra-class DDI',
      () {
        // 1. biExponential negative wSlow conserves AUC = D*F/CL
        double trapz(List<double> t, List<double> y) {
          var s = 0.0;
          for (var i = 1; i < t.length; i++) {
            s += 0.5 * (y[i - 1] + y[i]) * (t[i] - t[i - 1]);
          }
          return s;
        }

        final params = {
          'bioavailability': 1.0,
          'ka': 2.0,
          'alpha': 0.2,
          'beta': 0.02,
          'w_fast': 10.0, // w_fast/alpha = 50 > invK10Base = 10 -> negative w_slow
          'volume_of_distribution': 1.0,
          'cl_per_kg': 0.1, // invK10Base = 10 h
        };
        final ts = [for (var i = 0; i <= 2000; i++) i * 0.1];
        final ys = [
          for (final t in ts) biExponentialAmount(t, 100.0, params, 1.0),
        ];
        // Integral of amount(t) dt = Dose * F * invK10Base = 100 * 10 = 1000 mg*h
        expect(trapz(ts, ys), closeTo(1000.0, 20.0));

        // 2. Ratio calibration sets hasUncertaintyBand == false
        final ratioBand = generateCalibrationBand(
          CalibrationModelType.ratio,
          [0.0, 1.0, 2.0],
          [10.0, 20.0, 15.0],
          [
            const LabResult(
              id: 'l1',
              timeH: 1.0,
              concValue: 30.0,
              unit: 'mg/L',
              groupId: 'G',
            ),
          ],
          'mg/L',
          200.0,
        );
        expect(ratioBand, isNotNull);
        expect(ratioBand!.hasUncertaintyBand, isFalse);

        // 3. solveKaFromTmax handles extreme slow and fast regimes
        final slowKa = solveKaFromTmax(0.0005, 4000.0);
        final computedSlowTmax = math.log(slowKa / 0.0005) / (slowKa - 0.0005);
        expect(computedSlowTmax, closeTo(4000.0, 1.0));
        final fastKa = solveKaFromTmax(0.5, 0.01);
        final computedFastTmax = math.log(fastKa / 0.5) / (fastKa - 0.5);
        expect(computedFastTmax, closeTo(0.01, 1e-4));

        // 4. Explicit intra-class DDI rule matches cleanly when configured
        final cfg = DdiConfig.fromJson({
          'classes': [
            {
              'id': 'mood_stabilizer_anticonvulsant',
              'zh_cn': '心境稳定剂',
              'en': 'Mood Stabilizer',
            },
          ],
          'interactions': [
            {
              'a': 'mood_stabilizer_anticonvulsant',
              'b': 'mood_stabilizer_anticonvulsant',
              'severity': 'unsafe',
              'mechanism': 'cyp_metabolic',
              'zh_cn': '丙戊酸显著升高拉莫三嗪浓度',
              'en': 'Valproate strongly increases lamotrigine levels',
              'sources': ['FDA Lamictal Prescribing Information'],
              'reviewed_at': '2026-12',
            },
          ],
        }, strict: true);
        final rule = cfg.lookupInteraction(
          'mood_stabilizer_anticonvulsant',
          'mood_stabilizer_anticonvulsant',
        );
        expect(rule, isNotNull);
        expect(rule!.severity, DdiSeverity.unsafe);

        // 5. SHBG androgen modulation is continuous across T = 100 ng/dL
        final e2 = DrugRecord.fromRawJson({
          'drug_id': 'hrt_e2',
          'name': 'Estradiol',
          'model_type': 'one_compartment',
          'group_id': 'E2',
          'dose_unit': 'mg',
          'display_unit': 'pg/mL',
          'molecular_weight': 272.38,
          'depot_model': false,
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {
            'half_life': 2.0,
            'volume_of_distribution': 2.0,
            'ka': 0.32,
            'bioavailability': 0.03,
            'k_clear': 0.41,
          },
        });
        final e2Doses = [
          for (var d = 0; d < 14; d++)
            DoseRecord(
              doseId: 'e$d',
              drugId: 'hrt_e2',
              doseAmount: 2.0,
              timestamp: 1000.0 + d * 24.0,
              route: 'oral',
            ),
        ];
        final e2Sim = simulatePk(
          doses: e2Doses,
          drugsById: {'hrt_e2': e2},
          weightKg: 60.0,
        ).first;
        SimulationOutput constT(double tVal) => SimulationOutput(
          timeH: e2Sim.timeH,
          concentrations: List<double>.filled(e2Sim.timeH.length, tVal),
          drugName: 'T',
          groupId: 'T',
          displayUnit: 'ng/dL',
          molecularWeight: 288.42,
        );
        final p99 = predictE2HrtShbg(
          doses: e2Doses,
          drugsById: {'hrt_e2': e2},
          e2Simulation: e2Sim,
          tSimulation: constT(99.9),
          nowH: e2Sim.timeH.last - 10.0,
        )!;
        final p1001 = predictE2HrtShbg(
          doses: e2Doses,
          drugsById: {'hrt_e2': e2},
          e2Simulation: e2Sim,
          tSimulation: constT(100.1),
          nowH: e2Sim.timeH.last - 10.0,
        )!;
        expect(
          (p99.currentShbgNmolL - p1001.currentShbgNmolL).abs(),
          lessThan(0.1),
        );
      },
    );
  });
}
