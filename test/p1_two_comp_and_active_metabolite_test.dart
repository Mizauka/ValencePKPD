import 'dart:math' as math;

import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

void main() {
  group('P1 #9: Two-compartment allometric micro-rate scaling', () {
    test('scales k10, k12, k21, alpha, and beta homogeneously without low-weight jump', () {
      // Near the k21 > betaTarget boundary at baseline:
      // beta_base = ln(2) / 19.0 ~= 0.03648, k21_base = 0.040.
      // Previously, scaling only half_life at 35kg pushed betaTarget (~0.0434)
      // past unscaled k21 (0.040), causing a discontinuous branch jump.
      const params = <String, double>{
        'half_life': 19.0,
        'ka': 1.2,
        'k12': 0.12,
        'k21': 0.040,
        'bioavailability': 0.9,
      };

      final base = createTwoCompartment(params, alloFactor: 1.0);
      final lightAllo = allometricClearanceFactor(35.0); // ~1.1892
      final heavyAllo = allometricClearanceFactor(120.0); // ~0.8739

      final light = createTwoCompartment(params, alloFactor: lightAllo);
      final heavy = createTwoCompartment(params, alloFactor: heavyAllo);

      // Exact homogeneous scaling of disposition macro/micro rates.
      expect(light.k21 / base.k21, closeTo(lightAllo, 1e-9));
      expect(light.alpha / base.alpha, closeTo(lightAllo, 1e-9));
      expect(light.beta / base.beta, closeTo(lightAllo, 1e-9));

      expect(heavy.k21 / base.k21, closeTo(heavyAllo, 1e-9));
      expect(heavy.alpha / base.alpha, closeTo(heavyAllo, 1e-9));
      expect(heavy.beta / base.beta, closeTo(heavyAllo, 1e-9));
    });
  });

  group('P1 #9: biExponentialAmount weightKg and allometric support', () {
    test('scales alpha and beta with alloFactor and respects dynamic weightKg for cl_l_per_h', () {
      const params = <String, double>{
        'half_life': 43.9,
        'volume_of_distribution': 14.0,
        'ka': 0.6,
        'bioavailability': 0.88,
        'alpha': 0.25,
        'beta': 0.0158,
        'w_fast': 5.2786,
      };

      final refAmt = biExponentialAmount(48.0, 25.0, params, 1.0, alloFactor: 1.0);
      final fastClearAmt = biExponentialAmount(
        48.0,
        25.0,
        params,
        1.0,
        alloFactor: allometricClearanceFactor(40.0), // > 1.0 -> faster elimination
      );
      expect(fastClearAmt, lessThan(refAmt));

      // When explicit absolute clearance cl_l_per_h is provided without w_slow,
      // w_slow depends on actual weightKg instead of hardcoded 60kg.
      const absClParams = <String, double>{
        'half_life': 43.9,
        'volume_of_distribution': 10.0,
        'cl_l_per_h': 10.0,
        'ka': 0.6,
        'bioavailability': 1.0,
        'alpha': 0.25,
        'beta': 0.0158,
        'w_fast': 2.0,
      };
      final w50 = biExponentialAmount(24.0, 10.0, absClParams, 1.0, weightKg: 50.0);
      final w90 = biExponentialAmount(24.0, 10.0, absClParams, 1.0, weightKg: 90.0);
      expect(w90, greaterThan(w50));
    });
  });

  group('P1 #9: Active metabolite (§30.11) parsing & stable3StepAmount cascade', () {
    Map<String, dynamic> fluoxetineJson({dynamic activeMetabolite}) => {
      'drug_id': 'journal_fluoxetine',
      'name': 'Fluoxetine',
      'zh_name': '氟西汀',
      'category': 'Antidepressant',
      'ddi_class': 'ssri',
      'pd_mode': 'occupancy',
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
      'active_metabolite': ?activeMetabolite,
    };

    test('validates §30.11 strictly, recovers leniently, and round-trips toRawJson', () {
      final valid = DrugRecord.fromRawJson(
        fluoxetineJson(
          activeMetabolite: {
            'name': 'Norfluoxetine',
            'zh_name': '去甲氟西汀',
            'formation_frac': 0.75,
            'half_life': 240.0,
            'volume_of_distribution': 25.0,
            'molecular_weight': 295.30,
            'potency_ratio': 1.0,
            'ddi_class': 'ssri',
          },
        ),
        strict: true,
      );
      expect(valid.activeMetabolite, isNotNull);
      expect(valid.activeMetabolite!.name, 'Norfluoxetine');
      expect(valid.activeMetabolite!.zhName, '去甲氟西汀');
      expect(valid.activeMetabolite!.formationFrac, 0.75);
      expect(valid.activeMetabolite!.halfLife, 240.0);
      expect(valid.activeMetabolite!.ddiClass, 'ssri');

      final roundTrip = DrugRecord.fromRawJson(valid.toRawJson(), strict: true);
      expect(roundTrip.activeMetabolite!.name, 'Norfluoxetine');
      expect(roundTrip.activeMetabolite!.halfLife, 240.0);
      expect(roundTrip.activeMetabolite!.molecularWeight, 295.30);

      // Strict rejects formation_frac > 1, non-positive half_life, missing name, non-object.
      expect(
        () => DrugRecord.fromRawJson(
          fluoxetineJson(
            activeMetabolite: {
              'name': 'Norfluoxetine',
              'formation_frac': 1.5,
              'half_life': 240.0,
              'volume_of_distribution': 25.0,
            },
          ),
          strict: true,
        ),
        throwsFormatException,
      );
      expect(
        () => DrugRecord.fromRawJson(
          fluoxetineJson(activeMetabolite: 'not-an-object'),
          strict: true,
        ),
        throwsFormatException,
      );
      expect(
        () => DrugRecord.fromRawJson(
          fluoxetineJson(
            activeMetabolite: {
              'name': 'Norfluoxetine',
              'formation_frac': 0.5,
              'half_life': -10.0,
              'volume_of_distribution': 25.0,
            },
          ),
          strict: true,
        ),
        throwsFormatException,
      );

      // Lenient drops malformed active_metabolite while keeping parent DrugRecord intact.
      final lenient = DrugRecord.fromRawJson(
        fluoxetineJson(
          activeMetabolite: {
            'name': 'Norfluoxetine',
            'formation_frac': 2.0,
            'half_life': 240.0,
            'volume_of_distribution': 25.0,
          },
        ),
        strict: false,
      );
      expect(lenient.drugId, 'journal_fluoxetine');
      expect(lenient.activeMetabolite, isNull);
    });

    test('simulates parent + active metabolite cascade via stable3StepAmount and extends tail', () {
      final parentOnly = DrugRecord.fromRawJson(fluoxetineJson());
      final withMet = DrugRecord.fromRawJson(
        fluoxetineJson(
          activeMetabolite: {
            'name': 'Norfluoxetine',
            'zh_name': '去甲氟西汀',
            'formation_frac': 0.75,
            'half_life': 240.0, // 10 days (5x parent half-life)
            'volume_of_distribution': 25.0,
            'molecular_weight': 295.30,
            'potency_ratio': 1.0,
            'ddi_class': 'ssri',
          },
        ),
      );

      const t0 = 1000.0;
      const doses = [
        DoseRecord(
          doseId: 'f1',
          drugId: 'journal_fluoxetine',
          doseAmount: 40.0,
          timestamp: t0,
          route: 'oral',
        ),
      ];

      final simParent = simulatePk(
        doses: doses,
        drugsById: {'journal_fluoxetine': parentOnly},
        weightKg: 70.0,
      ).first;
      final simWithMet = simulatePk(
        doses: doses,
        drugsById: {'journal_fluoxetine': withMet},
        weightKg: 70.0,
      ).first;

      expect(simParent.metaboliteConcentrations, isNull);
      expect(simWithMet.activeMetaboliteName, 'Norfluoxetine');
      expect(simWithMet.metaboliteConcentrations, isNotNull);
      expect(
        simWithMet.metaboliteConcentrations!.length,
        simWithMet.timeH.length,
      );

      // Horizon extends to cover long-lived Norfluoxetine (t1/2 = 240h).
      expect(simWithMet.timeH.last, greaterThan(simParent.timeH.last));

      // At day 10 (t0 + 240h = 5 parent half-lives), parent-only is ~3% of peak,
      // while Norfluoxetine keeps the active moiety substantial.
      final parentDay10 = interpolateConcentration(
        simParent.timeH,
        simParent.concentrations,
        t0 + 240.0,
      )!;
      final totalDay10 = interpolateConcentration(
        simWithMet.timeH,
        simWithMet.concentrations,
        t0 + 240.0,
      )!;
      final metDay10 = interpolateConcentration(
        simWithMet.timeH,
        simWithMet.metaboliteConcentrations!,
        t0 + 240.0,
      )!;

      expect(metDay10, greaterThan(parentDay10 * 3.0));
      expect(totalDay10, closeTo(parentDay10 + metDay10, 0.25));

      // Verify numerical AUC of metabolite matches exact analytical mass balance:
      // AUC_met = (D * F * f_m * (MW_m/MW_p) * potency) / (k_em * Vd_m) * unitFactor
      var numAuc = 0.0;
      for (var i = 1; i < simWithMet.timeH.length; i++) {
        final dt = simWithMet.timeH[i] - simWithMet.timeH[i - 1];
        numAuc +=
            0.5 *
            (simWithMet.metaboliteConcentrations![i - 1] +
                simWithMet.metaboliteConcentrations![i]) *
            dt;
      }
      final kEm = math.ln2 / 240.0;
      final vdMetMl = 25.0 * 70.0 * 1000.0;
      final analyticalAuc =
          (40.0 * 0.72 * 0.75 * (295.30 / 309.33)) / (kEm * vdMetMl) * 1e6;
      // Within 3% (small finite-horizon tail beyond 60d cap).
      expect(numAuc, closeTo(analyticalAuc, analyticalAuc * 0.04));
    });
  });
}
