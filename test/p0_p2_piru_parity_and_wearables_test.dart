import 'dart:math' as math;

import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

double _trapezoidAuc(List<double> t, List<double> c) {
  var area = 0.0;
  final n = math.min(t.length, c.length);
  for (var i = 1; i < n; i++) {
    final dt = t[i] - t[i - 1];
    if (dt > 0) {
      area += 0.5 * (c[i - 1] + c[i]) * dt;
    }
  }
  return area;
}

double _peakValue(List<double> ys) =>
    ys.isEmpty ? 0.0 : ys.reduce((a, b) => a > b ? a : b);

double _peakTimeH(List<double> t, List<double> ys) {
  var bestIdx = 0;
  for (var i = 1; i < ys.length; i++) {
    if (ys[i] > ys[bestIdx]) bestIdx = i;
  }
  return t.isEmpty ? 0.0 : t[bestIdx];
}

DrugRecord _drug(String id, Map<String, dynamic> fields) =>
    DrugRecord.fromRawJson({'drug_id': id, ...fields}, strict: true);

void main() {
  group('P0.1 — 3-timescale log-shift tolerance, safety gap, Gaddum & modulation', () {
    DrugRecord buildOpioid() => _drug('morphine_test', {
      'name': 'Morphine',
      'ddi_class': 'opioid',
      'model_type': 'one_compartment',
      'group_id': 'morphine',
      'dose_unit': 'mg',
      'display_unit': 'ng/mL',
      'molecular_weight': 285.34,
      'routes': [
        {'route': 'oral'},
      ],
      'parameters': {
        'ka': 1.4,
        'half_life': 3.0,
        'volume_of_distribution': 3.3,
        'bioavailability': 0.32,
      },
      'dosage_tiers': {
        'unit': 'mg',
        'threshold': 5,
        'light': 10,
        'common': 20,
        'strong': 40,
        'danger': 80,
      },
    });

    DrugRecord buildKetamineModulator() => _drug('ketamine_mod', {
      'name': 'Ketamine',
      'ddi_class': 'dissociative',
      'model_type': 'one_compartment',
      'group_id': 'ketamine',
      'dose_unit': 'mg',
      'display_unit': 'ng/mL',
      'molecular_weight': 237.73,
      'routes': [
        {'route': 'oral'},
      ],
      'parameters': {
        'ka': 1.8,
        'half_life': 2.5,
        'volume_of_distribution': 3.0,
        'bioavailability': 0.20,
      },
      'tolerance_model': {
        'receptor_class': 'nmda_antagonist',
        'modulates': [
          {'target_class': 'mu_opioid', 'mu_factor': 0.45},
        ],
      },
    });

    test('single opioid dose accrues acute/adaptive shift while deep gate stays near zero', () {
      final opioid = buildOpioid();
      final drugs = {opioid.drugId: opioid};
      final doses = const [
        DoseRecord(
          doseId: 'd1',
          drugId: 'morphine_test',
          doseAmount: 25.0,
          timestamp: 0.0,
          route: 'oral',
        ),
      ];
      final pk = simulatePk(doses: doses, drugsById: drugs, weightKg: 70.0);
      final states = computeToleranceStates(
        doses: doses,
        resolveDrug: (id) => drugs[id],
        referenceTimeH: 6.0,
        pkResults: pk,
        weightKg: 70.0,
      );
      expect(states, hasLength(1));
      final st = states.first;
      expect(st.layered, isNotNull);
      expect(st.layered!.sAcuteNow, greaterThan(0.01));
      expect(st.layered!.sDeepNow, lessThan(0.005));
      expect(st.layeredShiftFactor, greaterThan(1.02));
    });

    test('28-day heavy chronic opioid regimen opens deep layer and widens respiratory safety vulnerability gap', () {
      final opioid = buildOpioid();
      final drugs = {opioid.drugId: opioid};
      final doses = <DoseRecord>[
        for (var day = 0; day < 28; day++)
          for (var slot = 0; slot < 3; slot++)
            DoseRecord(
              doseId: 'd_${day}_$slot',
              drugId: 'morphine_test',
              doseAmount: 55.0,
              timestamp: day * 24.0 + slot * 8.0,
              route: 'oral',
            ),
      ];
      final pk = simulatePk(doses: doses, drugsById: drugs, weightKg: 70.0);
      final states = computeToleranceStates(
        doses: doses,
        resolveDrug: (id) => drugs[id],
        referenceTimeH: 28 * 24.0,
        pkResults: pk,
        weightKg: 70.0,
      );
      final st = states.first;
      expect(st.layered!.sDeepNow, greaterThan(0.02));
      expect(st.layeredShiftFactor, greaterThan(2.0));
      expect(st.safetyShiftFactor, isNotNull);
      expect(st.safetyShiftFactor!, lessThan(st.layeredShiftFactor));
      expect(st.safetyVulnerabilityGap, isNotNull);
      expect(st.safetyVulnerabilityGap!, greaterThan(1.35));
    });

    test('NMDA antagonist cross-class modulation edge attenuates concurrent mu-opioid adaptive tolerance', () {
      final opioid = buildOpioid();
      final ket = buildKetamineModulator();
      final drugs = {opioid.drugId: opioid, ket.drugId: ket};

      final opioidOnlyDoses = [
        for (var day = 0; day < 7; day++)
          DoseRecord(
            doseId: 'op_$day',
            drugId: opioid.drugId,
            doseAmount: 30.0,
            timestamp: day * 24.0,
            route: 'oral',
          ),
      ];
      final comboDoses = [
        ...opioidOnlyDoses,
        for (var day = 0; day < 7; day++)
          DoseRecord(
            doseId: 'ket_$day',
            drugId: ket.drugId,
            doseAmount: 40.0,
            timestamp: day * 24.0,
            route: 'oral',
          ),
      ];

      final soloPk = simulatePk(
        doses: opioidOnlyDoses,
        drugsById: drugs,
        weightKg: 70.0,
      );
      final soloState = computeToleranceStates(
        doses: opioidOnlyDoses,
        resolveDrug: (id) => drugs[id],
        referenceTimeH: 7 * 24.0,
        pkResults: soloPk,
        weightKg: 70.0,
      ).singleWhere((s) => s.drugId == opioid.drugId);

      final comboPk = simulatePk(
        doses: comboDoses,
        drugsById: drugs,
        weightKg: 70.0,
      );
      final comboState = computeToleranceStates(
        doses: comboDoses,
        resolveDrug: (id) => drugs[id],
        referenceTimeH: 7 * 24.0,
        pkResults: comboPk,
        weightKg: 70.0,
      ).singleWhere((s) => s.drugId == opioid.drugId);

      expect(
        comboState.layered!.sAdaptiveNow,
        lessThan(soloState.layered!.sAdaptiveNow * 0.85),
      );
    });

    test('Gaddum competitive cross-occupancy: high-affinity partial agonist displaces full agonist ceiling', () {
      expect(gaddumCompetitiveOccupancy([5.0]), closeTo(5.0 / 6.0, 1e-9));
      final fullAlone = gaddumCompetitiveEfficacyDrive([
        (ratio: 10.0 / 2.0, intrinsicEfficacy: 1.0),
      ]);
      final withPartialBuprenorphine = gaddumCompetitiveEfficacyDrive([
        (ratio: 10.0 / 2.0, intrinsicEfficacy: 1.0),
        (ratio: 20.0 / 0.4, intrinsicEfficacy: 0.35),
      ]);
      expect(fullAlone, greaterThan(0.80));
      expect(withPartialBuprenorphine, lessThan(fullAlone * 0.60));
    });

    test('MDMA serotonergic releaser accrues slow TPH synthesis depletion pool', () {
      final mdma = _drug('mdma_test', {
        'name': 'MDMA',
        'ddi_class': 'mdma_empathogen',
        'model_type': 'one_compartment',
        'group_id': 'mdma',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 193.25,
        'routes': [
          {'route': 'oral'},
        ],
        'parameters': {
          'ka': 1.2,
          'half_life': 8.0,
          'volume_of_distribution': 5.5,
          'bioavailability': 0.75,
        },
        'tolerance_model': {
          'receptor_class': 'serotonergic_releaser',
          'suppresses_serotonin_synthesis': true,
        },
      });
      final drugs = {mdma.drugId: mdma};
      final doses = const [
        DoseRecord(
          doseId: 'm1',
          drugId: 'mdma_test',
          doseAmount: 140.0,
          timestamp: 0.0,
          route: 'oral',
        ),
      ];
      final pk = simulatePk(doses: doses, drugsById: drugs, weightKg: 70.0);
      final states = computeToleranceStates(
        doses: doses,
        resolveDrug: (id) => drugs[id],
        referenceTimeH: 36.0,
        pkResults: pk,
        weightKg: 70.0,
      );
      expect(states.first.layered!.sSynthesisNow, greaterThan(0.05));
    });
  });

  group('P0.2 — Multi-phase XR release profiles, meal lag & intake duration convolution', () {
    test('dual-bead XR and OROS ascending zero-order conserve total AUC while reshaping peaks', () {
      Map<String, dynamic> baseMph(Map<String, dynamic>? releaseProfile) => {
        'name': 'Methylphenidate',
        'ddi_class': 'stimulant',
        'model_type': 'one_compartment',
        'group_id': 'mph',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 233.31,
        'meal_lag_scale': 1.0,
        'routes': [
          {'route': 'oral'},
        ],
        'parameters': {
          'ka': 1.6,
          'half_life': 3.0,
          'volume_of_distribution': 2.65,
          'bioavailability': 0.30,
        },
        'release_profile': ?releaseProfile,
      };

      final ir = _drug('mph_ir', baseMph(null));
      final dualBead = _drug(
        'mph_la',
        baseMph({
          'phases': [
            {'kind': 'first_order', 'fraction': 0.50, 'lag_h': 0.0, 'ka': 1.6},
            {'kind': 'first_order', 'fraction': 0.50, 'lag_h': 4.0, 'ka': 1.4},
          ],
        }),
      );
      final oros = _drug(
        'mph_oros',
        baseMph({
          'phases': [
            {'kind': 'first_order', 'fraction': 0.22, 'lag_h': 0.0, 'ka': 1.6},
            {
              'kind': 'zero_order',
              'fraction': 0.78,
              'lag_h': 1.0,
              'duration_h': 8.0,
              'ascending': true,
            },
          ],
        }),
      );

      final irSim = simulatePk(
        doses: const [
          DoseRecord(
            doseId: '1',
            drugId: 'mph_ir',
            doseAmount: 36.0,
            timestamp: 0.0,
            route: 'oral',
          ),
        ],
        drugsById: {'mph_ir': ir},
        weightKg: 70.0,
      ).single;

      final laSim = simulatePk(
        doses: const [
          DoseRecord(
            doseId: '2',
            drugId: 'mph_la',
            doseAmount: 36.0,
            timestamp: 0.0,
            route: 'oral',
          ),
        ],
        drugsById: {'mph_la': dualBead},
        weightKg: 70.0,
      ).single;

      final orosSim = simulatePk(
        doses: const [
          DoseRecord(
            doseId: '3',
            drugId: 'mph_oros',
            doseAmount: 36.0,
            timestamp: 0.0,
            route: 'oral',
          ),
        ],
        drugsById: {'mph_oros': oros},
        weightKg: 70.0,
      ).single;

      final aucIr = _trapezoidAuc(irSim.timeH, irSim.concentrations);
      final aucLa = _trapezoidAuc(laSim.timeH, laSim.concentrations);
      final aucOros = _trapezoidAuc(orosSim.timeH, orosSim.concentrations);

      expect(aucLa, closeTo(aucIr, aucIr * 0.02));
      expect(aucOros, closeTo(aucIr, aucIr * 0.02));
      expect(
        _peakValue(laSim.concentrations),
        lessThan(_peakValue(irSim.concentrations) * 0.72),
      );
      expect(_peakTimeH(orosSim.timeH, orosSim.concentrations), greaterThan(5.0));
    });

    test('full meal gastric-emptying lag shifts oral Tmax; consumptionDurationH smooths Cmax', () {
      final drug = _drug('dex_test', {
        'name': 'Dexamfetamine',
        'ddi_class': 'stimulant',
        'model_type': 'one_compartment',
        'group_id': 'dex',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 135.21,
        'meal_lag_scale': 1.2,
        'routes': [
          {'route': 'oral'},
          {'route': 'intravenous'},
        ],
        'parameters': {
          'ka': 1.8,
          'half_life': 10.0,
          'volume_of_distribution': 4.0,
          'bioavailability': 0.88,
        },
      });
      final drugs = {drug.drugId: drug};

      final fastedSim = simulatePk(
        doses: const [
          DoseRecord(
            doseId: 'f',
            drugId: 'dex_test',
            doseAmount: 15.0,
            timestamp: 0.0,
            route: 'oral',
            extras: DoseExtras(mealState: MealState.fasted),
          ),
        ],
        drugsById: drugs,
        weightKg: 70.0,
      ).single;

      final fullMealSim = simulatePk(
        doses: const [
          DoseRecord(
            doseId: 'm',
            drugId: 'dex_test',
            doseAmount: 15.0,
            timestamp: 0.0,
            route: 'oral',
            extras: DoseExtras(mealState: MealState.full),
          ),
        ],
        drugsById: drugs,
        weightKg: 70.0,
      ).single;

      final sippedSim = simulatePk(
        doses: const [
          DoseRecord(
            doseId: 's',
            drugId: 'dex_test',
            doseAmount: 15.0,
            timestamp: 0.0,
            route: 'oral',
            extras: DoseExtras(consumptionDurationH: 3.0),
          ),
        ],
        drugsById: drugs,
        weightKg: 70.0,
      ).single;

      final shiftH =
          _peakTimeH(fullMealSim.timeH, fullMealSim.concentrations) -
          _peakTimeH(fastedSim.timeH, fastedSim.concentrations);
      expect(shiftH, closeTo(0.90, 0.20));

      expect(
        _peakValue(sippedSim.concentrations),
        lessThan(_peakValue(fastedSim.concentrations)),
      );
      expect(
        _trapezoidAuc(sippedSim.timeH, sippedSim.concentrations),
        closeTo(
          _trapezoidAuc(fastedSim.timeH, fastedSim.concentrations),
          _trapezoidAuc(fastedSim.timeH, fastedSim.concentrations) * 0.02,
        ),
      );
    });
  });

  group('P1.3 & P1.4 & P1.5 — Mechanistic CYP DDI, dynamic PK modulation, combined CNS depression & saturable RK4', () {
    test('ICH M12 directional CYP DDI distinguishes prodrug efficacy loss from clearance inhibition & dynamically modulates PK', () {
      final fluoxetine = _drug('fluoxetine', {
        'name': 'Fluoxetine',
        'ddi_class': 'ssri',
        'model_type': 'one_compartment',
        'group_id': 'fluoxetine',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 309.33,
        'routes': [
          {'route': 'oral'},
        ],
        'parameters': {
          'ka': 0.8,
          'half_life': 48.0,
          'volume_of_distribution': 25.0,
          'bioavailability': 0.80,
        },
        'cyp_roles': [
          {
            'pathway': 'CYP2D6',
            'role': 'inhibitor',
            'tier': 'strong',
            'mbi': true,
            'c50_nm': 7.0,
            'fu_plasma': 0.055,
          },
        ],
      });

      final codeine = _drug('codeine', {
        'name': 'Codeine',
        'ddi_class': 'opioid',
        'model_type': 'one_compartment',
        'group_id': 'codeine',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 299.36,
        'routes': [
          {'route': 'oral'},
        ],
        'parameters': {
          'ka': 1.4,
          'half_life': 3.0,
          'volume_of_distribution': 3.5,
          'bioavailability': 0.53,
        },
        'active_metabolite': {
          'name': 'morphine',
          'formation_frac': 0.10,
          'half_life': 2.5,
          'volume_of_distribution': 3.3,
          'potency_ratio': 10.0,
          'molecular_weight': 285.34,
        },
        'cyp_roles': [
          {
            'pathway': 'CYP2D6',
            'role': 'substrate',
            'tier': 'sensitive',
            'fm': 0.80,
            'prodrug_activation': true,
          },
        ],
      });

      final fluvoxamine = _drug('fluvoxamine', {
        'name': 'Fluvoxamine',
        'ddi_class': 'ssri',
        'model_type': 'one_compartment',
        'group_id': 'fluvoxamine',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 318.33,
        'routes': [
          {'route': 'oral'},
        ],
        'parameters': {
          'ka': 0.9,
          'half_life': 15.0,
          'volume_of_distribution': 13.3,
          'bioavailability': 0.53,
        },
        'cyp_roles': [
          {
            'pathway': 'CYP1A2',
            'role': 'inhibitor',
            'tier': 'strong',
            'c50_nm': 10.0,
            'fu_plasma': 0.23,
          },
        ],
      });

      final caffeine = _drug('caffeine', {
        'name': 'Caffeine',
        'ddi_class': 'caffeine',
        'model_type': 'one_compartment',
        'group_id': 'caffeine',
        'dose_unit': 'mg',
        'display_unit': 'mg/L',
        'molecular_weight': 194.19,
        'routes': [
          {'route': 'oral'},
        ],
        'parameters': {
          'ka': 2.2,
          'half_life': 4.5,
          'volume_of_distribution': 0.6,
          'bioavailability': 0.99,
        },
        'cyp_roles': [
          {'pathway': 'CYP1A2', 'role': 'substrate', 'tier': 'sensitive', 'fm': 0.90},
        ],
      });

      final prodrugFindings = evaluateMechanisticCypPair(fluoxetine, codeine);
      expect(prodrugFindings, hasLength(1));
      expect(
        prodrugFindings.single.polarity,
        CypInteractionPolarity.efficacyLoss,
      );
      expect(prodrugFindings.single.severity, DdiSeverity.caution);

      final cafFindings = evaluateMechanisticCypPair(fluvoxamine, caffeine);
      expect(
        cafFindings.single.polarity,
        CypInteractionPolarity.exposureIncrease,
      );

      final soloCaf = simulatePk(
        doses: const [
          DoseRecord(
            doseId: 'c1',
            drugId: 'caffeine',
            doseAmount: 200.0,
            timestamp: 2.0,
            route: 'oral',
          ),
        ],
        drugsById: {'caffeine': caffeine, 'fluvoxamine': fluvoxamine},
        weightKg: 70.0,
      ).single;

      final inhibCaf = simulatePk(
        doses: const [
          DoseRecord(
            doseId: 'flv1',
            drugId: 'fluvoxamine',
            doseAmount: 100.0,
            timestamp: 0.0,
            route: 'oral',
          ),
          DoseRecord(
            doseId: 'c1',
            drugId: 'caffeine',
            doseAmount: 200.0,
            timestamp: 2.0,
            route: 'oral',
          ),
        ],
        drugsById: {'caffeine': caffeine, 'fluvoxamine': fluvoxamine},
        weightKg: 70.0,
      ).singleWhere((s) => s.groupId == 'caffeine');

      expect(
        _trapezoidAuc(inhibCaf.timeH, inhibCaf.concentrations),
        greaterThan(_trapezoidAuc(soloCaf.timeH, soloCaf.concentrations) * 1.8),
      );

      final soloCod = simulatePk(
        doses: const [
          DoseRecord(
            doseId: 'cod1',
            drugId: 'codeine',
            doseAmount: 60.0,
            timestamp: 4.0,
            route: 'oral',
          ),
        ],
        drugsById: {'codeine': codeine, 'fluoxetine': fluoxetine},
        weightKg: 70.0,
      ).single;

      final blockedCod = simulatePk(
        doses: [
          for (var d = 0; d < 5; d++)
            DoseRecord(
              doseId: 'flx_$d',
              drugId: 'fluoxetine',
              doseAmount: 40.0,
              timestamp: (d - 4) * 24.0,
              route: 'oral',
            ),
          const DoseRecord(
            doseId: 'cod1',
            drugId: 'codeine',
            doseAmount: 60.0,
            timestamp: 4.0,
            route: 'oral',
          ),
        ],
        drugsById: {'codeine': codeine, 'fluoxetine': fluoxetine},
        weightKg: 70.0,
      ).singleWhere((s) => s.groupId == 'codeine');

      expect(
        _peakValue(blockedCod.metaboliteConcentrations!),
        lessThan(_peakValue(soloCod.metaboliteConcentrations!) * 0.65),
      );
      expect(
        _peakValue(soloCod.effectConcentrations!),
        greaterThan(_peakValue(soloCod.concentrations) * 1.15),
      );
    });

    test('saturable RK4 captures supralinear phenytoin elimination and sublinear prodrug activation ceiling', () {
      final phenytoin = _drug('phenytoin_mm', {
        'name': 'Phenytoin',
        'ddi_class': 'anticonvulsant',
        'model_type': 'one_compartment',
        'group_id': 'phenytoin',
        'dose_unit': 'mg',
        'display_unit': 'mg/L',
        'molecular_weight': 252.27,
        'routes': [
          {'route': 'oral'},
        ],
        'parameters': {
          'ka': 0.8,
          'half_life': 22.0,
          'volume_of_distribution': 0.65,
          'bioavailability': 0.90,
        },
        'saturable_kinetics': {
          'mode': 'elimination',
          'vmax_mg_h_kg': 0.30,
          'km_mg_l': 4.0,
        },
      });

      final lowSim = simulatePk(
        doses: const [
          DoseRecord(
            doseId: 'p1',
            drugId: 'phenytoin_mm',
            doseAmount: 150.0,
            timestamp: 0.0,
            route: 'oral',
          ),
        ],
        drugsById: {'phenytoin_mm': phenytoin},
        weightKg: 70.0,
      ).single;

      final doubleDoseSim = simulatePk(
        doses: const [
          DoseRecord(
            doseId: 'p2',
            drugId: 'phenytoin_mm',
            doseAmount: 300.0,
            timestamp: 0.0,
            route: 'oral',
          ),
        ],
        drugsById: {'phenytoin_mm': phenytoin},
        weightKg: 70.0,
      ).single;

      final aucLow = _trapezoidAuc(lowSim.timeH, lowSim.concentrations);
      final aucDouble = _trapezoidAuc(
        doubleDoseSim.timeH,
        doubleDoseSim.concentrations,
      );
      expect(aucDouble / aucLow, greaterThan(2.45));

      final prodrugSat = _drug('codeine_sat', {
        'name': 'Codeine Saturable',
        'ddi_class': 'opioid',
        'model_type': 'one_compartment',
        'group_id': 'codeine_sat',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 299.36,
        'routes': [
          {'route': 'oral'},
        ],
        'parameters': {
          'ka': 1.5,
          'half_life': 3.0,
          'volume_of_distribution': 3.5,
          'bioavailability': 0.55,
        },
        'active_metabolite': {
          'name': 'morphine',
          'formation_frac': 0.12,
          'half_life': 2.5,
          'volume_of_distribution': 3.3,
          'potency_ratio': 10.0,
          'molecular_weight': 285.34,
        },
        'saturable_kinetics': {
          'mode': 'activation',
          'vmax_mg_h_kg': 0.08,
          'km_mg_l': 0.04,
          'parent_renal_ke': 0.18,
        },
      });

      final cod1x = simulatePk(
        doses: const [
          DoseRecord(
            doseId: 'cs1',
            drugId: 'codeine_sat',
            doseAmount: 100.0,
            timestamp: 0.0,
            route: 'oral',
          ),
        ],
        drugsById: {'codeine_sat': prodrugSat},
        weightKg: 70.0,
      ).single;

      final cod4x = simulatePk(
        doses: const [
          DoseRecord(
            doseId: 'cs4',
            drugId: 'codeine_sat',
            doseAmount: 400.0,
            timestamp: 0.0,
            route: 'oral',
          ),
        ],
        drugsById: {'codeine_sat': prodrugSat},
        weightKg: 70.0,
      ).single;

      final peakMetRatio =
          _peakValue(cod4x.metaboliteConcentrations!) /
          _peakValue(cod1x.metaboliteConcentrations!);
      expect(peakMetRatio, lessThan(2.9));
    });

    test('combined CNS depression timeline flags synergistic opioid + benzodiazepine pre-Bötzinger hazard', () {
      final oxy = _drug('oxy', {
        'name': 'Oxycodone',
        'ddi_class': 'opioid',
        'model_type': 'one_compartment',
        'group_id': 'oxy',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 315.36,
        'routes': [
          {'route': 'oral'},
        ],
        'parameters': {
          'ka': 1.4,
          'half_life': 4.0,
          'volume_of_distribution': 2.6,
          'bioavailability': 0.70,
        },
        'dosage_tiers': {
          'unit': 'mg',
          'threshold': 2.5,
          'light': 5,
          'common': 15,
          'strong': 30,
          'danger': 50,
        },
      });
      final alp = _drug('alp', {
        'name': 'Alprazolam',
        'ddi_class': 'benzodiazepine',
        'model_type': 'one_compartment',
        'group_id': 'alp',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 308.76,
        'routes': [
          {'route': 'oral'},
        ],
        'parameters': {
          'ka': 1.8,
          'half_life': 11.0,
          'volume_of_distribution': 1.0,
          'bioavailability': 0.90,
        },
        'dosage_tiers': {
          'unit': 'mg',
          'threshold': 0.25,
          'light': 0.5,
          'common': 1.0,
          'strong': 2.0,
          'danger': 4.0,
        },
      });
      final drugs = {'oxy': oxy, 'alp': alp};
      final doses = const [
        DoseRecord(
          doseId: '1',
          drugId: 'oxy',
          doseAmount: 20.0,
          timestamp: 1.0,
          route: 'oral',
        ),
        DoseRecord(
          doseId: '2',
          drugId: 'alp',
          doseAmount: 1.5,
          timestamp: 1.0,
          route: 'oral',
        ),
      ];
      final pk = simulatePk(doses: doses, drugsById: drugs, weightKg: 70.0);
      final tl = evaluateCombinedCnsDepression(
        doses: doses,
        resolveDrug: (id) => drugs[id],
        pkResults: pk,
        weightKg: 70.0,
      );
      expect(tl, isNotNull);
      expect(tl!.depressantSafetyFlag, isTrue);
      expect(tl.severityBand, DdiSeverity.danger);
      expect(tl.peakSynergisticIndex, greaterThan(1.25));
    });
  });

  group('P2.6 — Borbély Sleep Horizon, Quadrature IIV Bands & Wearable Telemetry MAP Updater', () {
    DrugRecord buildStimulant() => _drug('dexamp', {
      'name': 'Dexamfetamine',
      'ddi_class': 'stimulant',
      'model_type': 'one_compartment',
      'group_id': 'dexamp',
      'dose_unit': 'mg',
      'display_unit': 'ng/mL',
      'molecular_weight': 135.21,
      'routes': [
        {'route': 'oral'},
      ],
      'parameters': {
        'ka': 1.6,
        'half_life': 10.0,
        'volume_of_distribution': 4.0,
        'bioavailability': 0.88,
      },
      'dosage_tiers': {
        'unit': 'mg',
        'threshold': 2.5,
        'light': 5,
        'common': 15,
        'strong': 30,
        'danger': 50,
      },
      'sleep_pharmacology': {
        'wake_drive': 1.0,
        'hr_bpm_at_ec50': 16.0,
        'iiv': {'omega_cl': 0.30, 'omega_lag': 0.25, 'omega_ec50': 0.28},
      },
    });

    DrugRecord buildMelatonin() => _drug('melatonin', {
      'name': 'Melatonin',
      'ddi_class_status': 'none_confirmed',
      'model_type': 'one_compartment',
      'group_id': 'melatonin',
      'dose_unit': 'mg',
      'display_unit': 'pg/mL',
      'molecular_weight': 232.28,
      'routes': [
        {'route': 'oral'},
      ],
      'parameters': {
        'ka': 2.4,
        'half_life': 0.8,
        'volume_of_distribution': 1.8,
        'bioavailability': 0.15,
      },
      'dosage_tiers': {
        'unit': 'mg',
        'threshold': 0.3,
        'light': 0.5,
        'common': 2.0,
        'strong': 5.0,
        'danger': 20.0,
      },
    });

    test('SleepHorizon delays sleep onset after afternoon stimulant and advances onset with evening melatonin', () {
      final stim = buildStimulant();
      final mel = buildMelatonin();
      final drugs = {'dexamp': stim, 'melatonin': mel};
      const profile = SleepHorizonProfile(
        wakeClockHour: 7.0,
        habitualBedClockHour: 23.0,
        epochZeroClockHour: 0.0,
      );

      final stimDoses = const [
        DoseRecord(
          doseId: 's1',
          drugId: 'dexamp',
          doseAmount: 20.0,
          timestamp: 15.0,
          route: 'oral',
        ),
      ];
      final stimBanded = simulateAutonomicWithIivBands(
        doses: stimDoses,
        drugsById: drugs,
        weightKg: 70.0,
      );
      final shBanded = SleepHorizonEngine.computeBanded(
        banded: stimBanded,
        profile: profile,
      );
      expect(shBanded.median.delayHours, greaterThan(2.0));
      expect(shBanded.onsetP10TimeH, lessThanOrEqualTo(shBanded.onsetP50TimeH));
      expect(
        shBanded.onsetP90TimeH,
        greaterThanOrEqualTo(shBanded.onsetP50TimeH),
      );
      expect(shBanded.bandWidthHours, greaterThan(0.5));

      final melTl = simulateAutonomicAndSleepTimeline(
        doses: const [
          DoseRecord(
            doseId: 'm1',
            drugId: 'melatonin',
            doseAmount: 2.0,
            timestamp: 21.75,
            route: 'oral',
          ),
        ],
        drugsById: drugs,
        weightKg: 70.0,
      );
      final melEst = SleepHorizonEngine.compute(
        timeline: melTl,
        profile: profile,
      );
      expect(melEst.delayHours, lessThan(-0.15));
    });

    test('simulatePkWithIivBands produces monotonic P10 <= P50 <= P90 ribbons that narrow under shrunk posterior SDs', () {
      final stim = buildStimulant();
      final drugs = {'dexamp': stim};
      final doses = const [
        DoseRecord(
          doseId: 's1',
          drugId: 'dexamp',
          doseAmount: 15.0,
          timestamp: 8.0,
          route: 'oral',
        ),
      ];

      final priorBand = simulatePkWithIivBands(
        doses: doses,
        drugsById: drugs,
        weightKg: 70.0,
      ).single;
      final shrunkBand = simulatePkWithIivBands(
        doses: doses,
        drugsById: drugs,
        weightKg: 70.0,
        posteriorSd: const InterIndividualVariabilitySpec(
          omegaCl: 0.10,
          omegaLag: 0.08,
          omegaEc50: 0.12,
        ),
      ).single;

      var maxPriorSpan = 0.0;
      var maxShrunkSpan = 0.0;
      for (var i = 0; i < priorBand.median.timeH.length; i++) {
        expect(
          priorBand.concentrationBand.p10[i],
          lessThanOrEqualTo(priorBand.concentrationBand.p50[i] + 1e-9),
        );
        expect(
          priorBand.concentrationBand.p90[i],
          greaterThanOrEqualTo(priorBand.concentrationBand.p50[i] - 1e-9),
        );
        final sp1 =
            priorBand.concentrationBand.p90[i] -
            priorBand.concentrationBand.p10[i];
        final sp2 =
            shrunkBand.concentrationBand.p90[i] -
            shrunkBand.concentrationBand.p10[i];
        if (sp1 > maxPriorSpan) maxPriorSpan = sp1;
        if (sp2 > maxShrunkSpan) maxShrunkSpan = sp2;
      }
      expect(maxShrunkSpan, lessThan(maxPriorSpan * 0.55));
    });

    test('PersonalPkMapUpdater masks exercise HR spikes and recovers slow-metabolizer clearance from synthetic wearable telemetry', () {
      final mph = _drug('mph_map', {
        'name': 'Methylphenidate',
        'ddi_class': 'stimulant',
        'model_type': 'one_compartment',
        'group_id': 'mph_map',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 233.31,
        'routes': [
          {'route': 'oral'},
        ],
        'parameters': {
          'ka': 1.6,
          'half_life': 3.5,
          'volume_of_distribution': 2.65,
          'bioavailability': 0.30,
        },
        'dosage_tiers': {
          'unit': 'mg',
          'threshold': 5,
          'light': 10,
          'common': 20,
          'strong': 40,
          'danger': 60,
        },
        'sleep_pharmacology': {
          'wake_drive': 1.0,
          'hr_bpm_at_ec50': 16.0,
          'iiv': {'omega_cl': 0.30, 'omega_lag': 0.25, 'omega_ec50': 0.28},
        },
      });
      final drugs = {'mph_map': mph};
      const trueInd = IndividualRandomEffects(
        etaCl: -0.45,
        etaLag: 0.15,
        etaEc50: -0.10,
        etaMoodBase: 0.12,
      );

      final doses = const [
        DoseRecord(
          doseId: 'day0',
          drugId: 'mph_map',
          doseAmount: 25.0,
          timestamp: 13.5,
          route: 'oral',
        ),
        DoseRecord(
          doseId: 'day1',
          drugId: 'mph_map',
          doseAmount: 25.0,
          timestamp: 37.5,
          route: 'oral',
        ),
      ];

      const restingBase = 66.0;
      final heartRates = <HeartRateSample>[
        const HeartRateSample(
          timestampH: 7.2,
          bpm: restingBase,
          isResting: true,
          source: WearableProviderKind.syntheticTest,
        ),
      ];
      final sleepSessions = <SleepSessionSample>[];
      final checkIns = <SubjectiveCheckInSample>[];
      final exercises = const [
        ExerciseActivitySample(
          startTimeH: 12.0,
          endTimeH: 12.75,
          intensityMet: 8.5,
          steps: 6200,
          activeKcal: 480.0,
          activityType: 'running',
          source: WearableProviderKind.syntheticTest,
        ),
      ];

      for (final dayIndex in [0, 1]) {
        final dayStart = dayIndex * 24.0;
        final dayDoses = [
          for (final d in doses)
            if (d.timestamp <= dayStart + 24.0) d,
        ];
        final dayProfile = SleepHorizonProfile(
          wakeClockHour: 7.0,
          habitualBedClockHour: 23.0,
          epochZeroClockHour: 0.0,
          referenceDayStartH: dayStart,
        );
        final truthTl = simulateAutonomicAndSleepTimeline(
          doses: dayDoses,
          drugsById: drugs,
          weightKg: 70.0,
          individual: trueInd,
          gridStartH: dayStart + 7.0,
          gridEndH: dayStart + 38.0,
          stepH: 0.25,
        );
        final truthSh = SleepHorizonEngine.compute(
          timeline: truthTl,
          profile: dayProfile,
          focalDoseTimeH: dayStart + 13.5,
        );
        sleepSessions.add(
          SleepSessionSample(
            bedTimeH: truthSh.onsetTimeH - 0.3,
            sleepOnsetTimeH: truthSh.onsetTimeH,
            wakeTimeH: math.max(truthSh.onsetTimeH + 3.5, dayStart + 31.5),
            deepSleepH: 1.4,
            remSleepH: 1.6,
            restingHrDuringSleepBpm: 58.0,
            source: WearableProviderKind.syntheticTest,
          ),
        );

        for (final h in [10.0, 11.5, 14.5, 16.5, 18.5, 20.5]) {
          final t = dayStart + h;
          final idx = ((t - truthTl.timeH.first) / 0.25).round().clamp(
            0,
            truthTl.timeH.length - 1,
          );
          heartRates.add(
            HeartRateSample(
              timestampH: t,
              bpm: restingBase + truthTl.deltaHrBpm[idx],
              source: WearableProviderKind.syntheticTest,
            ),
          );
        }

        for (final (h, isPrompted) in [
          (11.0, true),
          (16.0, true),
          (19.5, false),
        ]) {
          final t = dayStart + h;
          final idx = ((t - truthTl.timeH.first) / 0.25).round().clamp(
            0,
            truthTl.timeH.length - 1,
          );
          checkIns.add(
            SubjectiveCheckInSample(
              timestampH: t,
              moodSigned: truthTl.moodDrive[idx],
              focusSigned: truthTl.focusDrive[idx],
              effectIntensity0To1: truthTl.effectIntensity[idx],
              prompted: isPrompted,
              source: WearableProviderKind.manual,
            ),
          );
        }
      }

      heartRates.addAll(const [
        HeartRateSample(
          timestampH: 12.25,
          bpm: 172.0,
          source: WearableProviderKind.syntheticTest,
        ),
        HeartRateSample(
          timestampH: 12.60,
          bpm: 168.0,
          source: WearableProviderKind.syntheticTest,
        ),
        HeartRateSample(
          timestampH: 13.05,
          bpm: 126.0,
          source: WearableProviderKind.syntheticTest,
        ),
      ]);

      final bundle = WearableTelemetryBundle(
        restingHrBaselineBpm: restingBase,
        heartRates: heartRates,
        exercises: exercises,
        sleepSessions: sleepSessions,
        checkIns: checkIns,
      );

      final roundTripped = WearableTelemetryBundle.fromJson(bundle.toJson());
      final merged = roundTripped.merge(bundle);
      expect(merged.heartRates.length, bundle.heartRates.length);
      expect(merged.sleepSessions.length, 2);

      final posterior = PersonalPkMapUpdater.fitFromWearableBundle(
        doses: doses,
        drugsById: drugs,
        telemetry: roundTripped,
        weightKg: 70.0,
      );

      expect(posterior.converged, isTrue);
      expect(posterior.sessionsUsed, 2);
      expect(posterior.excludedExerciseHrSamples, 3);
      expect(posterior.heartRateObservations, 13);
      expect(posterior.sleepObservations, 2);
      expect(posterior.checkInsUsed, 6);
      expect(posterior.individual.etaCl, lessThan(-0.20));
      expect(posterior.individual.etaMoodBase, greaterThan(0.03));
      expect(posterior.posteriorSd.omegaCl, lessThan(0.24));
    });

    test('strict parser rejects malformed release_profile fractions and cyp_roles fm sums > 1', () {
      expect(
        () => _drug('bad_xr', {
          'name': 'Bad XR',
          'model_type': 'one_compartment',
          'group_id': 'bad_xr',
          'dose_unit': 'mg',
          'display_unit': 'ng/mL',
          'molecular_weight': 200.0,
          'routes': [
            {'route': 'oral'},
          ],
          'parameters': {
            'ka': 1.0,
            'half_life': 4.0,
            'volume_of_distribution': 1.0,
            'bioavailability': 1.0,
          },
          'release_profile': {
            'phases': [
              {'kind': 'first_order', 'fraction': 0.30, 'ka': 1.0},
              {'kind': 'first_order', 'fraction': 0.30, 'ka': 0.5},
            ],
          },
        }),
        throwsFormatException,
      );

      expect(
        () => _drug('bad_cyp', {
          'name': 'Bad CYP',
          'model_type': 'one_compartment',
          'group_id': 'bad_cyp',
          'dose_unit': 'mg',
          'display_unit': 'ng/mL',
          'molecular_weight': 200.0,
          'routes': [
            {'route': 'oral'},
          ],
          'parameters': {
            'ka': 1.0,
            'half_life': 4.0,
            'volume_of_distribution': 1.0,
            'bioavailability': 1.0,
          },
          'cyp_roles': [
            {'pathway': 'CYP3A4', 'role': 'substrate', 'tier': 'sensitive', 'fm': 0.70},
            {'pathway': 'CYP2D6', 'role': 'substrate', 'tier': 'sensitive', 'fm': 0.50},
          ],
        }),
        throwsFormatException,
      );
    });
  });

  group('Alpha.9 Audit Regression Suite (P0–P2)', () {
    test('P0-2: telemetry sanitization rejects HR spikes, out-of-range check-ins, malformed JSON, nap priority & MNAR default', () {
      // Malformed JSON must not throw TypeError; skips bad/implausible entries cleanly.
      final parsed = WearableTelemetryBundle.fromJson({
        'resting_hr_baseline_bpm': 62.0,
        'heart_rates': [
          {'timestamp_h': 'bad', 'bpm': 80},
          {'timestamp_h': 10.0, 'bpm': 300.0}, // spike -> dropped on ingest
          {'timestamp_h': 11.0, 'bpm': 78.0},
        ],
        'check_ins': [
          {'timestamp_h': 12.0, 'effect_intensity_0_to_1': 0.5}, // missing prompted -> false
          {'timestamp_h': 13.0, 'mood_signed': 100.0}, // out of range -> dropped
          {'timestamp_h': null, 'focus_signed': 0.4}, // malformed -> skipped
        ],
      });
      expect(parsed.heartRates, hasLength(1));
      expect(parsed.checkIns, hasLength(1));
      expect(parsed.checkIns.first.prompted, isFalse);

      // Direct Dart-constructed spike (300 bpm) & out-of-range check-in (mood=100)
      // are also rejected by extractCleanDeltaHeartRates / sanitize().
      const rawBundle = WearableTelemetryBundle(
        restingHrBaselineBpm: 62.0,
        heartRates: [
          HeartRateSample(timestampH: 10.0, bpm: 300.0),
          HeartRateSample(timestampH: 11.0, bpm: 78.0),
        ],
        checkIns: [
          SubjectiveCheckInSample(timestampH: 13.0, moodSigned: 100.0),
        ],
      );
      expect(rawBundle.checkIns.single.sanitize(), isNull);
      final extracted = rawBundle.extractCleanDeltaHeartRates(
        startH: 8.0,
        endH: 20.0,
      );
      expect(extracted.rejectedArtifactCount, 1);
      expect(extracted.points, hasLength(1));
      expect(extracted.points.single.deltaBpm, closeTo(16.0, 1e-6));

      // Longest qualifying main sleep (23:30, 7.5 h) beats earlier 20:00 nap (1.0 h).
      const sleepBundle = WearableTelemetryBundle(
        sleepSessions: [
          SleepSessionSample(
            sleepOnsetTimeH: 20.0,
            wakeTimeH: 21.0,
          ),
          SleepSessionSample(
            sleepOnsetTimeH: 23.5,
            wakeTimeH: 31.0,
          ),
        ],
      );
      final matched = sleepBundle.matchPrimarySleepSession(
        windowStartH: 18.0,
        windowEndH: 32.0,
      );
      expect(matched, isNotNull);
      expect(matched!.session.sleepOnsetTimeH, closeTo(23.5, 1e-6));
    });

    test('P0-3: monotherapy common opioid is NOT unsafe/danger; multi-day overdose anchored to maxDoseT is caught; no-PK fallback scales by dose', () {
      final oxy = _drug('oxy_a9', {
        'name': 'Oxycodone',
        'ddi_class': 'opioid',
        'model_type': 'one_compartment',
        'group_id': 'oxy_a9',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 315.36,
        'routes': [
          {'route': 'oral'},
        ],
        'parameters': {
          'ka': 1.4,
          'half_life': 4.0,
          'volume_of_distribution': 2.6,
          'bioavailability': 0.70,
        },
        'dosage_tiers': {
          'unit': 'mg',
          'threshold': 2.5,
          'light': 5,
          'common': 15,
          'strong': 30,
          'danger': 50,
        },
      });
      final alp = _drug('alp_a9', {
        'name': 'Alprazolam',
        'ddi_class': 'benzodiazepine',
        'model_type': 'one_compartment',
        'group_id': 'alp_a9',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 308.76,
        'routes': [
          {'route': 'oral'},
        ],
        'parameters': {
          'ka': 1.8,
          'half_life': 11.0,
          'volume_of_distribution': 1.0,
          'bioavailability': 0.90,
        },
        'dosage_tiers': {
          'unit': 'mg',
          'threshold': 0.25,
          'light': 0.5,
          'common': 1.0,
          'strong': 2.0,
          'danger': 4.0,
        },
      });
      final drugs = {'oxy_a9': oxy, 'alp_a9': alp};

      // Single common opioid monotherapy: must NOT trigger unsafe/danger.
      const monoDoses = [
        DoseRecord(
          doseId: 'm1',
          drugId: 'oxy_a9',
          doseAmount: 15.0,
          timestamp: 0.0,
          route: 'oral',
        ),
      ];
      final monoPk = simulatePk(doses: monoDoses, drugsById: drugs, weightKg: 70.0);
      final monoTl = evaluateCombinedCnsDepression(
        doses: monoDoses,
        resolveDrug: (id) => drugs[id],
        pkResults: monoPk,
        weightKg: 70.0,
      )!;
      expect(monoTl.depressantSafetyFlag, isFalse);
      expect(monoTl.severityBand, isNot(DdiSeverity.danger));
      expect(monoTl.severityBand, isNot(DdiSeverity.unsafe));

      // Multi-day history (Day 0..Day 5) + Day 5 opioid+BZD overdose: must NOT be clipped at Day 3.
      final multiDayDoses = const [
        DoseRecord(doseId: 'd0', drugId: 'oxy_a9', doseAmount: 5.0, timestamp: 0.0, route: 'oral'),
        DoseRecord(doseId: 'd5a', drugId: 'oxy_a9', doseAmount: 25.0, timestamp: 120.0, route: 'oral'),
        DoseRecord(doseId: 'd5b', drugId: 'alp_a9', doseAmount: 2.0, timestamp: 120.0, route: 'oral'),
      ];
      final multiPk = simulatePk(doses: multiDayDoses, drugsById: drugs, weightKg: 70.0);
      final multiTl = evaluateCombinedCnsDepression(
        doses: multiDayDoses,
        resolveDrug: (id) => drugs[id],
        pkResults: multiPk,
        weightKg: 70.0,
      )!;
      expect(multiTl.timeH.last, greaterThan(150.0));
      expect(multiTl.severityBand, DdiSeverity.danger);
      expect(multiTl.depressantSafetyFlag, isTrue);

      // No-PK fallback scales by dose relative to common (1.5 mg = 0.1x common).
      final tinyNoPk = evaluateCombinedCnsDepression(
        doses: const [
          DoseRecord(doseId: 't1', drugId: 'oxy_a9', doseAmount: 1.5, timestamp: 0.0, route: 'oral'),
        ],
        resolveDrug: (id) => drugs[id],
        weightKg: 70.0,
      )!;
      expect(tinyNoPk.peakLinearLoad, lessThan(0.15));
      expect(tinyNoPk.severityBand, isNull);
    });

    test('P0-4/5/6: CYP modulation enforces explicit c50_nm, zero self-inhibition leak, multiplicative co-perpetrators, Rowland-Matin parallel fm sum, and post-grid decay', () {
      final inhibNoC50 = _drug('inh_noc50', {
        'name': 'NoC50Inhib',
        'model_type': 'one_compartment',
        'group_id': 'inh_noc50',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 300.0,
        'routes': [{'route': 'oral'}],
        'parameters': {'ka': 1.0, 'half_life': 12.0, 'volume_of_distribution': 10.0, 'bioavailability': 0.8},
        'cyp_roles': [
          {'pathway': 'CYP3A4', 'role': 'inhibitor', 'tier': 'strong'},
        ],
      });
      final selfInhib = _drug('parox_self', {
        'name': 'ParoxetineSelf',
        'model_type': 'one_compartment',
        'group_id': 'parox_self',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 329.4,
        'routes': [{'route': 'oral'}],
        'parameters': {'ka': 0.6, 'half_life': 21.0, 'volume_of_distribution': 17.0, 'bioavailability': 0.5},
        'cyp_roles': [
          {'pathway': 'CYP2D6', 'role': 'inhibitor', 'tier': 'strong', 'mbi': true, 'c50_nm': 2.0, 'fu_plasma': 0.05},
          {'pathway': 'CYP2D6', 'role': 'substrate', 'tier': 'moderate_sensitive', 'fm': 0.65},
        ],
      });
      final inhibA = _drug('inh_a', {
        'name': 'InhibA',
        'model_type': 'one_compartment',
        'group_id': 'inh_a',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 300.0,
        'routes': [{'route': 'oral'}],
        'parameters': {'ka': 1.5, 'half_life': 12.0, 'volume_of_distribution': 2.0, 'bioavailability': 0.9},
        'cyp_roles': [
          {'pathway': 'CYP3A4', 'role': 'inhibitor', 'tier': 'moderate', 'c50_nm': 50.0, 'fu_plasma': 0.5},
        ],
      });
      final inhibB = _drug('inh_b', {
        'name': 'InhibB',
        'model_type': 'one_compartment',
        'group_id': 'inh_b',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 300.0,
        'routes': [{'route': 'oral'}],
        'parameters': {'ka': 1.5, 'half_life': 12.0, 'volume_of_distribution': 2.0, 'bioavailability': 0.9},
        'cyp_roles': [
          {'pathway': 'CYP3A4', 'role': 'inhibitor', 'tier': 'moderate', 'c50_nm': 50.0, 'fu_plasma': 0.5},
          {'pathway': 'CYP2C19', 'role': 'inhibitor', 'tier': 'moderate', 'c50_nm': 50.0, 'fu_plasma': 0.5},
        ],
      });
      final dualVic = _drug('dual_vic', {
        'name': 'DualVic',
        'model_type': 'one_compartment',
        'group_id': 'dual_vic',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 300.0,
        'routes': [{'route': 'oral'}],
        'parameters': {'ka': 1.5, 'half_life': 6.0, 'volume_of_distribution': 1.5, 'bioavailability': 0.9},
        'cyp_roles': [
          {'pathway': 'CYP3A4', 'role': 'substrate', 'tier': 'moderate_sensitive', 'fm': 0.50},
          {'pathway': 'CYP2C19', 'role': 'substrate', 'tier': 'moderate_sensitive', 'fm': 0.50},
        ],
      });
      final neutral = _drug('neutral_drug', {
        'name': 'Neutral',
        'model_type': 'one_compartment',
        'group_id': 'neutral_drug',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 200.0,
        'routes': [{'route': 'oral'}],
        'parameters': {'ka': 1.0, 'half_life': 5.0, 'volume_of_distribution': 1.0, 'bioavailability': 1.0},
      });

      final allDrugs = {
        'inh_noc50': inhibNoC50,
        'parox_self': selfInhib,
        'inh_a': inhibA,
        'inh_b': inhibB,
        'dual_vic': dualVic,
        'neutral_drug': neutral,
      };

      // Missing c50_nm degrades to warning-only (zero PK modulation).
      final noC50Solo = simulatePk(
        doses: const [DoseRecord(doseId: 'v', drugId: 'dual_vic', doseAmount: 50.0, timestamp: 1.0, route: 'oral')],
        drugsById: allDrugs,
        weightKg: 70.0,
      ).single;
      final noC50Combo = simulatePk(
        doses: const [
          DoseRecord(doseId: 'i', drugId: 'inh_noc50', doseAmount: 100.0, timestamp: 0.0, route: 'oral'),
          DoseRecord(doseId: 'v', drugId: 'dual_vic', doseAmount: 50.0, timestamp: 1.0, route: 'oral'),
        ],
        drugsById: allDrugs,
        weightKg: 70.0,
      ).singleWhere((s) => s.groupId == 'dual_vic');
      expect(
        _trapezoidAuc(noC50Combo.timeH, noC50Combo.concentrations),
        closeTo(_trapezoidAuc(noC50Solo.timeH, noC50Solo.concentrations), 1e-6),
      );
      expect(evaluateMechanisticCypPair(inhibNoC50, dualVic), isNotEmpty);

      // Zero self-inhibition leak when paroxetine co-exists with non-CYP drug.
      final selfBase = simulatePk(
        doses: const [
          DoseRecord(doseId: 'p', drugId: 'parox_self', doseAmount: 20.0, timestamp: 0.0, route: 'oral'),
          DoseRecord(doseId: 'n', drugId: 'neutral_drug', doseAmount: 10.0, timestamp: 0.0, route: 'oral'),
        ],
        drugsById: allDrugs,
        weightKg: 70.0,
        enableDynamicCypModulation: false,
      );
      expect(
        computeDynamicCypModulation(
          baselineSims: selfBase,
          drugsById: allDrugs,
          weightKg: 70.0,
        ),
        isNull,
      );

      // Multiplicative co-perpetrators (A + B > A alone) & post-grid decay toward 1.0.
      final oneInhibBase = simulatePk(
        doses: const [
          DoseRecord(doseId: 'a', drugId: 'inh_a', doseAmount: 100.0, timestamp: 0.0, route: 'oral'),
          DoseRecord(doseId: 'v', drugId: 'dual_vic', doseAmount: 50.0, timestamp: 2.0, route: 'oral'),
        ],
        drugsById: allDrugs,
        weightKg: 70.0,
        enableDynamicCypModulation: false,
      );
      final twoInhibBase = simulatePk(
        doses: const [
          DoseRecord(doseId: 'a', drugId: 'inh_a', doseAmount: 100.0, timestamp: 0.0, route: 'oral'),
          DoseRecord(doseId: 'b', drugId: 'inh_b', doseAmount: 100.0, timestamp: 0.0, route: 'oral'),
          DoseRecord(doseId: 'v', drugId: 'dual_vic', doseAmount: 50.0, timestamp: 2.0, route: 'oral'),
        ],
        drugsById: allDrugs,
        weightKg: 70.0,
        enableDynamicCypModulation: false,
      );
      final modOne = computeDynamicCypModulation(
        baselineSims: oneInhibBase,
        drugsById: allDrugs,
        weightKg: 70.0,
      )!;
      final modTwo = computeDynamicCypModulation(
        baselineSims: twoInhibBase,
        drugsById: allDrugs,
        weightKg: 70.0,
      )!;
      // At t = 2 h, adding second inhibitor further lowers clMult below single inhibitor.
      expect(modTwo.clMultAt('dual_vic', 2.0), lessThan(modOne.clMultAt('dual_vic', 2.0) * 0.70));
      // Far past grid end, clMult decays smoothly back toward 1.0 (never frozen).
      final farT = modTwo.gridH.last + 500.0;
      expect(modTwo.clMultAt('dual_vic', farT), closeTo(1.0, 0.01));
    });

    test('P0-7/8 & P1: DDI dedup prevents duplicate cyp_metabolic cards, honors MBI persistence tail, ignores CYP2D6 inducers, and uses honest provenance', () {
      final flv = _drug('flv_d', {
        'name': 'Fluvoxamine',
        'ddi_class': 'ssri',
        'secondary_ddi_classes': ['cyp_inhibitor'],
        'model_type': 'one_compartment',
        'group_id': 'flv_d',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 318.33,
        'routes': [{'route': 'oral'}],
        'parameters': {'ka': 0.5, 'half_life': 15.6, 'volume_of_distribution': 13.3, 'bioavailability': 0.53},
        'cyp_roles': [
          {'pathway': 'CYP1A2', 'role': 'inhibitor', 'tier': 'strong', 'mbi': true, 'c50_nm': 10.0, 'fu_plasma': 0.23},
        ],
      });
      final caf = _drug('caf_d', {
        'name': 'Caffeine',
        'ddi_class': 'caffeine',
        'model_type': 'one_compartment',
        'group_id': 'caf_d',
        'dose_unit': 'mg',
        'display_unit': 'mg/L',
        'molecular_weight': 194.19,
        'routes': [{'route': 'oral'}],
        'parameters': {'ka': 2.0, 'half_life': 5.0, 'volume_of_distribution': 0.6, 'bioavailability': 0.99},
        'cyp_roles': [
          {'pathway': 'CYP1A2', 'role': 'substrate', 'tier': 'sensitive', 'fm': 0.90},
        ],
      });
      final bad2d6Inducer = _drug('ind_2d6', {
        'name': 'Fake2D6Inducer',
        'model_type': 'one_compartment',
        'group_id': 'ind_2d6',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 250.0,
        'routes': [{'route': 'oral'}],
        'parameters': {'ka': 1.0, 'half_life': 10.0, 'volume_of_distribution': 1.0, 'bioavailability': 1.0},
        'cyp_roles': [
          {'pathway': 'CYP2D6', 'role': 'inducer', 'tier': 'strong'},
        ],
      });
      final minorSub = _drug('minor_sub', {
        'name': 'MinorSub',
        'model_type': 'one_compartment',
        'group_id': 'minor_sub',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 250.0,
        'routes': [{'route': 'oral'}],
        'parameters': {'ka': 1.0, 'half_life': 5.0, 'volume_of_distribution': 1.0, 'bioavailability': 1.0},
        'cyp_roles': [
          {'pathway': 'CYP1A2', 'role': 'substrate', 'tier': 'substrate', 'fm': 0.15},
          {'pathway': 'CYP2D6', 'role': 'substrate', 'tier': 'sensitive', 'fm': 0.85},
        ],
      });

      // CYP2D6 inducers are ignored; minor fm=0.15 + strong -> caution (not unsafe).
      expect(evaluateMechanisticCypPair(bad2d6Inducer, minorSub), isEmpty);
      final minorHits = evaluateMechanisticCypPair(flv, minorSub);
      expect(minorHits, hasLength(1));
      expect(minorHits.single.severity, DdiSeverity.caution);
      expect(
        minorHits.single.sources.first,
        contains('Mechanistic CYP pathway inference'),
      );

      // Cross-track dedup: class-matrix cyp_metabolic + mechanistic CYP1A2 => 1 card, not 2!
      final cfg = DdiConfig.fromJson({
        'classes': const [
          {'id': 'cyp_inhibitor', 'zh_cn': 'CYP抑制剂', 'zh_tw': 'CYP抑制劑', 'en': 'CYP Inhibitor', 'ja': 'CYP阻害薬'},
          {'id': 'caffeine', 'zh_cn': '咖啡因', 'zh_tw': '咖啡因', 'en': 'Caffeine', 'ja': 'カフェイン'},
        ],
        'interactions': const [
          {
            'class_a': 'cyp_inhibitor',
            'class_b': 'caffeine',
            'severity': 'unsafe',
            'mechanism': 'cyp_metabolic',
            'zh_cn': 'CYP1A2 抑制升高咖啡因暴露。',
            'zh_tw': 'CYP1A2 抑制升高咖啡因暴露。',
            'en': 'CYP1A2 inhibition raises caffeine exposure.',
            'ja': 'CYP1A2阻害によりカフェイン曝露が上昇。',
            'sources': ['FDA Luvox SPL'],
            'reviewed_at': '2027-01-01',
          },
        ],
      });
      final map = {'flv_d': flv, 'caf_d': caf};
      final activeWarnings = evaluateActiveInteractions(
        const [
          DoseRecord(doseId: 'f1', drugId: 'flv_d', doseAmount: 100.0, timestamp: 0.0, route: 'oral'),
          DoseRecord(doseId: 'c1', drugId: 'caf_d', doseAmount: 100.0, timestamp: 2.0, route: 'oral'),
        ],
        (id) => map[id],
        config: cfg,
        nowH: 3.0,
        weightKg: 70.0,
      );
      final cypCards = activeWarnings.where((w) => w.mechanism == 'cyp_metabolic').toList();
      expect(cypCards, hasLength(1));

      // Stopped MBI perpetrator (dosed 120 h before caffeine, well past plasma washout)
      // STILL warns when a new CYP1A2 substrate is started!
      final mbiTailWarnings = evaluateCandidateInteractions(
        candidateDrug: caf,
        candidateTimeH: 150.0,
        candidateRoute: 'oral',
        candidateDoseMg: 100.0,
        existingDoses: const [
          DoseRecord(doseId: 'f0', drugId: 'flv_d', doseAmount: 100.0, timestamp: 0.0, route: 'oral'),
        ],
        getDrug: (id) => map[id],
        config: DdiConfig.empty,
        weightKg: 70.0,
      );
      expect(mbiTailWarnings.any((w) => w.id.startsWith('cyp:flv_d->caf_d')), isTrue);
    });

    test('P0-9/10 & P1: causal tolerance prevents Day-1 retroactive blunting; unknown class has 0 tolerance; naloxone eps=0 drives 0 tolerance; partial sleep_pharmacology merges cleanly', () {
      final amp = _drug('amp_a9', {
        'name': 'Amphetamine',
        'ddi_class': 'stimulant',
        'model_type': 'one_compartment',
        'group_id': 'amp_a9',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 135.21,
        'routes': [{'route': 'oral'}],
        'parameters': {'ka': 1.5, 'half_life': 10.0, 'volume_of_distribution': 4.0, 'bioavailability': 0.88},
        'dosage_tiers': {'unit': 'mg', 'threshold': 2.5, 'light': 5, 'common': 15, 'strong': 30, 'danger': 50},
      });
      final drugs = {'amp_a9': amp};
      final day1Dose = const [
        DoseRecord(doseId: 'd0', drugId: 'amp_a9', doseAmount: 15.0, timestamp: 8.0, route: 'oral'),
      ];
      final weekDoses = [
        for (var d = 0; d < 7; d++)
          DoseRecord(doseId: 'd$d', drugId: 'amp_a9', doseAmount: 30.0, timestamp: d * 24.0 + 8.0, route: 'oral'),
      ];
      final pkWeek = simulatePk(doses: weekDoses, drugsById: drugs, weightKg: 70.0);
      final tolWeek = computeToleranceStates(
        doses: weekDoses,
        resolveDrug: (id) => drugs[id],
        referenceTimeH: 7 * 24.0,
        pkResults: pkWeek,
        weightKg: 70.0,
      );
      final tolMap = {'amp_a9': tolWeek.single};
      // Day 1 causal shift at t = 10 h must stay near 1.0 even when tolWeek was evaluated at Day 7!
      expect(tolWeek.single.interpolateShiftFactor(8.0), closeTo(1.0, 0.02));
      expect(tolWeek.single.interpolateShiftFactor(7 * 24.0), greaterThan(1.3));

      final tlNoTol = simulateAutonomicAndSleepTimeline(
        doses: day1Dose,
        drugsById: drugs,
        weightKg: 70.0,
        gridStartH: 6.0,
        gridEndH: 20.0,
      );
      final tlWithWeekTol = simulateAutonomicAndSleepTimeline(
        doses: day1Dose,
        drugsById: drugs,
        weightKg: 70.0,
        toleranceByGroupId: tolMap,
        gridStartH: 6.0,
        gridEndH: 20.0,
      );
      // Day 1 peak should NOT be retroactively crushed by Day 7 scalar tolerance.
      expect(
        _peakValue(tlWithWeekTol.effectIntensity),
        closeTo(_peakValue(tlNoTol.effectIntensity), 0.12),
      );

      // Unknown receptor class produces zero invented tolerance.
      expect(layeredClassParameters(ToleranceReceptorClass.unknown).adaptiveShiftMax, 0.0);

      // Pure antagonist (eps = 0.0, e.g. naloxone) passes strict parse and drives zero tolerance.
      final naloxone = _drug('naloxone_test', {
        'name': 'Naloxone',
        'ddi_class': 'opioid',
        'model_type': 'one_compartment',
        'group_id': 'naloxone_test',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 327.37,
        'routes': [{'route': 'intravenous'}],
        'parameters': {'ka': 10.0, 'half_life': 1.0, 'volume_of_distribution': 2.0, 'bioavailability': 1.0},
        'tolerance_model': {'receptor_class': 'mu_opioid', 'intrinsic_efficacy': 0.0},
      });
      final nalPk = simulatePk(
        doses: const [DoseRecord(doseId: 'n1', drugId: 'naloxone_test', doseAmount: 2.0, timestamp: 0.0, route: 'intravenous')],
        drugsById: {'naloxone_test': naloxone},
        weightKg: 70.0,
      );
      final nalTol = computeToleranceStates(
        doses: const [DoseRecord(doseId: 'n1', drugId: 'naloxone_test', doseAmount: 2.0, timestamp: 0.0, route: 'intravenous')],
        resolveDrug: (id) => id == 'naloxone_test' ? naloxone : null,
        referenceTimeH: 2.0,
        pkResults: nalPk,
        weightKg: 70.0,
      ).single;
      expect(nalTol.layered!.shiftFactorNow, closeTo(1.0, 1e-9));

      // Partial sleep_pharmacology (only iiv) preserves mechanism defaults.
      final cafPartial = _drug('journal_caffeine', {
        'name': 'Caffeine',
        'ddi_class': 'caffeine',
        'model_type': 'one_compartment',
        'group_id': 'caffeine',
        'dose_unit': 'mg',
        'display_unit': 'mg/L',
        'molecular_weight': 194.19,
        'routes': [{'route': 'oral'}],
        'parameters': {'ka': 2.0, 'half_life': 5.0, 'volume_of_distribution': 0.6, 'bioavailability': 0.99},
        'sleep_pharmacology': {
          'iiv': {'omega_cl': 0.35, 'omega_lag': 0.20, 'omega_ec50': 0.25},
        },
      });
      final cafResolved = resolveEffectiveSleepPharmacology(cafPartial);
      expect(cafResolved.effectiveAdenosineBlockade, closeTo(0.85, 1e-9));
      expect(cafResolved.effectiveWakeDrive, closeTo(0.08, 1e-9));
      expect(cafResolved.effectiveHrBpmAtEc50, closeTo(1.0, 1e-9));
      expect(cafResolved.iiv?.omegaCl, closeTo(0.35, 1e-9));

      // Anticholinergic sedative has positive HR shift; modafinil wakefulness_agent has modest HR.
      final dph = _drug('dph_test', {
        'name': 'Diphenhydramine',
        'ddi_class': 'sedating_antihistamine',
        'model_type': 'one_compartment',
        'group_id': 'dph_test',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 255.35,
        'routes': [{'route': 'oral'}],
        'parameters': {'ka': 1.0, 'half_life': 6.0, 'volume_of_distribution': 4.0, 'bioavailability': 0.5},
      });
      expect(resolveEffectiveSleepPharmacology(dph).effectiveHrBpmAtEc50, greaterThan(0.0));
      final moda = _drug('modafinil_test', {
        'name': 'Modafinil',
        'ddi_class': 'wakefulness_agent',
        'model_type': 'one_compartment',
        'group_id': 'modafinil_test',
        'dose_unit': 'mg',
        'display_unit': 'mg/L',
        'molecular_weight': 273.35,
        'routes': [{'route': 'oral'}],
        'parameters': {'ka': 1.2, 'half_life': 12.0, 'volume_of_distribution': 0.8, 'bioavailability': 0.8},
      });
      expect(resolveEffectiveSleepPharmacology(moda).effectiveHrBpmAtEc50, lessThanOrEqualTo(4.0));
    });

    test('P0-11 & P1: GH3 quadrature preserves exact symmetry, strict parser rejects unknown keys & missing tier/fm, and Winter-Tozer phenytoin hits therapeutic Css', () {
      // Symmetric GH3 nodes with ties merge cleanly so P10 == -P90.
      final z = math.sqrt(3.0);
      final symPairs = [
        (-z, 1.0 / 12.0),
        (-z, 1.0 / 12.0),
        (0.0, 2.0 / 3.0),
        (z, 1.0 / 12.0),
        (z, 1.0 / 12.0),
      ];
      final q10 = weightedMidpointQuantile(symPairs, 0.10);
      final q90 = weightedMidpointQuantile(symPairs, 0.90);
      expect(q10 + q90, closeTo(0.0, 1e-12));

      // Strict unknown-key & missing tier/fm checks.
      expect(
        () => _drug('unk_key', {
          'name': 'UnkKey',
          'model_type': 'one_compartment',
          'group_id': 'unk_key',
          'dose_unit': 'mg',
          'display_unit': 'mg/L',
          'molecular_weight': 200.0,
          'routes': [{'route': 'oral'}],
          'parameters': {'ka': 1.0, 'half_life': 4.0, 'volume_of_distribution': 1.0, 'bioavailability': 1.0},
          'sleep_pharmacology': {'wake_drve': 0.5}, // typo!
        }),
        throwsFormatException,
      );
      expect(
        () => _drug('missing_tier', {
          'name': 'MissingTier',
          'model_type': 'one_compartment',
          'group_id': 'missing_tier',
          'dose_unit': 'mg',
          'display_unit': 'mg/L',
          'molecular_weight': 200.0,
          'routes': [{'route': 'oral'}],
          'parameters': {'ka': 1.0, 'half_life': 4.0, 'volume_of_distribution': 1.0, 'bioavailability': 1.0},
          'cyp_roles': [{'pathway': 'CYP3A4', 'role': 'inhibitor'}],
        }),
        throwsFormatException,
      );
      expect(
        () => _drug('missing_fm', {
          'name': 'MissingFm',
          'model_type': 'one_compartment',
          'group_id': 'missing_fm',
          'dose_unit': 'mg',
          'display_unit': 'mg/L',
          'molecular_weight': 200.0,
          'routes': [{'route': 'oral'}],
          'parameters': {'ka': 1.0, 'half_life': 4.0, 'volume_of_distribution': 1.0, 'bioavailability': 1.0},
          'cyp_roles': [{'pathway': 'CYP3A4', 'role': 'substrate', 'tier': 'sensitive'}],
        }),
        throwsFormatException,
      );

      // Winter-Tozer phenytoin (vmax=0.25, km=5.7): 300 mg/day hits ~9-12 mg/L therapeutic window.
      final phen = _drug('phen_wt', {
        'name': 'Phenytoin',
        'model_type': 'one_compartment',
        'group_id': 'phen_wt',
        'dose_unit': 'mg',
        'display_unit': 'mg/L',
        'molecular_weight': 252.27,
        'routes': [{'route': 'oral'}],
        'parameters': {'ka': 0.8, 'half_life': 22.0, 'volume_of_distribution': 0.65, 'bioavailability': 0.90},
        'saturable_kinetics': {'mode': 'elimination', 'vmax_mg_h_kg': 0.25, 'km_mg_l': 5.7},
      });
      final doses300 = [
        for (var d = 0; d < 14; d++)
          DoseRecord(doseId: 'p$d', drugId: 'phen_wt', doseAmount: 300.0, timestamp: d * 24.0, route: 'oral'),
      ];
      final sim300 = simulatePk(doses: doses300, drugsById: {'phen_wt': phen}, weightKg: 70.0).single;
      final css300 = interpolateConcentration(sim300.timeH, sim300.concentrations, 13 * 24.0 + 12.0)!;
      expect(css300, inInclusiveRange(8.0, 14.0));
    });
  });
}
