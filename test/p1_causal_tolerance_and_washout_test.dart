import 'dart:math' as math;

import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

DrugRecord _alprazolam() => DrugRecord.fromRawJson({
  'drug_id': 'journal_alprazolam',
  'name': 'Alprazolam',
  'zh_name': '阿普唑仑',
  'category': 'Benzodiazepine',
  'ddi_class': 'benzodiazepine',
  'model_type': 'one_compartment',
  'group_id': 'alprazolam',
  'dose_unit': 'mg',
  'display_unit': 'ng/mL',
  'molecular_weight': 308.76,
  'routes': [
    {'route': 'oral', 'unit': 'mg'},
  ],
  'parameters': {
    'half_life': 11.0,
    'ka': 1.5,
    'volume_of_distribution': 1.0,
    'bioavailability': 0.9,
  },
  'dosage_tiers': {
    'unit': 'mg',
    'light': 0.25,
    'common': 1.0,
    'strong': 2.0,
    'danger': 4.0,
  },
});

DrugRecord _diazepam() => DrugRecord.fromRawJson({
  'drug_id': 'journal_diazepam',
  'name': 'Diazepam',
  'zh_name': '地西泮',
  'category': 'Benzodiazepine',
  'ddi_class': 'benzodiazepine',
  'model_type': 'one_compartment',
  'group_id': 'diazepam',
  'dose_unit': 'mg',
  'display_unit': 'ng/mL',
  'molecular_weight': 284.74,
  'routes': [
    {'route': 'oral', 'unit': 'mg'},
  ],
  'parameters': {
    'half_life': 48.0,
    'ka': 1.2,
    'volume_of_distribution': 1.1,
    'bioavailability': 0.95,
  },
  'dosage_tiers': {
    'unit': 'mg',
    'light': 2.5,
    'common': 10.0,
    'strong': 20.0,
    'danger': 40.0,
  },
});

DrugRecord _alcohol() => DrugRecord.fromRawJson({
  'drug_id': 'journal_alcohol',
  'name': 'Alcohol',
  'zh_name': '酒精',
  'category': 'Depressant',
  'ddi_class': 'alcohol',
  'model_type': 'widmark_bac',
  'group_id': 'alcohol',
  'dose_unit': 'mg',
  'display_unit': 'mg/dL',
  'molecular_weight': 46.07,
  'routes': [
    {'route': 'oral', 'unit': 'mg'},
  ],
  'parameters': {
    'widmark_r': 0.615,
    'ka': 2.5,
    'widmark_vmax_mg_dl_h': 15.0,
    'widmark_km_mg_dl': 5.0,
    'bioavailability': 1.0,
  },
  'dosage_tiers': {
    'unit': 'g',
    'light': 10.0,
    'common': 30.0,
    'strong': 60.0,
    'danger': 120.0,
  },
});

