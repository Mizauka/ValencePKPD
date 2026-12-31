import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

DrugRecord _makeAlcohol() => DrugRecord.fromRawJson({
  'drug_id': 'journal_alcohol',
  'name': 'Alcohol',
  'category': 'Depressant',
  'ddi_class': 'alcohol',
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
    'volume_of_distribution': 0.615,
    'widmark_r': 0.615,
    'ka': 2.5,
    'widmark_vmax_mg_dl_h': 15.0,
    'widmark_km_mg_dl': 5.0,
    'bioavailability': 1.0,
  },
});

DrugRecord _makeLithium() => DrugRecord.fromRawJson({
  'drug_id': 'journal_lithium',
  'name': 'Lithium',
  'category': 'Mood Stabilizer',
  'model_type': 'one_compartment',
  'group_id': 'Lithium',
  'dose_unit': 'mg',
  'display_unit': 'mg/L',
  'molecular_weight': 6.94,
  'depot_model': false,
  'allometric_weight': true,
  'routes': [
    {'route': 'oral', 'unit': 'mg'},
  ],
  'parameters': {
    'volume_of_distribution': 0.7,
    'half_life': 24.0,
    'ka': 1.2,
    'bioavailability': 0.95,
  },
});

DrugRecord _makeDiazepam() => DrugRecord.fromRawJson({
  'drug_id': 'journal_diazepam',
  'name': 'Diazepam',
  'category': 'Benzodiazepine',
  'ddi_class': 'benzodiazepine',
  'model_type': 'one_compartment',
  'group_id': 'Diazepam',
  'dose_unit': 'mg',
  'display_unit': 'ng/mL',
  'molecular_weight': 284.74,
  'depot_model': false,
  'allometric_weight': true,
  'routes': [
    {'route': 'oral', 'unit': 'mg'},
  ],
  'parameters': {
    'volume_of_distribution': 1.1,
    'half_life': 36.0,
    'ka': 1.5,
    'bioavailability': 0.95,
  },
});

