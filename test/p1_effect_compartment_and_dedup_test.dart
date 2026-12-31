import 'dart:math' as math;

import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

void main() {
  group('P1 #8: Exact piecewise-linear ramp integration', () {
    test('matches analytical linear-ramp solution across small and large steps', () {
      const k = 4.0;
      const dt = 2.0; // k * dt = 8.0 (large step where midpoint lags badly)
      const y0 = 10.0;
      const u0 = 20.0;
      const u1 = 100.0;
      const slope = (u1 - u0) / dt;

      final exact =
          u1 - slope / k + (y0 - u0 + slope / k) * math.exp(-k * dt);
      final singleStep = stepFirstOrderLinearRamp(y0, u0, u1, k, dt);
      expect(singleStep, closeTo(exact, 1e-12));

      // Splitting a linear ramp into 200 substeps reproduces singleStep identically.
      var y = y0;
      const subSteps = 200;
      const subDt = dt / subSteps;
      for (var i = 0; i < subSteps; i++) {
        final a = u0 + slope * (i * subDt);
        final b = u0 + slope * ((i + 1) * subDt);
        y = stepFirstOrderLinearRamp(y, a, b, k, subDt);
      }
      expect(y, closeTo(singleStep, 1e-10));

      // Small-step Taylor branch (x = k * dt = 1e-6) stays smooth & exact.
      const tinyDt = 2.5e-7;
      final tinyVal = stepFirstOrderLinearRamp(10.0, 10.0, 50.0, k, tinyDt);
      expect(tinyVal.isFinite, isTrue);
      expect(tinyVal, greaterThan(10.0));
      expect(tinyVal, lessThan(50.0));
    });
  });

  group('P1 #8: Molecular k_e0 binding independent of events.first', () {
    DrugRecord multiRouteDrug({Map<String, double>? extraParams}) {
      return DrugRecord.fromRawJson({
        'drug_id': 'journal_ketamine',
        'name': 'Ketamine',
        'category': 'Dissociative',
        'ddi_class': 'dissociative',
        'model_type': 'one_compartment',
        'group_id': 'ketamine',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 237.73,
        'routes': [
          {'route': 'oral', 'unit': 'mg'},
          {'route': 'insufflated', 'unit': 'mg'},
        ],
        'parameters': {
          'half_life': 3.0,
          'ka': 1.2,
          'volume_of_distribution': 3.0,
          'bioavailability': 0.25,
          ...?extraParams,
        },
        'route_params': {
          'insufflated': {'ka': 4.0, 'bioavailability': 0.50},
        },
        'duration_phases': {
          'oral': {
            'onset_h': 0.60,
            'comeup_h': 0.50,
            'peak_h': 1.5,
            'offset_h': 1.5,
            'total_h': 4.1,
          },
          'insufflated': {
            'onset_h': 0.08,
            'comeup_h': 0.20,
            'peak_h': 0.75,
            'offset_h': 0.75,
            'total_h': 1.78,
          },
        },
      });
    }

    test('honors explicit ke0 / t_half_ke0 and stays invariant to chronological dose route order', () {
      final explicit = multiRouteDrug(extraParams: {'ke0': 12.5});
      expect(resolveMolecularKe0(explicit), closeTo(12.5, 1e-12));

      final explicitHalf = multiRouteDrug(extraParams: {'t_half_ke0': 0.25});
      expect(resolveMolecularKe0(explicitHalf), closeTo(math.ln2 / 0.25, 1e-12));

      final drug = multiRouteDrug();
      final drugs = {drug.drugId: drug};

      // Shared PK plasma curve with a sharp peak starting at t = 1048h.
      final sharedTime = <double>[
        for (var t = 999.0; t <= 1054.0; t += 0.1) t,
      ];
      final sharedConc = <double>[
        for (final t in sharedTime)
          t < 1048.0
              ? 0.0
              : 200.0 *
                    (math.exp(-0.23 * (t - 1048.0)) -
                        math.exp(-4.0 * (t - 1048.0))),
      ];
      final sharedPk = [
        SimulationOutput(
          timeH: sharedTime,
          concentrations: sharedConc,
          drugName: 'Ketamine',
          groupId: 'ketamine',
          displayUnit: 'ng/mL',
          molecularWeight: 237.73,
        ),
      ];

      // Scenario A: events.first is slow 'oral' (onset_h = 0.60).
      const oralFirst = [
        DoseRecord(
          doseId: 'd-oral',
          drugId: 'journal_ketamine',
          doseAmount: 100.0,
          timestamp: 1000.0,
          route: 'oral',
        ),
        DoseRecord(
          doseId: 'd-snort',
          drugId: 'journal_ketamine',
          doseAmount: 50.0,
          timestamp: 1048.0,
          route: 'insufflated',
        ),
      ];
      // Scenario B: events.first is fast 'insufflated' (onset_h = 0.08).
      const snortFirst = [
        DoseRecord(
          doseId: 'd-snort-0',
          drugId: 'journal_ketamine',
          doseAmount: 50.0,
          timestamp: 1000.0,
          route: 'insufflated',
        ),
        DoseRecord(
          doseId: 'd-snort',
          drugId: 'journal_ketamine',
          doseAmount: 50.0,
          timestamp: 1048.0,
          route: 'insufflated',
        ),
      ];

      final effA = simulateEffectSeries(
        oralFirst,
        (id) => drugs[id],
        pkResults: sharedPk,
        weightKg: 70,
      ).first;
      final effB = simulateEffectSeries(
        snortFirst,
        (id) => drugs[id],
        pkResults: sharedPk,
        weightKg: 70,
      ).first;

      // Because k_e0 is bound to the molecule rather than events.first, both
      // histories produce identical effect-site equilibration on the 1048h peak.
      for (final probeT in [1048.15, 1048.35, 1048.65, 1049.0]) {
        expect(
          effA.interpolateIntensity(probeT, applyTolerance: false),
          closeTo(
            effB.interpolateIntensity(probeT, applyTolerance: false),
            1e-9,
          ),
        );
      }
    });
  });

  group('P1 #8: Shared groupId deduplication in buildTargetEffectChartSeries', () {
    test('does not double-count two formulations sharing the same occupancy PK groupId', () {
      final sertIr = DrugRecord.fromRawJson({
        'drug_id': 'journal_sertraline_ir',
        'name': 'Sertraline IR',
        'category': 'Antidepressant',
        'ddi_class': 'ssri',
        'pd_mode': 'occupancy',
        'model_type': 'one_compartment',
        'group_id': 'sertraline',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 306.23,
        'routes': [
          {'route': 'oral', 'unit': 'mg'},
        ],
        'parameters': {
          'half_life': 26.0,
          'ka': 0.8,
          'volume_of_distribution': 20.0,
          'bioavailability': 0.44,
        },
      });
      final sertSalt = DrugRecord.fromRawJson({
        'drug_id': 'journal_sertraline_hcl',
        'name': 'Sertraline HCl',
        'category': 'Antidepressant',
        'ddi_class': 'ssri',
        'pd_mode': 'occupancy',
        'model_type': 'one_compartment',
        'group_id': 'sertraline', // same shared PK groupId
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 306.23,
        'routes': [
          {'route': 'oral', 'unit': 'mg'},
        ],
        'parameters': {
          'half_life': 26.0,
          'ka': 0.8,
          'volume_of_distribution': 20.0,
          'bioavailability': 0.44,
        },
      });

      final drugs = {sertIr.drugId: sertIr, sertSalt.drugId: sertSalt};
      const doses = [
        DoseRecord(
          doseId: 's1',
          drugId: 'journal_sertraline_ir',
          doseAmount: 25.0,
          timestamp: 1000.0,
          route: 'oral',
        ),
        DoseRecord(
          doseId: 's2',
          drugId: 'journal_sertraline_hcl',
          doseAmount: 25.0,
          timestamp: 1000.0,
          route: 'oral',
        ),
      ];

      final pk = simulatePk(doses: doses, drugsById: drugs, weightKg: 70);
      expect(pk.length, 1); // Both formulations share ONE combined PK curve.

      final indiv = simulateEffectSeries(
        doses,
        (id) => drugs[id],
        pkResults: pk,
        weightKg: 70,
      );
      expect(indiv.length, 2);

      final merged = buildTargetEffectChartSeries(indiv);
      expect(merged.length, 1);

      // Merged normalized drive must equal the single combined PK moiety drive,
      // NOT 2x the combined drive!
      final singleDrive = indiv.first.interpolateNormalizedDrive(1006.0);
      final mergedDrive = merged.first.interpolateNormalizedDrive(1006.0);
      expect(mergedDrive, closeTo(singleDrive, singleDrive * 0.02));
    });

    test('deduplicates shared groupId while still summing distinct molecules in acute target group', () {
      final ampIr = DrugRecord.fromRawJson({
        'drug_id': 'journal_amp_ir',
        'name': 'Amphetamine IR',
        'category': 'Stimulant',
        'ddi_class': 'stimulant',
        'model_type': 'one_compartment',
        'group_id': 'amphetamine',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 135.21,
        'routes': [
          {'route': 'oral', 'unit': 'mg'},
        ],
        'parameters': {
          'half_life': 10.0,
          'ka': 1.2,
          'volume_of_distribution': 4.0,
          'bioavailability': 0.75,
        },
        'dosage_tiers': {
          'unit': 'mg',
          'light': 5.0,
          'common': 15.0,
          'strong': 30.0,
          'danger': 60.0,
        },
      });
      final ampXr = DrugRecord.fromRawJson({
        'drug_id': 'journal_amp_xr',
        'name': 'Amphetamine XR',
        'category': 'Stimulant',
        'ddi_class': 'stimulant',
        'model_type': 'one_compartment',
        'group_id': 'amphetamine', // same active moiety
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 135.21,
        'routes': [
          {'route': 'oral', 'unit': 'mg'},
        ],
        'parameters': {
          'half_life': 10.0,
          'ka': 0.4,
          'volume_of_distribution': 4.0,
          'bioavailability': 0.75,
        },
        'dosage_tiers': {
          'unit': 'mg',
          'light': 5.0,
          'common': 15.0,
          'strong': 30.0,
          'danger': 60.0,
        },
      });
      final mph = DrugRecord.fromRawJson({
        'drug_id': 'journal_methylphenidate',
        'name': 'Methylphenidate',
        'category': 'Stimulant',
        'ddi_class': 'stimulant',
        'model_type': 'one_compartment',
        'group_id': 'methylphenidate', // distinct active moiety in DAT/NET
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 233.31,
        'routes': [
          {'route': 'oral', 'unit': 'mg'},
        ],
        'parameters': {
          'half_life': 3.5,
          'ka': 1.5,
          'volume_of_distribution': 2.5,
          'bioavailability': 0.30,
        },
        'dosage_tiers': {
          'unit': 'mg',
          'light': 5.0,
          'common': 20.0,
          'strong': 40.0,
          'danger': 80.0,
        },
      });

      final drugs = {
        ampIr.drugId: ampIr,
        ampXr.drugId: ampXr,
        mph.drugId: mph,
      };
      const doses = [
        DoseRecord(
          doseId: 'a1',
          drugId: 'journal_amp_ir',
          doseAmount: 10.0,
          timestamp: 2000.0,
          route: 'oral',
        ),
        DoseRecord(
          doseId: 'a2',
          drugId: 'journal_amp_xr',
          doseAmount: 10.0,
          timestamp: 2000.0,
          route: 'oral',
        ),
        DoseRecord(
          doseId: 'm1',
          drugId: 'journal_methylphenidate',
          doseAmount: 15.0,
          timestamp: 2000.0,
          route: 'oral',
        ),
      ];

      final pk = simulatePk(doses: doses, drugsById: drugs, weightKg: 70);
      final indiv = simulateEffectSeries(
        doses,
        (id) => drugs[id],
        pkResults: pk,
        weightKg: 70,
      );
      final merged = buildTargetEffectChartSeries(indiv);
      expect(merged.length, 1);

      final ampIrSeries = indiv.firstWhere((s) => s.drugId == ampIr.drugId);
      final ampXrSeries = indiv.firstWhere((s) => s.drugId == ampXr.drugId);
      final mphSeries = indiv.firstWhere((s) => s.drugId == mph.drugId);

      const probeT = 2002.5;
      final expectedSum =
          math.max(
            ampIrSeries.interpolateNormalizedDrive(probeT),
            ampXrSeries.interpolateNormalizedDrive(probeT),
          ) +
          mphSeries.interpolateNormalizedDrive(probeT);
      final actualSum = merged.first.interpolateNormalizedDrive(probeT);
      expect(actualSum, closeTo(expectedSum, expectedSum * 0.03));
    });
  });
}
