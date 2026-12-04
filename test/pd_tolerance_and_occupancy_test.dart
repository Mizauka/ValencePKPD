import 'dart:math' as math;

import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

void main() {
  group('Tolerance ODE & Cross-Tolerance Pooling', () {
    final hrt = DrugRecord.fromRawJson({
      'drug_id': 'hrt_ev',
      'name': 'Estradiol Valerate',
      'source': 'hrt',
      'model_type': 'one_compartment',
      'dose_unit': 'mg',
      'routes': [
        {'route': 'injection', 'unit': 'mg'},
      ],
      'parameters': {'ka': 0.05, 'half_life': 70.0, 'volume_of_distribution': 1.2, 'bioavailability': 1.0},
    });
    final dxm = DrugRecord.fromRawJson({
      'drug_id': 'journal_dxm',
      'name': 'DXM',
      'zh_name': '右美沙芬',
      'category': 'Dissociative',
      'ddi_class': 'dxm',
      'model_type': 'one_compartment',
      'dose_unit': 'mg',
      'routes': [
        {'route': 'oral', 'unit': 'mg'},
      ],
      'parameters': {'ka': 1.0, 'half_life': 6.0, 'volume_of_distribution': 5.0, 'bioavailability': 0.9},
    });
    final ket = DrugRecord.fromRawJson({
      'drug_id': 'journal_ketamine',
      'name': 'Ketamine',
      'zh_name': '氯胺酮',
      'category': 'Dissociative',
      'ddi_class': 'dissociative',
      'model_type': 'one_compartment',
      'dose_unit': 'mg',
      'routes': [
        {'route': 'insufflated', 'unit': 'mg'},
      ],
      'parameters': {'ka': 1.5, 'half_life': 3.0, 'volume_of_distribution': 3.0, 'bioavailability': 0.5},
    });

    final drugs = {hrt.drugId: hrt, dxm.drugId: dxm, ket.drugId: ket};

    test('excludes HRT, accumulates downregulation on stacked doses, recovers exponentially, and pools cross-tolerance', () {
      expect(isToleranceTrackedDrug(hrt), isFalse);
      expect(isToleranceTrackedDrug(dxm), isTrue);

      const t0 = 10000.0;
      const single = [
        DoseRecord(doseId: '1', drugId: 'hrt_ev', doseAmount: 4.0, timestamp: t0, route: 'injection'),
        DoseRecord(doseId: '2', drugId: 'journal_dxm', doseAmount: 150.0, timestamp: t0, route: 'oral'),
      ];
      const stacked = [
        ...single,
        DoseRecord(doseId: '3', drugId: 'journal_dxm', doseAmount: 150.0, timestamp: t0 + 24.0, route: 'oral'),
        DoseRecord(doseId: '4', drugId: 'journal_dxm', doseAmount: 150.0, timestamp: t0 + 48.0, route: 'oral'),
      ];

      final singleStates = computeToleranceStates(
        doses: single,
        resolveDrug: (id) => drugs[id],
        referenceTimeH: t0 + 12.0,
      );
      expect(singleStates.length, 1);
      final singleTol = singleStates.first.currentTolerance;
      expect(singleTol, greaterThan(0.01));
      expect(singleTol, lessThan(0.95));

      final stackedStates = computeToleranceStates(
        doses: stacked,
        resolveDrug: (id) => drugs[id],
        referenceTimeH: t0 + 54.0,
      );
      expect(stackedStates.first.currentTolerance, greaterThan(singleTol));

      // Long washout recovers receptor sensitivity R(t) toward 1.0
      final recovered = computeToleranceStates(
        doses: stacked,
        resolveDrug: (id) => drugs[id],
        referenceTimeH: t0 + 48.0 + 24.0 * 30.0,
      );
      expect(recovered.first.currentReceptorR, greaterThan(0.95));

      // Cross-tolerance: DXM + Ketamine share NMDA dissociative pool
      const cross = [
        DoseRecord(doseId: 'c1', drugId: 'journal_dxm', doseAmount: 200.0, timestamp: t0, route: 'oral'),
        DoseRecord(doseId: 'c2', drugId: 'journal_ketamine', doseAmount: 80.0, timestamp: t0 + 24.0, route: 'insufflated'),
      ];
      final crossStates = computeToleranceStates(
        doses: cross,
        resolveDrug: (id) => drugs[id],
        referenceTimeH: t0 + 28.0,
      );
      final ketOnly = computeToleranceStates(
        doses: const [
          DoseRecord(doseId: 'c2', drugId: 'journal_ketamine', doseAmount: 80.0, timestamp: t0 + 24.0, route: 'insufflated'),
        ],
        resolveDrug: (id) => drugs[id],
        referenceTimeH: t0 + 28.0,
      );
      final ketWithDxm = crossStates.firstWhere((s) => s.drugId == 'journal_ketamine');
      expect(
        ketWithDxm.currentTolerance,
        greaterThan(ketOnly.first.currentTolerance),
      );
    });
  });

  group('3-Mode PD: Steady-State Occupancy vs Acute Curves & Dosage Tiers', () {
    test('separates SSRI/SNRI occupancy (with secondary NET) and Carbamazepine occupancy from acute BZD', () {
      final venlafaxine = DrugRecord.fromRawJson({
        'drug_id': 'journal_venlafaxine',
        'name': 'Venlafaxine',
        'category': 'Antidepressant',
        'ddi_class': 'snri',
        'pd_mode': 'occupancy',
        'model_type': 'one_compartment',
        'group_id': 'venlafaxine',
        'dose_unit': 'mg',
        'display_unit': 'ng/mL',
        'molecular_weight': 277.4,
        'routes': [
          {'route': 'oral', 'unit': 'mg'},
        ],
        'parameters': {
          'half_life': 11.0,
          'ka': 0.6,
          'volume_of_distribution': 6.0,
          'bioavailability': 0.45,
        },
      });
      final carb = DrugRecord.fromRawJson({
        'drug_id': 'journal_carbamazepin',
        'name': 'Carbamazepine',
        'category': 'Mood Stabilizer',
        'model_type': 'one_compartment',
        'group_id': 'carbamazepine',
        'dose_unit': 'mg',
        'display_unit': 'mg/L',
        'molecular_weight': 236.27,
        'routes': [
          {'route': 'oral', 'unit': 'mg'},
        ],
        'parameters': {
          'half_life': 16.0,
          'ka': 0.5,
          'volume_of_distribution': 1.2,
          'bioavailability': 0.85,
        },
      });

      expect(resolvePdMode(venlafaxine), PdMode.occupancy);
      expect(resolvePdMode(carb), PdMode.occupancy);

      const baseT = 500000.0;
      final doses = [
        for (var day = 0; day < 7; day++)
          DoseRecord(
            doseId: 'v-$day',
            drugId: 'journal_venlafaxine',
            doseAmount: 225.0,
            timestamp: baseT + day * 24.0,
            route: 'oral',
          ),
      ];
      final byId = {'journal_venlafaxine': venlafaxine};
      final pk = simulatePk(doses: doses, drugsById: byId, weightKg: 60);
      final eff = simulateEffectSeries(
        doses,
        (id) => byId[id],
        pkResults: pk,
        weightKg: 60,
      );
      expect(eff.length, 1);
      final s = eff.first;
      expect(s.pdMode, PdMode.occupancy);
      expect(s.secondaryOccupancy, isNotEmpty);
      expect(s.secondaryOccupancy.reduce(math.max), greaterThan(0.2));
      expect(
        evaluateMaintenanceEffectZone(0.78, low: 0.70, high: 0.85),
        TherapeuticZoneStatus.inRange,
      );
      expect(
        evaluateMaintenanceEffectZone(0.40, low: 0.70, high: 0.85),
        TherapeuticZoneStatus.below,
      );
      expect(
        evaluateMaintenanceEffectZone(0.92, low: 0.70, high: 0.85),
        TherapeuticZoneStatus.above,
      );
    });

    test('evaluates cubic Bezier subjective effect curve, phases, and 4-tier dosage dots', () {
      final lsd = DrugRecord.fromRawJson({
        'drug_id': 'journal_lsd',
        'name': 'LSD',
        'category': 'Psychedelic',
        'ddi_class': 'psychedelic',
        'model_type': 'one_compartment',
        'group_id': 'LSD',
        'dose_unit': 'µg',
        'display_unit': 'ng/mL',
        'molecular_weight': 323.43,
        'routes': [
          {'route': 'sublingual', 'unit': 'µg'},
        ],
        'parameters': {
          'half_life': 3.6,
          'ka': 1.4,
          'volume_of_distribution': 0.5,
          'bioavailability': 0.71,
        },
        'duration_phases': {
          'sublingual': {
            'onset_h': 0.75,
            'comeup_h': 1.5,
            'peak_h': 4.5,
            'offset_h': 4.0,
            'after_h': 6.0,
            'total_h': 10.75,
          },
        },
      });
      final course = resolveEffectCourse(
        lsd,
        const DoseRecord(
          doseId: 'lsd-1',
          drugId: 'journal_lsd',
          doseAmount: 0.1,
          timestamp: 1000,
          route: 'sublingual',
        ),
      );

      expect(course.hasExactDuration, isTrue);
      expect(evalEffectCourseAt(-0.1, course), 0);
      expect(evalEffectCourseAt(course.firstEffectsH, course), closeTo(0.01, 1e-4));
      expect(evalEffectCourseAt(course.peakStartH, course), closeTo(course.ceiling, 1e-4));
      expect(evalEffectCourseAt(course.peakEndH, course), closeTo(course.ceiling, 1e-4));
      expect(evalEffectCourseAt(course.overH + 0.01, course), 0);
      expect(getEffectPhase(-0.1, course), EffectPhase.upcoming);
      expect(getEffectPhase((course.peakStartH + course.peakEndH) / 2, course), EffectPhase.peak);
      expect(getEffectPhase(course.overH + 1, course), EffectPhase.after);
      expect(course.afterEndH, isNotNull);
      expect(getEffectPhase(course.afterEndH! + 1, course), EffectPhase.over);

      final tiers = getDosageTiers(lsd, 'sublingual')!;
      expect(evaluateDoseSeverity(tiers.light, tiers).dots, 1);
      expect(evaluateDoseSeverity(tiers.common, tiers).dots, 2);
      expect(evaluateDoseSeverity(tiers.strong, tiers).dots, 3);
      expect(evaluateDoseSeverity(tiers.danger, tiers).dots, 4);
      expect(evaluateDoseSeverity(tiers.danger * 2, tiers).dots, 8);
    });
  });
}
