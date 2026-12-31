import 'dart:math' as math;

import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

void main() {
  group('P1 #6: Adaptive event-anchored PK grid & dynamic tail horizons', () {
    test('captures sharp fast-route peaks accurately across a 1-year span', () {
      const fastDrug = DrugRecord(
        drugId: 'test_iv_fast',
        name: 'FastDrug',
        modelType: ModelType.oneCompartment,
        groupId: 'fast_drug',
        doseUnit: 'mg',
        routes: [
          RouteInfo(route: 'intravenous', unit: 'mg'),
          RouteInfo(route: 'sublingual', unit: 'mg'),
        ],
        displayUnit: 'ng/mL',
        molecularWeight: 300.0,
        depotModel: false,
        parameters: {
          'half_life': 0.5, // very fast half-life (30 min)
          'volume_of_distribution': 1.0,
          'bioavailability': 1.0,
          'ka': 6.0,
        },
        source: DrugSource.custom,
      );

      // Two fast doses separated by a full year (8,760 h).
      // On a uniform 3,000-pt grid (step ~3h), a 0.5h half-life peak would be
      // almost completely missed.
      const tFirst = 10000.0;
      const tLast = tFirst + 8760.0;
      final out = simulatePk(
        doses: const [
          DoseRecord(
            doseId: 'd1',
            drugId: 'test_iv_fast',
            doseAmount: 10.0,
            timestamp: tFirst,
            route: 'intravenous',
          ),
          DoseRecord(
            doseId: 'd2',
            drugId: 'test_iv_fast',
            doseAmount: 10.0,
            timestamp: tLast,
            route: 'sublingual',
          ),
        ],
        drugsById: const {'test_iv_fast': fastDrug},
        weightKg: 70.0,
      ).first;

      // Strictly increasing grid.
      for (var i = 1; i < out.timeH.length; i++) {
        expect(out.timeH[i], greaterThan(out.timeH[i - 1]));
      }

      // Expected IV Cmax = 10 mg / (70,000 mL) * 1e6 ng/mg = 142.857 ng/mL.
      const expectedIvCmax = 10.0 / 70000.0 * 1e6;
      final peakFirst = interpolateConcentration(
        out.timeH,
        out.concentrations,
        tFirst,
      )!;
      expect(peakFirst, closeTo(expectedIvCmax, expectedIvCmax * 0.02));

      // Analytical sublingual Bateman peak at Tmax = ln(ka/ke)/(ka-ke) ~= 0.318 h.
      final ke = math.ln2 / 0.5;
      const ka = 6.0;
      final tMax = math.log(ka / ke) / (ka - ke);
      final expectedSlPeak =
          expectedIvCmax * (ka / (ka - ke)) * (math.exp(-ke * tMax) - math.exp(-ka * tMax));
      var observedSlPeak = 0.0;
      for (var i = 0; i < out.timeH.length; i++) {
        if (out.timeH[i] >= tLast && out.timeH[i] <= tLast + 2.0) {
          observedSlPeak = math.max(observedSlPeak, out.concentrations[i]);
        }
      }
      expect(observedSlPeak, closeTo(expectedSlPeak, expectedSlPeak * 0.05));

      // Pre-dose anchor keeps onset crisp rather than ramping over hours.
      final justBefore = interpolateConcentration(
        out.timeH,
        out.concentrations,
        tLast - 0.05,
      )!;
      expect(justBefore, lessThan(1e-3));
    });

    test('extends endTime across full 90-day pellet wear plus post-exhaustion tail', () {
      const pelletDrug = DrugRecord(
        drugId: 'hrt_e2_pellet',
        name: 'Estradiol Pellet',
        modelType: ModelType.zeroOrderPatch,
        groupId: 'E2',
        doseUnit: 'mg',
        routes: [RouteInfo(route: 'pellet', unit: 'mg')],
        displayUnit: 'pg/mL',
        molecularWeight: 272.38,
        depotModel: false,
        parameters: {
          'volume_of_distribution': 0.20,
          'k_clear': 0.41,
          'default_rate_mg_h': 0.005, // 120 ug/day
          'default_wear_h': 2160.0, // 90 days
        },
        source: DrugSource.hrt,
      );

      const t0 = 50000.0;
      final out = simulatePk(
        doses: const [
          DoseRecord(
            doseId: 'pel-1',
            drugId: 'hrt_e2_pellet',
            doseAmount: 10.8, // 10.8 / 0.005 = 2160 h (90 days)
            timestamp: t0,
            route: 'pellet',
          ),
        ],
        drugsById: const {'hrt_e2_pellet': pelletDrug},
        weightKg: 60.0,
      ).first;

      // Must cover entire 90-day wear period + post-exhaustion clearance tail.
      expect(out.timeH.last, greaterThanOrEqualTo(t0 + 2160.0 + 72.0));

      final day45 = interpolateConcentration(
        out.timeH,
        out.concentrations,
        t0 + 45.0 * 24.0,
      )!;
      final day89 = interpolateConcentration(
        out.timeH,
        out.concentrations,
        t0 + 89.0 * 24.0,
      )!;
      final afterClear = interpolateConcentration(
        out.timeH,
        out.concentrations,
        t0 + 2160.0 + 48.0,
      )!;

      expect(day45, greaterThan(100.0));
      expect(day89, closeTo(day45, day45 * 0.05));
      expect(afterClear, lessThan(day89 * 0.01));
    });

    test('extends Widmark alcohol horizon dynamically past 36h for heavy sessions', () {
      const alcohol = DrugRecord(
        drugId: 'journal_alcohol',
        name: 'Alcohol',
        modelType: ModelType.widmarkBac,
        groupId: 'alcohol',
        doseUnit: 'mg',
        routes: [RouteInfo(route: 'oral', unit: 'mg')],
        displayUnit: 'mg/dL',
        molecularWeight: 46.07,
        depotModel: false,
        parameters: {
          'widmark_r': 0.615,
          'ka': 2.5,
          'widmark_vmax_mg_dl_h': 15.0,
          'widmark_km_mg_dl': 5.0,
          'bioavailability': 1.0,
        },
        source: DrugSource.journal,
      );

      // Heavy cumulative load (~250g ethanol in 50kg -> ~813 mg/dL peak eq -> >55h to clear).
      const t0 = 20000.0;
      final out = simulatePk(
        doses: const [
          DoseRecord(
            doseId: 'alc-1',
            drugId: 'journal_alcohol',
            doseAmount: 125000.0,
            timestamp: t0,
            route: 'oral',
          ),
          DoseRecord(
            doseId: 'alc-2',
            drugId: 'journal_alcohol',
            doseAmount: 125000.0,
            timestamp: t0 + 2.0,
            route: 'oral',
          ),
        ],
        drugsById: const {'journal_alcohol': alcohol},
        weightKg: 50.0,
      ).first;

      // Horizon must extend dynamically past the legacy +36h cap.
      expect(out.timeH.last, greaterThan(t0 + 2.0 + 50.0));
      // Still non-zero at +36h, but decays completely to ~0 by endTime.
      final at36h = interpolateConcentration(
        out.timeH,
        out.concentrations,
        t0 + 38.0,
      )!;
      expect(at36h, greaterThan(100.0));
      expect(out.concentrations.last, lessThan(0.5));
    });

    test('maintains CalibrationBand length parity on non-uniform adaptive grids', () {
      const drug = DrugRecord(
        drugId: 'test_oral',
        name: 'OralDrug',
        modelType: ModelType.oneCompartment,
        groupId: 'oral_drug',
        doseUnit: 'mg',
        routes: [RouteInfo(route: 'oral', unit: 'mg')],
        displayUnit: 'ng/mL',
        molecularWeight: 300.0,
        depotModel: false,
        parameters: {
          'half_life': 12.0,
          'volume_of_distribution': 1.0,
          'bioavailability': 0.8,
          'ka': 1.5,
        },
        source: DrugSource.custom,
      );

      final sim = simulatePk(
        doses: const [
          DoseRecord(
            doseId: 'd1',
            drugId: 'test_oral',
            doseAmount: 50.0,
            timestamp: 1000.0,
            route: 'oral',
          ),
          DoseRecord(
            doseId: 'd2',
            drugId: 'test_oral',
            doseAmount: 50.0,
            timestamp: 5000.0,
            route: 'oral',
          ),
        ],
        drugsById: const {'test_oral': drug},
        weightKg: 70.0,
      ).first;

      // Confirm grid is genuinely non-uniform (local anchors denser than background).
      var minDt = double.infinity;
      var maxDt = 0.0;
      for (var i = 1; i < sim.timeH.length; i++) {
        final dt = sim.timeH[i] - sim.timeH[i - 1];
        minDt = math.min(minDt, dt);
        maxDt = math.max(maxDt, dt);
      }
      expect(maxDt / minDt, greaterThan(10.0));

      final baseAt5002 = interpolateConcentration(
        sim.timeH,
        sim.concentrations,
        5002.0,
      )!;
      final band = computeCalibrationBand(
        model: CalibrationModelType.ouKalman,
        sim: sim,
        labResults: [
          LabResult(
            id: 'lab1',
            timeH: 5002.0,
            concValue: baseAt5002 * 1.4,
            unit: 'ng/mL',
            groupId: 'oral_drug',
          ),
        ],
      );
      expect(band, isNotNull);
      expect(band!.calibrated.length, sim.timeH.length);
      expect(band.ci95Low.length, sim.timeH.length);
      expect(band.ci95High.length, sim.timeH.length);
      expect(
        band.calibrated.every((v) => v.isFinite && v >= 0),
        isTrue,
      );
    });
  });
}
