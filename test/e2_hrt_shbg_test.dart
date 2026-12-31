import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

DrugRecord _makeOralSublingualE2() => DrugRecord.fromRawJson({
  'drug_id': 'hrt_e2',
  'name': 'Estradiol',
  'zh_name': '雌二醇',
  'category': 'Endocrine',
  'model_type': 'one_compartment',
  'group_id': 'E2',
  'dose_unit': 'mg',
  'display_unit': 'pg/mL',
  'molecular_weight': 272.38,
  'depot_model': false,
  'allometric_weight': true,
  'routes': [
    {'route': 'oral', 'unit': 'mg'},
    {'route': 'sublingual', 'unit': 'mg'},
    {'route': 'gel', 'unit': 'mg'},
  ],
  'parameters': {
    'half_life': 1.6906,
    'volume_of_distribution': 2.0,
    'ka': 0.32,
    'bioavailability': 0.03,
    'k_clear': 0.41,
    'oral_ka': 0.32,
    'oral_k2': 0.048269,
    'oral_ke': 0.41,
    'oral_bioavailability': 0.03,
  },
  'route_params': {
    'sublingual': {
      'sublingual_dual': 1,
      'sl_ka': 1.8,
      'sl_k_elim': 1.2,
      'hydrolysis_k2': 0,
      'sl_theta_quick': 0.01,
      'sl_theta_casual': 0.04,
      'sl_theta_standard': 0.11,
      'sl_theta_strict': 0.18,
      'oral_ka': 0.32,
      'oral_k2': 0.048269,
      'oral_bioavailability': 0.03,
      'k_clear': 0.41,
    },
    'gel': {
      'ka': 0.0193,
      'k_clear': 0.41,
      'bioavailability': 0.05,
      'gel_arm': 0.05,
      'gel_thigh': 0.05,
      'gel_scrotal': 0.25,
    },
  },
});

DrugRecord _makeInjectionEv() => DrugRecord.fromRawJson({
  'drug_id': 'hrt_ev',
  'name': 'Estradiol Valerate',
  'zh_name': '戊酸雌二醇',
  'category': 'Endocrine',
  'model_type': 'multi_compartment',
  'group_id': 'E2',
  'dose_unit': 'mg',
  'display_unit': 'pg/mL',
  'molecular_weight': 356.5,
  'depot_model': true,
  'allometric_weight': true,
  'routes': [
    {'route': 'injection', 'unit': 'mg'},
  ],
  'parameters': {
    'half_life': -1,
    'volume_of_distribution': 2.0,
    'equivalence_factor': 0.764,
    'frac_fast': 0.85,
    'k1_fast': 0.021,
    'k1_slow': 0.008,
    'hydrolysis_k2': 0.07,
    'formation_frac': 0.08,
    'depot_clearance': 0.041,
  },
});

