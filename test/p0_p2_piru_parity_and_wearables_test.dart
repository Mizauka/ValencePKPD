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
          {'pathway': 'CYP2D6', 'role': 'inhibitor', 'tier': 'strong', 'mbi': true},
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
          'volume_of_distribution': 25.0,
          'bioavailability': 0.53,
        },
        'cyp_roles': [
          {'pathway': 'CYP1A2', 'role': 'inhibitor', 'tier': 'strong'},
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
      expect(prodrugFindings.single.severity, DdiSeverity.unsafe);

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
        doses: const [
          DoseRecord(
            doseId: 'flx1',
            drugId: 'fluoxetine',
            doseAmount: 40.0,
            timestamp: 0.0,
            route: 'oral',
          ),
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
}