void main() {
  group('P1 #7: Causal tolerance pool, forward washout ETA & GABA_A coupling', () {
    final alp = _alprazolam();
    final diaz = _diazepam();
    final alc = _alcohol();
    final drugs = {
      alp.drugId: alp,
      diaz.drugId: diaz,
      alc.drugId: alc,
    };

    test('future dose of a long-acting peer never retroactively alters past tolerance', () {
      const t0 = 10000.0;
      const pastDoses = [
        DoseRecord(
          doseId: 'a1',
          drugId: 'journal_alprazolam',
          doseAmount: 2.0,
          timestamp: t0,
          route: 'oral',
        ),
        DoseRecord(
          doseId: 'a2',
          drugId: 'journal_alprazolam',
          doseAmount: 2.0,
          timestamp: t0 + 12.0,
          route: 'oral',
        ),
      ];
      final withFutureDiazepam = [
        ...pastDoses,
        // Heavy future dose of Diazepam (different profile.halfDays = 10.5 vs 5.5)
        const DoseRecord(
          doseId: 'd-future-1',
          drugId: 'journal_diazepam',
          doseAmount: 30.0,
          timestamp: t0 + 120.0,
          route: 'oral',
        ),
        const DoseRecord(
          doseId: 'd-future-2',
          drugId: 'journal_diazepam',
          doseAmount: 30.0,
          timestamp: t0 + 144.0,
          route: 'oral',
        ),
      ];

      final pkPast = simulatePk(doses: pastDoses, drugsById: drugs, weightKg: 70);
      final pkFuture = simulatePk(
        doses: withFutureDiazepam,
        drugsById: drugs,
        weightKg: 70,
      );

      final statesPast = computeToleranceStates(
        doses: pastDoses,
        resolveDrug: (id) => drugs[id],
        referenceTimeH: t0 + 48.0,
        pkResults: pkPast,
        weightKg: 70,
      );
      final statesFuture = computeToleranceStates(
        doses: withFutureDiazepam,
        resolveDrug: (id) => drugs[id],
        referenceTimeH: t0 + 48.0,
        pkResults: pkFuture,
        weightKg: 70,
      );

      final alpPast = statesPast.firstWhere((s) => s.drugId == alp.drugId);
      final alpFuture = statesFuture.firstWhere((s) => s.drugId == alp.drugId);

      // Pool kRec must be identical (causal fixed pool turnover, not ownExposure weighted).
      expect(alpFuture.effectiveKRec, closeTo(alpPast.effectiveKRec!, 1e-12));

      // Past tolerance trajectory at t <= t0 + 100h must match without retroactive drift.
      for (final probeH in [t0 + 6.0, t0 + 24.0, t0 + 48.0, t0 + 96.0]) {
        expect(
          alpFuture.interpolateReceptorR(probeH),
          closeTo(alpPast.interpolateReceptorR(probeH), 1e-3),
          reason: 'R($probeH) changed retroactively after adding future diazepam',
        );
      }
    });

    test('scans forward-integrated tVals for washout ETA instead of ignoring residual PK', () {
      const t0 = 20000.0;
      // Stacked Diazepam (t1/2 = 48h) so large residual plasma concentration
      // persists for days after referenceTimeH = t0 + 26h.
      const doses = [
        DoseRecord(
          doseId: 'd1',
          drugId: 'journal_diazepam',
          doseAmount: 30.0,
          timestamp: t0,
          route: 'oral',
        ),
        DoseRecord(
          doseId: 'd2',
          drugId: 'journal_diazepam',
          doseAmount: 30.0,
          timestamp: t0 + 24.0,
          route: 'oral',
        ),
      ];
      final pk = simulatePk(doses: doses, drugsById: drugs, weightKg: 70);
      const refH = t0 + 26.0;
      final state = computeToleranceStates(
        doses: doses,
        resolveDrug: (id) => drugs[id],
        referenceTimeH: refH,
        pkResults: pk,
        weightKg: 70,
      ).first;

      expect(state.currentTolerance, greaterThan(0.05));
      expect(state.estimatedZeroTimeH, isNotNull);

      final effKRec = state.effectiveKRec!;
      final naiveZero = refH + math.log(state.currentTolerance / 0.02) / effKRec;

      // Forward-scanned washout ETA must be meaningfully later than naive S=0
      // exponential decay because active diazepam continues driving tolerance.
      expect(state.estimatedZeroTimeH!, greaterThan(naiveZero + 24.0));
      // And interpolating the actual integrated curve at estZero lands right at ~0.02.
      expect(
        state.interpolateTolerance(state.estimatedZeroTimeH!),
        closeTo(0.02, 0.005),
      );
      if (state.estimatedHalfTimeH != null) {
        final naiveHalf = refH + math.ln2 / effKRec;
        expect(state.estimatedHalfTimeH!, greaterThan(naiveHalf + 24.0));
        expect(
          state.interpolateTolerance(state.estimatedHalfTimeH!),
          closeTo(state.currentTolerance * 0.5, 0.005),
        );
      }
    });

    test('couples alcohol and benzodiazepines with partial bidirectional GABA_A cross-tolerance', () {
      const t0 = 30000.0;
      const alpOnlyDoses = [
        DoseRecord(
          doseId: 'a1',
          drugId: 'journal_alprazolam',
          doseAmount: 1.5,
          timestamp: t0 + 24.0,
          route: 'oral',
        ),
      ];
      const alcOnlyDoses = [
        DoseRecord(
          doseId: 'e1',
          drugId: 'journal_alcohol',
          doseAmount: 60000.0, // 60g ethanol
          timestamp: t0,
          route: 'oral',
        ),
      ];
      const combinedDoses = [...alcOnlyDoses, ...alpOnlyDoses];

      final pkAlp = simulatePk(doses: alpOnlyDoses, drugsById: drugs, weightKg: 70);
      final pkAlc = simulatePk(doses: alcOnlyDoses, drugsById: drugs, weightKg: 70);
      final pkComb = simulatePk(doses: combinedDoses, drugsById: drugs, weightKg: 70);

      const refH = t0 + 28.0;
      final alpOnlyState = computeToleranceStates(
        doses: alpOnlyDoses,
        resolveDrug: (id) => drugs[id],
        referenceTimeH: refH,
        pkResults: pkAlp,
        weightKg: 70,
      ).first;
      final alcOnlyState = computeToleranceStates(
        doses: alcOnlyDoses,
        resolveDrug: (id) => drugs[id],
        referenceTimeH: refH,
        pkResults: pkAlc,
        weightKg: 70,
      ).first;
      final combStates = computeToleranceStates(
        doses: combinedDoses,
        resolveDrug: (id) => drugs[id],
        referenceTimeH: refH,
        pkResults: pkComb,
        weightKg: 70,
      );

      final alpComb = combStates.firstWhere((s) => s.drugId == alp.drugId);
      final alcComb = combStates.firstWhere((s) => s.drugId == alc.drugId);

      // Bidirectional partial cross-tolerance raises both pools above solo baselines.
      expect(alpComb.currentTolerance, greaterThan(alpOnlyState.currentTolerance));
      expect(alcComb.currentTolerance, greaterThan(alcOnlyState.currentTolerance));
      // Cross-tolerant peer labels surface both ways.
      expect(alpComb.crossTolerantDrugNames, contains('酒精'));
      expect(alcComb.crossTolerantDrugNames, contains('阿普唑仑'));
    });
  });
}