void main() {
  group('Vermeulen / Södergård Free & Bioavailable E2 Equilibrium', () {
    test('matches exact mass-action conservation and clinical reference range', () {
      // Standard clinical scenario: E2 = 150 pg/mL, SHBG = 60 nmol/L, Alb = 43 g/L
      final res = solveVermeulenFreeHormones(
        totalE2PgMl: 150.0,
        shbgNmolL: 60.0,
        albuminGL: 43.0,
      );

      // Clinical Free E2 is ~2.1%, Bioavailable E2 ~60%
      expect(res.freeE2Percent, closeTo(2.13, 0.08));
      expect(res.freeE2PgMl, closeTo(3.19, 0.15));
      expect(res.bioavailableE2Percent, closeTo(60.1, 1.5));

      // Verify exact mass-action conservation residual < 1e-10
      final e2Tot = 150.0 / kEstradiolMwGPerMol;
      final e2Free = res.freeE2PgMl / kEstradiolMwGPerMol;
      final nE2 = 1.0 + kVermeulenKaAlbE2PerMol * (43.0 / kAlbuminMwGPerMol);
      const ksE2 = kVermeulenKsE2PerMol * 1e-9;
      final reconstructed = e2Free * (nE2 + (ksE2 * 60.0) / (1.0 + ksE2 * e2Free));
      expect((reconstructed - e2Tot).abs() / e2Tot, lessThan(1e-10));
    });

    test('elevated SHBG suppresses free & bioavailable E2 fractions', () {
      final lowShbg = solveVermeulenFreeHormones(
        totalE2PgMl: 200.0,
        shbgNmolL: 40.0,
      );
      final highShbg = solveVermeulenFreeHormones(
        totalE2PgMl: 200.0,
        shbgNmolL: 160.0,
      );

      expect(highShbg.freeE2Percent, lessThan(lowShbg.freeE2Percent * 0.6));
      expect(
        highShbg.bioavailableE2Percent,
        lessThan(lowShbg.bioavailableE2Percent * 0.6),
      );
      expect(highShbg.freeE2PgMl, lessThan(lowShbg.freeE2PgMl));
    });

    test('coupled E2 + T competitive SHBG solver satisfies both mass balances', () {
      final res = solveVermeulenFreeHormones(
        totalE2PgMl: 180.0,
        totalTNgdL: 450.0,
        shbgNmolL: 50.0,
        albuminGL: 43.0,
      );

      expect(res.freeE2Percent, inInclusiveRange(1.5, 3.5));
      expect(res.freeTPercent, inInclusiveRange(1.0, 3.0));

      // Verify simultaneous mass-action residual for E2, T, and SHBG
      final e2Tot = 180.0 / kEstradiolMwGPerMol;
      final tTot = 450.0 * 10.0 / kTestosteroneMwGPerMol;
      final e2Free = res.freeE2PgMl / kEstradiolMwGPerMol;
      final tFree = res.freeTNgdL * 10.0 / kTestosteroneMwGPerMol;
      final nE2 = 1.0 + kVermeulenKaAlbE2PerMol * (43.0 / kAlbuminMwGPerMol);
      final nT = 1.0 + kVermeulenKaAlbTPerMol * (43.0 / kAlbuminMwGPerMol);
      const ksE2 = kVermeulenKsE2PerMol * 1e-9;
      const ksT = kVermeulenKsTPerMol * 1e-9;
      final sFree = 50.0 / (1.0 + ksE2 * e2Free + ksT * tFree);

      final e2Check = e2Free * (nE2 + ksE2 * sFree);
      final tCheck = tFree * (nT + ksT * sFree);
      expect((e2Check - e2Tot).abs() / e2Tot, lessThan(1e-10));
      expect((tCheck - tTot).abs() / tTot, lessThan(1e-10));
    });
  });

  group('Dynamic E2 HRT SHBG Prediction', () {
    test(
      'oral E2 drives substantially higher SHBG than parenteral injection E2 with 7-day turnover lag',
      () {
        final e2 = _makeOralSublingualE2();
        final ev = _makeInjectionEv();
        final drugs = {e2.drugId: e2, ev.drugId: ev};

        // 28 days of 4 mg/day oral E2 (2 mg BID)
        final oralDoses = [
          for (var day = 0; day < 28; day++) ...[
            DoseRecord(
              doseId: 'o_${day}_am',
              drugId: 'hrt_e2',
              doseAmount: 2.0,
              timestamp: 1000.0 + day * 24.0,
              route: 'oral',
            ),
            DoseRecord(
              doseId: 'o_${day}_pm',
              drugId: 'hrt_e2',
              doseAmount: 2.0,
              timestamp: 1000.0 + day * 24.0 + 12.0,
              route: 'oral',
            ),
          ],
        ];

        // 28 days of parenteral EV injection 5 mg q5d
        final injDoses = [
          for (var day = 0; day < 28; day += 5)
            DoseRecord(
              doseId: 'i_$day',
              drugId: 'hrt_ev',
              doseAmount: 5.0,
              timestamp: 1000.0 + day * 24.0,
              route: 'injection',
            ),
        ];

        const phys = UserPhysiology(weightKg: 60.0, heightCm: 168.0);
        final nowH = 1000.0 + 27 * 24.0 + 6.0;

        final oralSim = simulatePk(
          doses: oralDoses,
          drugsById: drugs,
          physiology: phys,
        ).first;
        final injSim = simulatePk(
          doses: injDoses,
          drugsById: drugs,
          physiology: phys,
        ).first;

        final oralPred = predictE2HrtShbg(
          doses: oralDoses,
          drugsById: drugs,
          e2Simulation: oralSim,
          physiology: phys,
          nowH: nowH,
        );
        final injPred = predictE2HrtShbg(
          doses: injDoses,
          drugsById: drugs,
          e2Simulation: injSim,
          physiology: phys,
          nowH: nowH,
        );

        expect(oralPred, isNotNull);
        expect(injPred, isNotNull);

        // Oral first-pass fraction = 1.0 vs parenteral = 0.0
        expect(oralPred!.oralFirstPassFraction, closeTo(1.0, 1e-6));
        expect(injPred!.oralFirstPassFraction, closeTo(0.0, 1e-6));

        // Oral E2 produces higher SHBG (typically 120-210 nmol/L) than parenteral (~60-125 nmol/L)
        expect(oralPred.currentShbgNmolL, greaterThan(115.0));
        expect(oralPred.currentShbgNmolL, greaterThan(injPred.currentShbgNmolL + 25.0));
        expect(
          oralPred.currentFreeE2Percent,
          lessThan(injPred.currentFreeE2Percent),
        );

        // Turnover lag: SHBG on day 1 is much lower than day 27
        final day1Shbg = oralPred.interpolateAt(1000.0 + 24.0).shbgNmolL;
        expect(day1Shbg, lessThan(oralPred.currentShbgNmolL * 0.65));
      },
    );

    test('higher BMI suppresses baseline & predicted SHBG during E2 HRT', () {
      final e2 = _makeOralSublingualE2();
      final drugs = {e2.drugId: e2};
      final doses = [
        for (var day = 0; day < 21; day++)
          DoseRecord(
            doseId: 'g_$day',
            drugId: 'hrt_e2',
            doseAmount: 3.0,
            timestamp: 1000.0 + day * 24.0,
            route: 'gel',
          ),
      ];
      final nowH = 1000.0 + 20 * 24.0 + 12.0;

      const lowBmi = UserPhysiology(weightKg: 55.0, heightCm: 170.0); // BMI 19.0
      const highBmi = UserPhysiology(weightKg: 95.0, heightCm: 170.0); // BMI 32.9

      final simLow = simulatePk(doses: doses, drugsById: drugs, physiology: lowBmi).first;
      final simHigh = simulatePk(doses: doses, drugsById: drugs, physiology: highBmi).first;

      final predLow = predictE2HrtShbg(
        doses: doses,
        drugsById: drugs,
        e2Simulation: simLow,
        physiology: lowBmi,
        nowH: nowH,
      )!;
      final predHigh = predictE2HrtShbg(
        doses: doses,
        drugsById: drugs,
        e2Simulation: simHigh,
        physiology: highBmi,
        nowH: nowH,
      )!;

      expect(predHigh.adiposityShbgFactor, lessThan(predLow.adiposityShbgFactor));
      expect(predHigh.baselineShbgNmolL, lessThan(predLow.baselineShbgNmolL));
      expect(predHigh.currentShbgNmolL, lessThan(predLow.currentShbgNmolL));
    });

    test('SHBG lab measurement anchors prediction and propagates into ValenceEngine & snapshot', () {
      final engine = ValenceEngine();
      engine.registerDrugRecord(_makeOralSublingualE2());
      engine.setPhysiology(
        const UserPhysiology(weightKg: 62.0, heightCm: 168.0),
      );
      for (var day = 0; day < 21; day++) {
        engine.addDose(
          DoseRecord(
            doseId: 'd_$day',
            drugId: 'hrt_e2',
            doseAmount: 4.0,
            timestamp: 2000.0 + day * 24.0,
            route: 'oral',
          ),
        );
      }

      final nowH = 2000.0 + 20 * 24.0 + 6.0;
      final unanchored = engine.predictE2Shbg(nowH: nowH)!;
      expect(unanchored.isLabAnchored, isFalse);

      // User logs an actual blood test showing SHBG = 92 nmol/L
      engine.addLabResult(
        LabResult(
          id: 'lab-shbg-1',
          timeH: 2000.0 + 19 * 24.0,
          concValue: 92.0,
          unit: 'nmol/L',
          groupId: 'SHBG',
        ),
      );
      final anchored = engine.predictE2Shbg(nowH: nowH)!;
      expect(anchored.isLabAnchored, isTrue);
      expect(anchored.labAnchorCount, 1);
      // Anchored prediction moves meaningfully toward measured 92 nmol/L
      expect(
        (anchored.currentShbgNmolL - 92.0).abs(),
        lessThan((unanchored.currentShbgNmolL - 92.0).abs()),
      );

      final snap = buildPharmacologicalSnapshotAt(
        epochH: nowH,
        pkResults: engine.runSimulation(),
        calibrationBands: const {},
        effectSeries: const [],
        toleranceStates: const [],
        allDoses: engine.getAllDoses(),
        resolveDrug: engine.getDrug,
        physiology: engine.getPhysiology(),
        e2ShbgPrediction: anchored,
      );
      expect(snap.e2Shbg, isNotNull);
      expect(snap.e2Shbg!.shbgNmolL, closeTo(anchored.currentShbgNmolL, 1e-6));
      expect(snap.e2Shbg!.isLabAnchored, isTrue);
    });

    test(
      'explicit bodyFatPercent overrides BMI in computeAdiposityShbgFactor and custom baseline clears adiposityShbgFactor',
      () {
        // High BMI (27.8) muscular user with low explicit body fat (12%)
        const muscular = UserPhysiology(
          weightKg: 85.0,
          heightCm: 175.0,
          bodyFatPercent: 12.0,
        );
        const bmiOnlySameWtHt = UserPhysiology(
          weightKg: 85.0,
          heightCm: 175.0,
        );
        expect(computeAdiposityShbgFactor(bmiOnlySameWtHt), lessThan(0.90));
        expect(computeAdiposityShbgFactor(muscular), greaterThan(1.20));

        // When baselineShbgNmolL is explicitly set, returned adiposityShbgFactor == 1.0
        final e2 = _makeOralSublingualE2();
        final drugs = {e2.drugId: e2};
        final doses = [
          for (var day = 0; day < 7; day++)
            DoseRecord(
              doseId: 'cb_$day',
              drugId: 'hrt_e2',
              doseAmount: 4.0,
              timestamp: 1000.0 + day * 24.0,
              route: 'oral',
            ),
        ];
        final physCustom = muscular.copyWith(baselineShbgNmolL: 50.0);
        final sim = simulatePk(
          doses: doses,
          drugsById: drugs,
          physiology: physCustom,
        ).first;
        final pred = predictE2HrtShbg(
          doses: doses,
          drugsById: drugs,
          e2Simulation: sim,
          physiology: physCustom,
          nowH: 1000.0 + 6 * 24.0 + 6.0,
        )!;
        expect(pred.baselineShbgNmolL, closeTo(50.0, 1e-6));
        expect(pred.adiposityShbgFactor, closeTo(1.0, 1e-9));
      },
    );

    test(
      'Bateman portal pool is strictly causal, preserves slow-ka oral EV past 48h, and excludes pre-dose pad from steady-state',
      () {
        final oralEv = DrugRecord.fromRawJson({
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
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {
            'half_life': -1,
            'volume_of_distribution': 2.0,
            'equivalence_factor': 0.764,
            'oral_ka': 0.05,
            'oral_k2': 0.0,
            'oral_ke': 0.41,
            'oral_bioavailability': 0.03,
          },
        });
        final drugs = {oralEv.drugId: oralEv};
        final doses = [
          const DoseRecord(
            doseId: 'ev_0',
            drugId: 'hrt_ev',
            doseAmount: 4.0,
            timestamp: 1000.0,
            route: 'oral',
          ),
          const DoseRecord(
            doseId: 'ev_1',
            drugId: 'hrt_ev',
            doseAmount: 4.0,
            timestamp: 1024.0,
            route: 'oral',
          ),
        ];
        final sim = simulatePk(
          doses: doses,
          drugsById: drugs,
          weightKg: 60.0,
        ).first;
        final pred = predictE2HrtShbg(
          doses: doses,
          drugsById: drugs,
          e2Simulation: sim,
          nowH: 1048.0,
        )!;

        // Strictly causal: no pre-dose SHBG jump at or before first dose
        expect(
          pred.interpolateAt(999.0).shbgNmolL,
          closeTo(pred.baselineShbgNmolL, 1e-6),
        );
        expect(
          pred.interpolateAt(1000.0).shbgNmolL,
          closeTo(pred.baselineShbgNmolL, 1e-6),
        );

        // New-starter steady-state SHBG (after 48h of 4 mg/d oral EV) is not
        // diluted by the 24h pre-dose simulation pad
        expect(pred.steadyStateShbgNmolL, greaterThan(110.0));
      },
    );

    test(
      'CPA modulation is strictly causal, future doses do not leak, and out-of-window SHBG labs are ignored',
      () {
        final e2 = _makeOralSublingualE2();
        final ev = _makeInjectionEv();
        final cpa = DrugRecord.fromRawJson({
          'drug_id': 'hrt_cpa',
          'name': 'Cyproterone Acetate',
          'category': 'Endocrine',
          'model_type': 'bi_exponential',
          'group_id': 'CPA',
          'dose_unit': 'mg',
          'display_unit': 'ng/mL',
          'molecular_weight': 416.94,
          'depot_model': false,
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {
            'half_life': 43.9,
            'volume_of_distribution': 14.0,
            'ka': 0.5,
            'bioavailability': 0.88,
            'alpha': 0.25,
            'beta': 0.015789,
            'w_fast': 5.2786,
            'w_slow': 0.719235,
          },
        });
        final drugs = {e2.drugId: e2, ev.drugId: ev, cpa.drugId: cpa};

        final baseDoses = [
          for (var day = 0; day < 28; day++)
            DoseRecord(
              doseId: 'e2_$day',
              drugId: 'hrt_e2',
              doseAmount: 4.0,
              timestamp: 1000.0 + day * 24.0,
              route: 'oral',
            ),
        ];
        final nowH = 1000.0 + 27 * 24.0 + 6.0;
        final e2Sim = simulatePk(
          doses: baseDoses,
          drugsById: drugs,
          weightKg: 60.0,
        ).first;

        final withoutCpa = predictE2HrtShbg(
          doses: baseDoses,
          drugsById: drugs,
          e2Simulation: e2Sim,
          nowH: nowH,
        )!;

        // Adding CPA starting at day 20 must NOT retroactively alter day 10 SHBG,
        // and a future CPA dose at nowH + 12h must NOT alter currentShbgNmolL.
        final withLateCpa = [
          ...baseDoses,
          for (var day = 20; day < 28; day++)
            DoseRecord(
              doseId: 'cpa_$day',
              drugId: 'hrt_cpa',
              doseAmount: 12.5,
              timestamp: 1000.0 + day * 24.0,
              route: 'oral',
            ),
        ];
        final predLateCpa = predictE2HrtShbg(
          doses: withLateCpa,
          drugsById: drugs,
          e2Simulation: e2Sim,
          nowH: nowH,
        )!;
        final day10 = 1000.0 + 10 * 24.0;
        expect(
          predLateCpa.interpolateAt(day10).shbgNmolL,
          closeTo(withoutCpa.interpolateAt(day10).shbgNmolL, 1e-6),
        );
        expect(predLateCpa.currentShbgNmolL, lessThan(withoutCpa.currentShbgNmolL));

        final withFutureCpa = [
          ...baseDoses,
          DoseRecord(
            doseId: 'cpa_future',
            drugId: 'hrt_cpa',
            doseAmount: 12.5,
            timestamp: nowH + 12.0,
            route: 'oral',
          ),
        ];
        final predFutureCpa = predictE2HrtShbg(
          doses: withFutureCpa,
          drugsById: drugs,
          e2Simulation: e2Sim,
          nowH: nowH,
        )!;
        expect(
          predFutureCpa.currentShbgNmolL,
          closeTo(withoutCpa.currentShbgNmolL, 1e-6),
        );

        // Out-of-window historical (before grid.first) & future SHBG labs are ignored
        final withOutOfWindowLabs = predictE2HrtShbg(
          doses: baseDoses,
          drugsById: drugs,
          e2Simulation: e2Sim,
          nowH: nowH,
          labResults: [
            LabResult(
              id: 'ancient-shbg',
              timeH: e2Sim.timeH.first - 240.0,
              concValue: 180.0,
              unit: 'nmol/L',
              groupId: 'SHBG',
            ),
            LabResult(
              id: 'future-shbg',
              timeH: nowH + 24.0,
              concValue: 200.0,
              unit: 'nmol/L',
              groupId: 'SHBG',
            ),
          ],
        )!;
        expect(withOutOfWindowLabs.isLabAnchored, isFalse);
        expect(withOutOfWindowLabs.labAnchorCount, 0);
        expect(
          withOutOfWindowLabs.currentShbgNmolL,
          closeTo(withoutCpa.currentShbgNmolL, 1e-6),
        );

        // Months after stopping E2 (well past grid.last), SHBG must decay back
        // to baseline instead of freezing at grid.last, and Free E2 must be 0.
        final monthsLaterH = e2Sim.timeH.last + 24.0 * 90.0;
        final washedOut = predictE2HrtShbg(
          doses: baseDoses,
          drugsById: drugs,
          e2Simulation: e2Sim,
          nowH: monthsLaterH,
        )!;
        expect(washedOut.currentTotalE2PgMl, closeTo(0.0, 1e-9));
        expect(
          washedOut.currentShbgNmolL,
          closeTo(washedOut.baselineShbgNmolL, 0.2),
        );
        expect(
          washedOut.steadyStateShbgNmolL,
          closeTo(washedOut.baselineShbgNmolL, 0.2),
        );
        expect(
          withoutCpa.interpolateAt(monthsLaterH).shbgNmolL,
          closeTo(withoutCpa.baselineShbgNmolL, 0.2),
        );
      },
    );

    test(
      'developmental age modulates SHBG across lifespan (elevated in early puberty & older age, plateau 18–35 yr) unless baselineShbgNmolL overrides',
      () {
        final e2 = _makeOralSublingualE2();
        final drugs = {e2.drugId: e2};
        final doses = [
          for (var day = 0; day < 21; day++)
            DoseRecord(
              doseId: 'age_e2_$day',
              drugId: 'hrt_e2',
              doseAmount: 2.0,
              timestamp: 1000.0 + day * 24.0,
              route: 'oral',
            ),
        ];
        final nowH = 1000.0 + 20 * 24.0 + 8.0;
        final e2Sim = simulatePk(
          doses: doses,
          drugsById: drugs,
          weightKg: 65.0,
        ).first;

        final predAdult = predictE2HrtShbg(
          doses: doses,
          drugsById: drugs,
          e2Simulation: e2Sim,
          physiology: const UserPhysiology(
            weightKg: 65.0,
            ageBracket: AgeBracket.primeAdult,
          ),
          nowH: nowH,
        )!;
        final predPuberty = predictE2HrtShbg(
          doses: doses,
          drugsById: drugs,
          e2Simulation: e2Sim,
          physiology: const UserPhysiology(
            weightKg: 65.0,
            ageBracket: AgeBracket.earlyPuberty,
          ),
          nowH: nowH,
        )!;
        final predOlder = predictE2HrtShbg(
          doses: doses,
          drugsById: drugs,
          e2Simulation: e2Sim,
          physiology: const UserPhysiology(
            weightKg: 65.0,
            ageBracket: AgeBracket.olderAdult,
          ),
          nowH: nowH,
        )!;
        final predCustomBase = predictE2HrtShbg(
          doses: doses,
          drugsById: drugs,
          e2Simulation: e2Sim,
          physiology: const UserPhysiology(
            weightKg: 65.0,
            ageBracket: AgeBracket.olderAdult,
            baselineShbgNmolL: 50.0,
          ),
          nowH: nowH,
        )!;

        expect(predAdult.ageShbgFactor, closeTo(1.0, 1e-9));
        expect(predPuberty.ageShbgFactor, greaterThan(1.30));
        expect(predOlder.ageShbgFactor, greaterThan(1.25));
        expect(predPuberty.currentShbgNmolL, greaterThan(predAdult.currentShbgNmolL));
        expect(predOlder.currentShbgNmolL, greaterThan(predAdult.currentShbgNmolL));
        expect(predOlder.currentFreeE2Percent, lessThan(predAdult.currentFreeE2Percent));

        // Explicit baseline SHBG overrides both age and adiposity baseline factors.
        expect(predCustomBase.ageShbgFactor, closeTo(1.0, 1e-9));
        expect(predCustomBase.baselineShbgNmolL, closeTo(50.0, 1e-9));
      },
    );
  });
}
