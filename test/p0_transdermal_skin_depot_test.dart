import 'dart:math' as math;

import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

void main() {
  group('P0 #4: Transdermal patch skin depot & bioavailability fix', () {
    test(
      'nominal releaseRateUGPerDay does not inherit oral bioavailability when patch route omits override',
      () {
        final fentanyl = DrugRecord.fromRawJson({
          'drug_id': 'journal_fentanyl',
          'name': 'Fentanyl',
          'model_type': 'one_compartment',
          'group_id': 'fentanyl',
          'dose_unit': 'µg',
          'display_unit': 'ng/mL',
          'molecular_weight': 336.47,
          'routes': [
            {'route': 'oral', 'unit': 'µg'},
            {'route': 'patchApply', 'unit': 'µg/d'},
          ],
          'parameters': {
            'half_life': 4.0,
            'k_clear': math.ln2 / 4.0,
            'ka': 1.2,
            // Very low oral bioavailability (30%) MUST NOT scale nominal transdermal rate
            'bioavailability': 0.30,
            'volume_of_distribution': 4.0,
            'skin_depot_half_life': 16.0,
          },
        });

        final sim = simulatePk(
          doses: const [
            DoseRecord(
              doseId: 'fent-1',
              drugId: 'journal_fentanyl',
              doseAmount: 0.0,
              timestamp: 100.0,
              route: 'patchApply',
              inputUnit: 'µg/d',
              extras: DoseExtras(
                releaseRateUgDay: 1200.0, // 50 µg/h = 1200 µg/day
                patchWearH: 72.0,
              ),
            ),
          ],
          drugsById: {fentanyl.drugId: fentanyl},
          weightKg: 70.0,
        ).first;

        // Expected steady-state plasma conc for 50 µg/h, Vd = 280 L, ke = ln2/4 = 0.1733/h:
        // CL = 48.5 L/h -> Css = (50 µg/h) / (48.5 L/h) = 1.03 µg/L = 1.03 ng/mL (NOT 0.31 ng/mL!)
        final at70h = interpolateConcentration(sim.timeH, sim.concentrations, 170.0)!;
        expect(at70h, greaterThan(0.85));
        expect(at70h, lessThan(1.15));

        // Post-removal skin depot (t1/2_skin = 16h >> t1/2_sys = 4h):
        // At +8h after removal (t=180), instantaneous cutoff would be exp(-ln2/4 * 8) = 25%,
        // whereas skin depot keeps plasma well above 50% of removal concentration!
        final atRemoval = interpolateConcentration(sim.timeH, sim.concentrations, 172.0)!;
        final atPlus8h = interpolateConcentration(sim.timeH, sim.concentrations, 180.0)!;
        expect(atPlus8h, greaterThan(atRemoval * 0.55));
      },
    );

    test(
      'skin depot model is smooth and continuous at confluent limit k_skin == k3',
      () {
        const k = 0.25;
        final exact = patchOrPelletAmount(
          20.0,
          0.0,
          {'k_skin': k},
          1.0,
          12.0,
          100.0,
          k,
        );
        final near = patchOrPelletAmount(
          20.0,
          0.0,
          {'k_skin': k + 1e-5},
          1.0,
          12.0,
          100.0,
          k,
        );
        expect(exact, greaterThan(0.0));
        expect(exact, closeTo(near, 1e-4));

        // Smooth continuity across removal boundary tau = wearH
        final beforeRem = patchOrPelletAmount(
          11.9999,
          0.0,
          {'k_skin': 0.1},
          1.0,
          12.0,
          100.0,
          0.4,
        );
        final afterRem = patchOrPelletAmount(
          12.0001,
          0.0,
          {'k_skin': 0.1},
          1.0,
          12.0,
          100.0,
          0.4,
        );
        expect(beforeRem, closeTo(afterRem, 1e-5));
      },
    );

    test(
      'pellet route bypasses default stratum corneum skin depot lag unless k_skin is explicitly set',
      () {
        final pelletAmt = patchOrPelletAmount(
          4.0,
          0.0,
          const {'default_rate_mg_h': 0.01},
          1.0,
          100.0,
          0.0,
          0.4,
          isPellet: true,
        );
        final expectedZeroOrder = (0.01 / 0.4) * (1.0 - math.exp(-0.4 * 4.0));
        expect(pelletAmt, closeTo(expectedZeroOrder, 1e-9));
      },
    );
  });
}
