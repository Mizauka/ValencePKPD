import 'dart:math' as math;

import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

void main() {
  group('Round-5 Pharmacology & Medical Fact Audit Engine Fixes', () {
    test(
      'alias_of preserves salt/prodrug equivalence_factor and molar_stoichiometry (Li2CO3 -> Li+, Vyvanse, Oxybate)',
      () {
        final liParent = DrugRecord.fromRawJson({
          'drug_id': 'journal_lithium',
          'name': 'Lithium (as lithium carbonate)',
          'group_id': 'Li',
          'is_parent': true,
          'model_type': 'one_compartment',
          'dose_unit': 'mg',
          'display_unit': 'mg/L',
          'molecular_weight': 6.94,
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {
            'half_life': 20.0,
            'ka': 2.7194,
            'volume_of_distribution': 0.8,
            'bioavailability': 1.0,
            'equivalence_factor': 0.1879,
          },
        });
        final liCarb = DrugRecord.fromRawJson({
          'drug_id': 'journal_lithium_carbonate',
          'name': 'Lithium carbonate',
          'group_id': 'Li',
          'alias_of': 'journal_lithium',
          'model_type': 'one_compartment',
          'dose_unit': 'mg',
          'display_unit': 'mg/L',
          'molecular_weight': 73.89,
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {
            'half_life': 20.0,
            'ka': 2.7194,
            'volume_of_distribution': 0.8,
            'bioavailability': 1.0,
            'equivalence_factor': 0.1879,
            'molar_stoichiometry': 2.0,
          },
        });

        // 1 mol Li2CO3 (73.89 g) yields 2 mol Li+ -> 36.945 g per mol Li+.
        expect(liCarb.effectiveMolarWeight, closeTo(36.945, 0.01));

        // Simulate 7 days of 1200 mg/day Li2CO3 (600 mg BID) on a 65 kg adult:
        // Css,avg = (1200 * 0.1879) / ((ln2/20) * 0.8 * 65 * 24) = 5.21 mg/L (~0.75 mmol/L),
        // squarely inside 4.2–8.3 mg/L (0.6–1.2 mmol/L), NOT 5.32x inflated (~28 mg/L).
        final doses = <DoseRecord>[
          for (var d = 0; d < 14; d++)
            DoseRecord(
              doseId: 'li-$d',
              drugId: d.isEven ? 'journal_lithium_carbonate' : 'journal_lithium',
              doseAmount: 600.0,
              timestamp: 1000.0 + d * 12.0,
              route: 'oral',
            ),
        ];
        final out = simulatePk(
          doses: doses,
          drugsById: {
            liParent.drugId: liParent,
            liCarb.drugId: liCarb,
          },
          weightKg: 65.0,
        ).single;

        final cTrough = interpolateConcentration(
          out.timeH,
          out.concentrations,
          1000.0 + 13 * 12.0 + 11.5,
        )!;
        expect(cTrough, inInclusiveRange(4.0, 6.5));
        final cMmol = convertConcentration(
          cTrough,
          'mg/L',
          'mmol/L',
          out.molecularWeight,
        );
        expect(cMmol, inInclusiveRange(0.58, 0.95));

        // Also verify when alias carries equivalence_factor (0.826) and canonical
        // parent has none (sodium oxybate -> GHB).
        final ghb = DrugRecord.fromRawJson({
          'drug_id': 'journal_ghb',
          'name': 'GHB',
          'group_id': 'ghb',
          'is_parent': true,
          'model_type': 'one_compartment',
          'dose_unit': 'g',
          'display_unit': 'mg/L',
          'molecular_weight': 104.1,
          'routes': [
            {'route': 'oral', 'unit': 'g'},
          ],
          'parameters': {
            'half_life': 0.75,
            'ka': 1.1,
            'volume_of_distribution': 0.4,
            'bioavailability': 0.88,
          },
        });
        final oxybate = DrugRecord.fromRawJson({
          'drug_id': 'journal_oxybate',
          'name': 'Sodium oxybate',
          'group_id': 'ghb',
          'alias_of': 'journal_ghb',
          'model_type': 'one_compartment',
          'dose_unit': 'g',
          'display_unit': 'mg/L',
          'molecular_weight': 126.09,
          'routes': [
            {'route': 'oral', 'unit': 'g'},
          ],
          'parameters': {
            'half_life': 0.75,
            'ka': 1.1,
            'volume_of_distribution': 0.4,
            'bioavailability': 0.88,
            'equivalence_factor': 0.826,
          },
        });
        final outGhb = simulatePk(
          doses: const [
            DoseRecord(
              doseId: 'g1',
              drugId: 'journal_ghb',
              doseAmount: 1000.0,
              timestamp: 100.0,
              route: 'oral',
            ),
          ],
          drugsById: {'journal_ghb': ghb, 'journal_oxybate': oxybate},
          weightKg: 70.0,
        ).single;
        final outOxy = simulatePk(
          doses: const [
            DoseRecord(
              doseId: 'o1',
              drugId: 'journal_oxybate',
              doseAmount: 1000.0,
              timestamp: 100.0,
              route: 'oral',
            ),
          ],
          drugsById: {'journal_ghb': ghb, 'journal_oxybate': oxybate},
          weightKg: 70.0,
        ).single;
        final peakGhb = outGhb.concentrations.reduce(math.max);
        final peakOxy = outOxy.concentrations.reduce(math.max);
        expect(peakOxy / peakGhb, closeTo(0.826, 1e-4));
      },
    );

    test(
      'vd_basis accepts "VdF" / "V1/F" / "unknown" strictly and estimated_params parses per-parameter flags',
      () {
        final dulox = DrugRecord.fromRawJson({
          'drug_id': 'journal_duloxetine',
          'name': 'Duloxetine',
          'model_type': 'one_compartment',
          'vd_basis': 'VdF',
          'estimated_pk': true,
          'estimated_params': {
            'ka': true,
            'bioavailability': false,
            'volume_of_distribution': false,
            'half_life': false,
          },
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {
            'half_life': 12.0,
            'ka': 0.6,
            'volume_of_distribution': 23.4,
            'bioavailability': 0.5,
          },
        });
        expect(dulox.vdBasis, VdBasis.vdOverF);
        expect(dulox.effectiveVdPerKg(), closeTo(11.7, 1e-9));
        expect(dulox.isPkParameterEstimated('ka'), isTrue);
        expect(dulox.isPkParameterEstimated('half_life'), isFalse);

        final unk = DrugRecord.fromRawJson({
          'drug_id': 'd_unk',
          'name': 'Unknown Vd Basis',
          'model_type': 'one_compartment',
          'vd_basis': 'unknown',
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {
            'half_life': 6.0,
            'ka': 1.0,
            'volume_of_distribution': 2.0,
            'bioavailability': 0.5,
          },
        });
        expect(unk.vdBasis, isNull);
        expect(unk.effectiveVdPerKg(), closeTo(2.0, 1e-9));
      },
    );

    test(
      'ddi_class_status: "none_confirmed" blocks category fallback while keeping active_metabolite.ddi_class',
      () {
        final pamora = DrugRecord.fromRawJson({
          'drug_id': 'journal_alvimopan',
          'name': 'Alvimopan',
          'category': 'Opioid',
          'ddi_class': null,
          'ddi_class_status': 'none_confirmed',
          'model_type': 'one_compartment',
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {
            'half_life': 10.0,
            'ka': 1.0,
            'volume_of_distribution': 0.5,
            'bioavailability': 0.06,
          },
        });
        final epa = DrugRecord.fromRawJson({
          'drug_id': 'journal_ethyl_eicosapentaenoate',
          'name': 'Ethyl eicosapentaenoate',
          'category': 'Antipsychotic',
          'ddi_class_status': 'none_confirmed',
          'model_type': 'one_compartment',
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {
            'half_life': 37.0,
            'ka': 0.5,
            'volume_of_distribution': 1.2,
            'bioavailability': 0.8,
          },
        });
        expect(classifyDrugDdiGroup(pamora), isNull);
        expect(classifyDrugDdiClasses(pamora), isEmpty);
        expect(classifyDrugDdiGroup(epa), isNull);
        expect(classifyDrugDdiClasses(epa), isEmpty);
      },
    );

    test(
      'presystemic first-pass active metabolite formation and physical PK vs PD potency_ratio decoupling',
      () {
        // Codeine -> Morphine (potency_ratio: 10.0, active_moiety_sum defaults to false):
        // physical concentrations stay parent-only, metaboliteConcentrations stay
        // physical morphine ng/mL, effectConcentrations carry C_parent + 10 * C_met.
        final codeine = DrugRecord.fromRawJson({
          'drug_id': 'journal_codeine',
          'name': 'Codeine',
          'model_type': 'one_compartment',
          'display_unit': 'ng/mL',
          'molecular_weight': 299.36,
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {
            'half_life': 3.0,
            'ka': 1.5,
            'volume_of_distribution': 3.5,
            'bioavailability': 0.53,
          },
          'active_metabolite': {
            'name': 'Morphine',
            'formation_frac': 0.10,
            'half_life': 3.0,
            'volume_of_distribution': 3.5,
            'molecular_weight': 285.34,
            'potency_ratio': 10.0,
            'active_moiety_sum': false,
          },
        });

        final simCod = simulatePk(
          doses: const [
            DoseRecord(
              doseId: 'c1',
              drugId: 'journal_codeine',
              doseAmount: 60.0,
              timestamp: 100.0,
              route: 'oral',
            ),
          ],
          drugsById: {'journal_codeine': codeine},
          weightKg: 70.0,
        ).single;

        final cParent = interpolateConcentration(
          simCod.timeH,
          simCod.concentrations,
          103.0,
        )!;
        final cMetPhys = interpolateConcentration(
          simCod.timeH,
          simCod.metaboliteConcentrations!,
          103.0,
        )!;
        final cEff = interpolateConcentration(
          simCod.timeH,
          simCod.effectiveConcentrations,
          103.0,
        )!;
        // Morphine physical concentration is <15% of parent codeine, NOT 10x inflated!
        expect(cMetPhys, lessThan(cParent * 0.20));
        expect(cEff, closeTo(cParent + 10.0 * cMetPhys, 1e-4));

        // High first-pass DXM (F=0.11, fa=0.95, presystemic=true): DXO formation
        // reflects ~95% absorbed dose rather than 11% post-first-pass parent.
        Map<String, dynamic> dxmJson({required bool presystemic}) => {
          'drug_id': 'journal_dextromethorphan',
          'name': 'Dextromethorphan',
          'model_type': 'one_compartment',
          'display_unit': 'ng/mL',
          'molecular_weight': 271.40,
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {
            'half_life': 3.5,
            'ka': 1.2,
            'volume_of_distribution': 5.0,
            'bioavailability': 0.11,
          },
          'active_metabolite': {
            'name': 'Dextrorphan',
            'formation_frac': 0.85,
            'half_life': 4.0,
            'volume_of_distribution': 4.0,
            'molecular_weight': 257.37,
            'potency_ratio': 1.5,
            'presystemic': presystemic,
            'oral_absorption_frac': 0.95,
            'active_moiety_sum': false,
          },
        };
        final simSysOnly = simulatePk(
          doses: const [
            DoseRecord(
              doseId: 'd1',
              drugId: 'journal_dextromethorphan',
              doseAmount: 30.0,
              timestamp: 100.0,
              route: 'oral',
            ),
          ],
          drugsById: {
            'journal_dextromethorphan': DrugRecord.fromRawJson(
              dxmJson(presystemic: false),
            ),
          },
          weightKg: 70.0,
        ).single;
        final simFirstPass = simulatePk(
          doses: const [
            DoseRecord(
              doseId: 'd1',
              drugId: 'journal_dextromethorphan',
              doseAmount: 30.0,
              timestamp: 100.0,
              route: 'oral',
            ),
          ],
          drugsById: {
            'journal_dextromethorphan': DrugRecord.fromRawJson(
              dxmJson(presystemic: true),
            ),
          },
          weightKg: 70.0,
        ).single;
        final peakSys = simSysOnly.metaboliteConcentrations!.reduce(math.max);
        final peakFp = simFirstPass.metaboliteConcentrations!.reduce(math.max);
        expect(peakFp / peakSys, greaterThan(6.0));
      },
    );

    test(
      'route dosage_tiers inherit outer scope by default and allow explicit route scope override',
      () {
        final tu = DrugRecord.fromRawJson({
          'drug_id': 'hrt_tu',
          'name': 'Testosterone Undecanoate',
          'model_type': 'one_compartment',
          'routes': [
            {'route': 'injection', 'unit': 'mg'},
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {
            'half_life': 24.0,
            'ka': 0.5,
            'volume_of_distribution': 2.0,
            'bioavailability': 0.07,
          },
          'dosage_tiers': {
            'unit': 'mg',
            'light': 500,
            'common': 750,
            'strong': 1000,
            'danger': 1500,
            'scope': 'single',
            'routes': {
              'oral': {
                'unit': 'mg',
                'light': 237,
                'common': 474,
                'strong': 632,
                'danger': 948,
                'scope': 'daily',
              },
            },
          },
        });
        expect(getDosageTiers(tu, 'injection')?.scope, 'single');
        expect(getDosageTiers(tu, 'oral')?.scope, 'daily');

        final e2 = DrugRecord.fromRawJson({
          'drug_id': 'hrt_e2',
          'name': 'Estradiol',
          'model_type': 'one_compartment',
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
            {'route': 'gel', 'unit': 'mg'},
          ],
          'parameters': {
            'half_life': 14.0,
            'ka': 1.0,
            'volume_of_distribution': 2.0,
            'bioavailability': 0.03,
          },
          'dosage_tiers': {
            'unit': 'mg',
            'light': 1,
            'common': 2,
            'strong': 6,
            'danger': 12,
            'scope': 'daily',
            'routes': {
              'gel': {
                'unit': 'mg',
                'light': 0.75,
                'common': 1.5,
                'strong': 3,
                'danger': 6,
              },
            },
          },
        });
        expect(getDosageTiers(e2, 'gel')?.scope, 'daily');
      },
    );
  });
}