void main() {
  group('UserPhysiology & Body-Composition PK/PD Scaling', () {
    test('derives BMI, BSA, Janmahasatian FFM, and round-trips JSON', () {
      const phys = UserPhysiology(
        weightKg: 70.0,
        heightCm: 175.0,
        albuminGL: 44.5,
        baselineShbgNmolL: 48.0,
        cypPhenotypes: {'CYP2D6': 'IM'},
      );
      expect(phys.hasBodyComposition, isTrue);
      expect(phys.isBodyFatEstimated, isTrue);
      expect(phys.bmi, closeTo(22.857, 1e-2));
      expect(phys.bsaM2, closeTo(1.845, 1e-2));
      expect(phys.leanBodyMassKg, isNotNull);
      expect(phys.leanBodyMassKg!, inInclusiveRange(45.0, 58.0));
      expect(phys.fatMassKg!, closeTo(70.0 - phys.leanBodyMassKg!, 1e-9));
      expect(phys.effectiveBodyFatPercent!, inInclusiveRange(20.0, 35.0));

      final json = phys.toJson(includeWeight: true);
      final restored = UserPhysiology.fromJson(json);
      expect(restored, equals(phys));

      // Explicit body fat % overrides BMI estimate
      final explicit = phys.copyWith(bodyFatPercent: 18.0);
      expect(explicit.isBodyFatEstimated, isFalse);
      expect(explicit.effectiveBodyFatPercent, closeTo(18.0, 1e-9));
      expect(explicit.leanBodyMassKg, closeTo(70.0 * 0.82, 1e-9));
    });

    test(
      'weight-only mode and 25% reference body fat preserve exact legacy PK parity',
      () {
        final diazepam = _makeDiazepam();
        final alcohol = _makeAlcohol();
        final drugs = {
          diazepam.drugId: diazepam,
          alcohol.drugId: alcohol,
        };
        final doses = [
          const DoseRecord(
            doseId: 'd1',
            drugId: 'journal_diazepam',
            doseAmount: 10.0,
            timestamp: 100.0,
            route: 'oral',
          ),
          const DoseRecord(
            doseId: 'a1',
            drugId: 'journal_alcohol',
            doseAmount: 28000.0, // 28 g ethanol
            timestamp: 100.0,
            route: 'oral',
          ),
        ];

        final legacy = simulatePk(
          doses: doses,
          drugsById: drugs,
          weightKg: 70.0,
        );
        final weightOnlyPhys = simulatePk(
          doses: doses,
          drugsById: drugs,
          physiology: const UserPhysiology(weightKg: 70.0),
        );
        final refBfPhys = simulatePk(
          doses: doses,
          drugsById: drugs,
          physiology: const UserPhysiology(
            weightKg: 70.0,
            bodyFatPercent: 25.0,
          ),
        );

        expect(weightOnlyPhys.length, legacy.length);
        expect(refBfPhys.length, legacy.length);
        for (var k = 0; k < legacy.length; k++) {
          expect(weightOnlyPhys[k].concentrations.length, legacy[k].concentrations.length);
          expect(refBfPhys[k].concentrations.length, legacy[k].concentrations.length);
          for (var i = 0; i < legacy[k].concentrations.length; i++) {
            expect(
              weightOnlyPhys[k].concentrations[i],
              closeTo(legacy[k].concentrations[i], 1e-12),
            );
            expect(
              refBfPhys[k].concentrations[i],
              closeTo(legacy[k].concentrations[i], 1e-9),
            );
          }
        }
      },
    );

    test(
      'hydrophilic drugs (alcohol Widmark & lithium) peak higher at higher body fat for identical weight',
      () {
        final alcohol = _makeAlcohol();
        final lithium = _makeLithium();
        final drugs = {alcohol.drugId: alcohol, lithium.drugId: lithium};
        final doses = [
          const DoseRecord(
            doseId: 'a1',
            drugId: 'journal_alcohol',
            doseAmount: 28000.0,
            timestamp: 100.0,
            route: 'oral',
          ),
          const DoseRecord(
            doseId: 'l1',
            drugId: 'journal_lithium',
            doseAmount: 600.0,
            timestamp: 100.0,
            route: 'oral',
          ),
        ];

        const lean75 = UserPhysiology(weightKg: 75.0, bodyFatPercent: 14.0);
        const highBf75 = UserPhysiology(weightKg: 75.0, bodyFatPercent: 38.0);

        final leanSim = simulatePk(
          doses: doses,
          drugsById: drugs,
          physiology: lean75,
        );
        final highBfSim = simulatePk(
          doses: doses,
          drugsById: drugs,
          physiology: highBf75,
        );

        double peakOf(List<SimulationOutput> list, String group) => list
            .firstWhere((s) => s.groupId == group)
            .concentrations
            .reduce((a, b) => a > b ? a : b);

        final alcLeanPeak = peakOf(leanSim, 'Alcohol');
        final alcHighBfPeak = peakOf(highBfSim, 'Alcohol');
        expect(alcHighBfPeak, greaterThan(alcLeanPeak * 1.25));

        final liLeanPeak = peakOf(leanSim, 'Lithium');
        final liHighBfPeak = peakOf(highBfSim, 'Lithium');
        expect(liHighBfPeak, greaterThan(liLeanPeak * 1.25));
      },
    );

    test(
      'lipophilic drugs (diazepam) expand Vd and lengthen half-life at higher body fat',
      () {
        final diazepam = _makeDiazepam();
        final drugs = {diazepam.drugId: diazepam};
        final doses = [
          const DoseRecord(
            doseId: 'd1',
            drugId: 'journal_diazepam',
            doseAmount: 10.0,
            timestamp: 100.0,
            route: 'oral',
          ),
        ];

        const lean80 = UserPhysiology(weightKg: 80.0, bodyFatPercent: 15.0);
        const highBf80 = UserPhysiology(weightKg: 80.0, bodyFatPercent: 40.0);

        final leanOut = simulatePk(
          doses: doses,
          drugsById: drugs,
          physiology: lean80,
        ).first;
        final highBfOut = simulatePk(
          doses: doses,
          drugsById: drugs,
          physiology: highBf80,
        ).first;

        final leanPeak = leanOut.concentrations.reduce((a, b) => a > b ? a : b);
        final highBfPeak = highBfOut.concentrations.reduce(
          (a, b) => a > b ? a : b,
        );
        // Larger adipose Vd reduces initial peak concentration per mg
        expect(highBfPeak, lessThan(leanPeak * 0.85));

        // Lower ke = CL / Vd lengthens elimination tail -> higher retention at +72h
        final lean72 =
            interpolateConcentration(leanOut.timeH, leanOut.concentrations, 172.0) ??
            0.0;
        final highBf72 =
            interpolateConcentration(
              highBfOut.timeH,
              highBfOut.concentrations,
              172.0,
            ) ??
            0.0;
        expect(highBf72 / highBfPeak, greaterThan((lean72 / leanPeak) * 1.3));
      },
    );

    test(
      'DrugRecord parses/validates reserved vd_scaling_mode and log_p hooks (§30.12)',
      () {
        final custom = DrugRecord.fromRawJson({
          'drug_id': 'custom_lipo',
          'name': 'Custom Lipophilic',
          'model_type': 'one_compartment',
          'group_id': 'CustomLipo',
          'dose_unit': 'mg',
          'display_unit': 'ng/mL',
          'molecular_weight': 300.0,
          'depot_model': false,
          'vd_scaling_mode': 'total_weight',
          'log_p': 3.8,
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {
            'volume_of_distribution': 2.0,
            'half_life': 12.0,
            'ka': 1.0,
            'bioavailability': 0.8,
          },
        });
        expect(custom.vdScalingMode, BodyCompositionScalingMode.totalWeight);
        expect(custom.logP, closeTo(3.8, 1e-9));

        final serialized = custom.toRawJson();
        expect(serialized['vd_scaling_mode'], 'total_weight');
        expect(serialized['log_p'], 3.8);

        // Opting into total_weight makes Vd insensitive to body fat %
        final profile = resolveDrugBodyCompositionProfile(custom);
        const highBf = UserPhysiology(weightKg: 80.0, bodyFatPercent: 42.0);
        expect(highBf.effectiveVdWeightKg(profile), closeTo(80.0, 1e-9));

        // Strict parsing rejects unknown vd_scaling_mode and out-of-range log_p
        expect(
          () => DrugRecord.fromRawJson({
            ...serialized,
            'vd_scaling_mode': 'invalid_mode',
          }),
          throwsFormatException,
        );
        expect(
          () => DrugRecord.fromRawJson({...serialized, 'log_p': 99.0}),
          throwsFormatException,
        );
      },
    );

    test('ValenceUserData & ValenceEngine persist and apply physiology', () {
      final engine = ValenceEngine();
      engine.setPhysiology(
        const UserPhysiology(
          weightKg: 64.0,
          heightCm: 170.0,
          bodyFatPercent: 28.0,
          albuminGL: 42.0,
          baselineShbgNmolL: 52.0,
        ),
      );
      final encoded = engine.serializeUserData();

      final restored = ValenceEngine();
      restored.loadUserData(encoded);
      expect(restored.getWeight(), closeTo(64.0, 1e-9));
      expect(restored.getPhysiology().heightCm, closeTo(170.0, 1e-9));
      expect(restored.getPhysiology().bodyFatPercent, closeTo(28.0, 1e-9));
      expect(restored.getPhysiology().albuminGL, closeTo(42.0, 1e-9));
      expect(restored.getPhysiology().baselineShbgNmolL, closeTo(52.0, 1e-9));
    });

    test(
      'bi_exponential with cl_l_per_h conserves AUC without quadratic W_vd scaling and extends high-BF lipophilic tail',
      () {
        final biExp = DrugRecord.fromRawJson({
          'drug_id': 'test_biexp_cl',
          'name': 'Test BiExp',
          'category': 'Benzodiazepine',
          'ddi_class': 'benzodiazepine',
          'model_type': 'bi_exponential',
          'group_id': 'TestBiExp',
          'dose_unit': 'mg',
          'display_unit': 'mg/L',
          'molecular_weight': 300.0,
          'depot_model': false,
          'allometric_weight': false,
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {
            'half_life': 40.0,
            'volume_of_distribution': 10.0,
            'cl_l_per_h': 10.0,
            'ka': 0.8,
            'bioavailability': 1.0,
            'alpha': 0.25,
            'beta': 0.0173,
            'w_fast': 2.0,
          },
        });
        final doses = [
          const DoseRecord(
            doseId: 'b1',
            drugId: 'test_biexp_cl',
            doseAmount: 100.0,
            timestamp: 100.0,
            route: 'oral',
          ),
        ];

        const refPhys = UserPhysiology(weightKg: 80.0, bodyFatPercent: 25.0);
        const highBfPhys = UserPhysiology(weightKg: 80.0, bodyFatPercent: 40.0);

        final refOut = simulatePk(
          doses: doses,
          drugsById: {biExp.drugId: biExp},
          physiology: refPhys,
        ).first;
        final highOut = simulatePk(
          doses: doses,
          drugsById: {biExp.drugId: biExp},
          physiology: highBfPhys,
        ).first;

        double trapz(List<double> t, List<double> c) {
          var s = 0.0;
          for (var i = 1; i < t.length; i++) {
            s += 0.5 * (c[i - 1] + c[i]) * (t[i] - t[i - 1]);
          }
          return s;
        }

        final aucRef = trapz(refOut.timeH, refOut.concentrations);
        final aucHigh = trapz(highOut.timeH, highOut.concentrations);

        // True AUC = Dose / CL_eff, where CL_eff = 10.0 * (W_cl / W).
        // Must NOT be distorted by W_vd / W_cl!
        final expectedRef = 100.0 / 10.0; // 10.0 mg*h/L
        final expectedHigh =
            100.0 / (10.0 * (highBfPhys.effectiveClearanceWeightKg() / 80.0));
        expect(aucRef, closeTo(expectedRef, expectedRef * 0.03));
        expect(aucHigh, closeTo(expectedHigh, expectedHigh * 0.03));

        // High BF lengthens lipophilic half-life -> simulation horizon must extend
        expect(highOut.timeH.last, greaterThan(refOut.timeH.last + 48.0));
      },
    );

    test(
      'prodrug ester sharing active-moiety group scales Vd and ke consistently from parent profile',
      () {
        final parentE2 = DrugRecord.fromRawJson({
          'drug_id': 'hrt_e2',
          'name': 'Estradiol',
          'category': 'Endocrine',
          'model_type': 'one_compartment',
          'group_id': 'E2',
          'dose_unit': 'mg',
          'display_unit': 'pg/mL',
          'molecular_weight': 272.38,
          'depot_model': false,
          'allometric_weight': true,
          'log_p': 4.0,
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {
            'half_life': 1.69,
            'volume_of_distribution': 2.0,
            'ka': 0.32,
            'bioavailability': 0.03,
            'k_clear': 0.41,
          },
        });
        Map<String, dynamic> esterRaw(double? logP) => {
          'drug_id': 'hrt_ev',
          'name': 'Estradiol Valerate',
          'category': 'Endocrine',
          'model_type': 'multi_compartment',
          'group_id': 'E2',
          'dose_unit': 'mg',
          'display_unit': 'pg/mL',
          'molecular_weight': 356.5,
          'depot_model': true,
          'allometric_weight': true,
          if (logP != null) 'log_p': logP,
          'routes': [
            {'route': 'injection', 'unit': 'mg'},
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
          },
        };
        final evDefault = DrugRecord.fromRawJson(esterRaw(null));
        final evHighLogP = DrugRecord.fromRawJson(esterRaw(6.4));
        const phys = UserPhysiology(weightKg: 80.0, bodyFatPercent: 38.0);
        final doses = [
          const DoseRecord(
            doseId: 'i1',
            drugId: 'hrt_ev',
            doseAmount: 5.0,
            timestamp: 100.0,
            route: 'injection',
          ),
        ];

        final simA = simulatePk(
          doses: doses,
          drugsById: {parentE2.drugId: parentE2, evDefault.drugId: evDefault},
          physiology: phys,
        ).first;
        final simB = simulatePk(
          doses: doses,
          drugsById: {parentE2.drugId: parentE2, evHighLogP.drugId: evHighLogP},
          physiology: phys,
        ).first;

        expect(simA.concentrations.length, simB.concentrations.length);
        for (var i = 0; i < simA.concentrations.length; i++) {
          expect(simB.concentrations[i], closeTo(simA.concentrations[i], 1e-12));
        }
      },
    );
  });
}
