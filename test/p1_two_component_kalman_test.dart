import 'dart:math' as math;

import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

DrugRecord _oneCompDrug({
  String id = 'test_sertraline',
  String groupId = 'sertraline',
  double halfLife = 24.0,
  double vd = 20.0,
  double f = 0.8,
}) {
  return DrugRecord(
    drugId: id,
    name: 'Sertraline',
    modelType: ModelType.oneCompartment,
    groupId: groupId,
    doseUnit: 'mg',
    routes: const [RouteInfo(route: 'oral', unit: 'mg')],
    displayUnit: 'ng/mL',
    molecularWeight: 306.23,
    depotModel: false,
    parameters: {
      'half_life': halfLife,
      'volume_of_distribution': vd,
      'bioavailability': f,
      'ka': 1.2,
    },
    source: DrugSource.journal,
  );
}

void main() {
  group('P1 #5: Two-component 2x2 Kalman smoother & unbiased median', () {
    test('retains persistent individual offset weeks after a lab result', () {
      // 60-day timeline with flat baseline concentration = 100 ng/mL.
      final timeH = List<double>.generate(61, (i) => i * 24.0);
      final conc = List<double>.filled(timeH.length, 100.0);
      final labs = [
        const LabResult(
          id: 'lab-1',
          timeH: 240.0, // day 10
          concValue: 200.0, // z = ln(2) ~= 0.6931
          unit: 'ng/mL',
          groupId: 'E2',
        ),
      ];

      final twoComp = buildOUKalman(timeH, conc, labs, 'ng/mL', 272.38);
      final singleOu = buildOUKalman(
        timeH,
        conc,
        labs,
        'ng/mL',
        272.38,
        params: OUKalmanParams(
          tau: kDefaultOUKalmanParams.tau,
          theta: kDefaultOUKalmanParams.theta,
          sigma: kDefaultOUKalmanParams.sigma,
          mu: 0.0,
          sigmaB: 0.0,
        ),
      );

      // Day 45 (35 days after lab = 5 OU half-lives).
      const day45Idx = 45;
      // Single-OU regresses almost completely back to 0 (< 2% of ln(2)).
      expect(singleOu.m[day45Idx], lessThan(0.02));
      // Two-component retains the persistent individual random effect b_i (~58% of ln(2)).
      expect(twoComp.m[day45Idx], greaterThan(0.35));
      expect(twoComp.persistentMean![day45Idx], greaterThan(0.35));
      // Local estimate at day 10 is higher than far-away asymptotic estimate
      // because drift eps(t) adds local correlation around the lab.
      expect(twoComp.m[10], greaterThan(twoComp.m[day45Idx]));
      expect(twoComp.driftMean![10], greaterThan(0.10));
      expect(twoComp.driftMean![day45Idx].abs(), lessThan(0.02));
      // Backward smoothing also informs earlier timestamps via persistent b_i.
      expect(
        twoComp.persistentMean!.first,
        closeTo(twoComp.persistentMean!.last, 1e-6),
      );
    });

    test('posterior median center eliminates +0.5*p Jensen bias and centers CIs', () {
      final timeH = List<double>.generate(25, (i) => i * 6.0);
      final conc = List<double>.filled(timeH.length, 150.0);
      // Lab matches population prediction exactly (z = 0).
      final exactLab = [
        const LabResult(
          id: 'exact',
          timeH: 48.0,
          concValue: 150.0,
          unit: 'ng/mL',
          groupId: 'E2',
        ),
      ];

      final band = generateCalibrationBand(
        CalibrationModelType.ouKalman,
        timeH,
        conc,
        exactLab,
        'ng/mL',
        272.38,
      );
      expect(band, isNotNull);

      for (var i = 0; i < timeH.length; i++) {
        // Exact population match produces exact 1.0 multiplier (no +2.45% bias).
        expect(band!.calibrated[i], closeTo(150.0, 1e-9));
        // Calibrated curve is the exact geometric center of 68% and 95% CIs.
        final geo68 = math.sqrt(band.ci68Low[i] * band.ci68High[i]);
        final geo95 = math.sqrt(band.ci95Low[i] * band.ci95High[i]);
        expect(band.calibrated[i], closeTo(geo68, 1e-9));
        expect(band.calibrated[i], closeTo(geo95, 1e-9));
      }
    });

    test('handles arbitrary non-uniform step sizes cleanly without NaN or collapse', () {
      final nonUniformTime = <double>[
        0.0,
        0.01,
        0.05,
        0.2,
        1.0,
        4.0,
        24.0,
        120.0,
        500.0,
        500.05,
        900.0,
      ];
      final conc = List<double>.filled(nonUniformTime.length, 80.0);
      final labs = const [
        LabResult(id: 'l1', timeH: 4.0, concValue: 120.0, unit: 'ng/mL', groupId: 'X'),
        LabResult(id: 'l2', timeH: 500.05, concValue: 128.0, unit: 'ng/mL', groupId: 'X'),
      ];

      final res = buildOUKalman(nonUniformTime, conc, labs, 'ng/mL', 300.0);
      expect(res.usedObsCount, 2);
      expect(res.m.length, nonUniformTime.length);
      expect(res.p.length, nonUniformTime.length);
      for (var i = 0; i < nonUniformTime.length; i++) {
        expect(res.m[i].isFinite, isTrue);
        expect(res.p[i].isFinite && res.p[i] > 0, isTrue);
      }
      // Two consistent +50%..+60% labs pull persistent mean strongly upward.
      expect(res.persistentMean!.last, greaterThan(0.30));
    });
  });

  group('P1 #5: Physiological ratio clamping & PD calibration feedback', () {
    test('clamps extreme calibrated ratios to physiological bounds and preserves zeros', () {
      const sim = SimulationOutput(
        timeH: [0.0, 1.0, 2.0, 3.0],
        concentrations: [0.0, 100.0, 100.0, 100.0],
        drugName: 'Sertraline',
        groupId: 'sertraline',
        displayUnit: 'ng/mL',
        molecularWeight: 306.23,
      );
      const extremeBand = CalibrationBand(
        calibrated: [0.0, 900.0, 5.0, 150.0], // 9x, 0.05x, 1.5x
        ci95Low: [0.0, 500.0, 2.0, 100.0],
        ci95High: [0.0, 1200.0, 10.0, 200.0],
        ci68Low: [0.0, 700.0, 3.0, 125.0],
        ci68High: [0.0, 1000.0, 7.0, 175.0],
      );

      final clamped = applyCalibrationToSimulationOutput(sim, extremeBand);
      expect(clamped.concentrations[0], 0.0);
      expect(clamped.concentrations[1], closeTo(400.0, 1e-9)); // clamped at 4.0x
      expect(clamped.concentrations[2], closeTo(25.0, 1e-9)); // clamped at 0.25x
      expect(clamped.concentrations[3], closeTo(150.0, 1e-9)); // unclipped 1.5x
    });

    test('batch helper feeds calibrated PK into simulateEffectSeries cleanly', () {
      final drug = _oneCompDrug();
      final drugs = {drug.drugId: drug};
      final doses = [
        for (var d = 0; d < 5; d++)
          DoseRecord(
            doseId: 'd-$d',
            drugId: drug.drugId,
            doseAmount: 50.0,
            timestamp: 1000.0 + d * 24.0,
            route: 'oral',
          ),
      ];
      final rawSims = simulatePk(
        doses: doses,
        drugsById: drugs,
        weightKg: 70.0,
      );
      final rawSim = rawSims.first;
      final sampleT = 1000.0 + 4 * 24.0 + 12.0;
      final baseAtT = interpolateConcentration(
        rawSim.timeH,
        rawSim.concentrations,
        sampleT,
      )!;
      final band = computeCalibrationBand(
        model: CalibrationModelType.ouKalman,
        sim: rawSim,
        labResults: [
          LabResult(
            id: 'tdm-high',
            timeH: sampleT,
            concValue: baseAtT * 2.0,
            unit: rawSim.displayUnit,
            groupId: rawSim.groupId,
          ),
        ],
      )!;

      final calSims = applyCalibrationsToSimulationOutputs(
        rawSims,
        {rawSim.groupId: band},
      );
      final baseEffects = simulateEffectSeries(
        doses,
        (id) => drugs[id],
        pkResults: rawSims,
        weightKg: 70.0,
      );
      final calEffects = simulateEffectSeries(
        doses,
        (id) => drugs[id],
        pkResults: calSims,
        weightKg: 70.0,
      );
      expect(baseEffects, isNotEmpty);
      expect(calEffects, isNotEmpty);
      // Higher calibrated plasma level produces higher downstream receptor occupancy.
      final basePeak = baseEffects.first.intensity.reduce(math.max);
      final calPeak = calEffects.first.intensity.reduce(math.max);
      expect(calPeak, greaterThan(basePeak));
    });
  });

  group('P1 #5: Multi-point Bayesian MAP (CL_i, F_i/V_i) estimation', () {
    test('separates slower individual clearance from bioavailability scale across multi-point labs', () {
      final popDrug = _oneCompDrug(halfLife: 20.0, vd: 10.0, f: 0.8);
      // True individual: CL_i = 0.60 * CL_pop (half_life = 33.33h), F_i/V_i = 1.35 * pop.
      final trueDrug = _oneCompDrug(halfLife: 20.0 / 0.60, vd: 10.0, f: 0.8 * 1.35);

      const doses = [
        DoseRecord(
          doseId: 'd1',
          drugId: 'test_sertraline',
          doseAmount: 100.0,
          timestamp: 100.0,
          route: 'oral',
        ),
        DoseRecord(
          doseId: 'd2',
          drugId: 'test_sertraline',
          doseAmount: 100.0,
          timestamp: 148.0,
          route: 'oral',
        ),
      ];

      final trueSim = simulatePk(
        doses: doses,
        drugsById: {'test_sertraline': trueDrug},
        weightKg: 70.0,
      ).first;

      // Sample early peak-ish and late trough points after both doses.
      final sampleTimes = [104.0, 136.0, 152.0, 196.0];
      final labs = [
        for (var i = 0; i < sampleTimes.length; i++)
          LabResult(
            id: 'lab-$i',
            timeH: sampleTimes[i],
            concValue: interpolateConcentration(
              trueSim.timeH,
              trueSim.concentrations,
              sampleTimes[i],
            )!,
            unit: trueSim.displayUnit,
            groupId: 'sertraline',
          ),
      ];

      final mapEst = estimateIndividualPkMap(
        doses: doses,
        drugsById: {'test_sertraline': popDrug},
        weightKg: 70.0,
        groupId: 'sertraline',
        labResults: labs,
      );

      expect(mapEst, isNotNull);
      expect(mapEst!.usedObsCount, 4);
      // Should accurately identify slower clearance (< 0.80) and elevated F/V (> 1.15).
      expect(mapEst.clMultiplier, inInclusiveRange(0.50, 0.78));
      expect(mapEst.fvMultiplier, inInclusiveRange(1.15, 1.55));
      expect(mapEst.calibratedOutput, isNotNull);

      // Verify calibrated output closely reproduces the true trough at t = 196h.
      final trueTrough = interpolateConcentration(
        trueSim.timeH,
        trueSim.concentrations,
        196.0,
      )!;
      final estTrough = interpolateConcentration(
        mapEst.calibratedOutput!.timeH,
        mapEst.calibratedOutput!.concentrations,
        196.0,
      )!;
      expect((estTrough - trueTrough).abs() / trueTrough, lessThan(0.15));
    });
  });
}
