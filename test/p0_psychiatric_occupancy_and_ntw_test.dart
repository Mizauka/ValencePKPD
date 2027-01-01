import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

DrugRecord _drug({
  required String id,
  required String name,
  String category = 'Antipsychotic',
  String? ddiClass,
  String displayUnit = 'ng/mL',
  double mw = 350.0,
  double halfLife = 24.0,
  double vd = 2.0,
  double bio = 0.85,
}) => DrugRecord(
  drugId: id,
  name: name,
  category: category,
  ddiClass: ddiClass,
  modelType: ModelType.oneCompartment,
  groupId: id,
  doseUnit: 'mg',
  routes: const [RouteInfo(route: 'oral', unit: 'mg')],
  displayUnit: displayUnit,
  molecularWeight: mw,
  depotModel: false,
  parameters: {
    'half_life': halfLife,
    'ka': 1.0,
    'bioavailability': bio,
    'volume_of_distribution': vd,
  },
  source: DrugSource.journal,
);

void main() {
  group('P0 #3: Psychiatric occupancy & narrow therapeutic window corrections', () {
    test(
      'aripiprazole and brexpiprazole use D2 partial agonist IC50 and 80%-95% clinical PET window',
      () {
        final arip = _drug(id: 'journal_aripiprazole', name: 'Aripiprazole');
        final brex = _drug(id: 'journal_brexpiprazole', name: 'Brexpiprazole');

        final aripProf = resolveOccupancyProfile(arip)!;
        expect(aripProf.targetGroup, PdTargetGroup.d2);
        expect(aripProf.primaryIc50, closeTo(12.0, 1e-6));
        expect(aripProf.windowLow, closeTo(0.80, 1e-6));
        expect(aripProf.windowHigh, closeTo(0.95, 1e-6));
        expect(aripProf.isPartialAgonist, isTrue);

        final brexProf = resolveOccupancyProfile(brex)!;
        expect(brexProf.targetGroup, PdTargetGroup.d2);
        expect(brexProf.windowLow, closeTo(0.80, 1e-6));
        expect(brexProf.windowHigh, closeTo(0.95, 1e-6));
        expect(brexProf.isPartialAgonist, isTrue);

        // Normal therapeutic aripiprazole concentration (150 ng/mL) -> ~92.6% D2 occupancy (IN window!)
        final pk = SimulationOutput(
          groupId: arip.drugId,
          drugName: arip.name,
          displayUnit: 'ng/mL',
          molecularWeight: arip.molecularWeight,
          timeH: const [0.0, 24.0],
          concentrations: const [150.0, 150.0],
        );
        final eff = simulateEffectSeries(
          [
            const DoseRecord(
              doseId: 'a1',
              drugId: 'journal_aripiprazole',
              doseAmount: 10.0,
              timestamp: 0.0,
              route: 'oral',
            ),
          ],
          (id) => arip,
          pkResults: [pk],
        );
        expect(eff.first.isPartialAgonist, isTrue);
        expect(eff.first.isLinearPlasmaWindow, isFalse);
        expect(eff.first.intensity.last, closeTo(150.0 / 162.0, 1e-6));
        expect(
          evaluateMaintenanceEffectZone(
            eff.first.intensity.last,
            low: eff.first.therapeuticLow!,
            high: eff.first.therapeuticHigh!,
          ),
          TherapeuticZoneStatus.inRange,
        );
      },
    );

    test(
      'clozapine uses 30%-65% D2 window so therapeutic 450 ng/mL is in range',
      () {
        final cloz = _drug(id: 'journal_clozapine', name: 'Clozapine');
        final prof = resolveOccupancyProfile(cloz)!;
        expect(prof.windowLow, closeTo(0.30, 1e-6));
        expect(prof.windowHigh, closeTo(0.65, 1e-6));

        final pk = SimulationOutput(
          groupId: cloz.drugId,
          drugName: cloz.name,
          displayUnit: 'ng/mL',
          molecularWeight: cloz.molecularWeight,
          timeH: const [0.0, 12.0],
          concentrations: const [450.0, 450.0],
        );
        final eff = simulateEffectSeries(
          [
            const DoseRecord(
              doseId: 'c1',
              drugId: 'journal_clozapine',
              doseAmount: 200.0,
              timestamp: 0.0,
              route: 'oral',
            ),
          ],
          (id) => cloz,
          pkResults: [pk],
        );
        expect(
          evaluateMaintenanceEffectZone(
            eff.first.intensity.last,
            low: eff.first.therapeuticLow!,
            high: eff.first.therapeuticHigh!,
          ),
          TherapeuticZoneStatus.inRange,
        );
      },
    );

    test(
      'narrow therapeutic window mood stabilizers (lithium carbonate) use linear plasma window without 5-day SERT onset lag',
      () {
        final li = _drug(
          id: 'journal_lithium_carbonate',
          name: 'Lithium Carbonate',
          category: 'Mood Stabilizer',
          displayUnit: 'mg/L',
          mw: 73.89,
        );
        // Serum contains dissociated Li+ ions only: midMin=4.2 mg/L (0.6 mmol/L),
        // midMax=8.3 mg/L (1.2 mmol/L), highMax=10.5 mg/L (1.5 mmol/L toxic).
        // Test 4.2 mg/L (min), 6.25 mg/L (mid), and lethal 14.0 mg/L (~2.0 mmol/L).
        final pk = SimulationOutput(
          groupId: li.drugId,
          drugName: li.name,
          displayUnit: 'mg/L',
          molecularWeight: 6.94,
          timeH: const [0.0, 12.0, 24.0],
          concentrations: const [4.2, 6.25, 14.0],
        );
        final eff = simulateEffectSeries(
          [
            const DoseRecord(
              doseId: 'l1',
              drugId: 'journal_lithium_carbonate',
              doseAmount: 900.0,
              timestamp: 0.0,
              route: 'oral',
            ),
          ],
          (id) => li,
          pkResults: [pk],
        );

        final s = eff.first;
        expect(s.isLinearPlasmaWindow, isTrue);
        expect(s.clinicalOnset, isEmpty);
        expect(s.therapeuticLow, closeTo(4.2 / 10.5, 1e-6));
        expect(s.therapeuticHigh, closeTo(8.3 / 10.5, 1e-6));
        // Mid therapeutic 6.25 mg/L (~0.9 mmol/L) is strictly inRange
        expect(
          evaluateMaintenanceEffectZone(
            s.intensity[1],
            low: s.therapeuticLow!,
            high: s.therapeuticHigh!,
          ),
          TherapeuticZoneStatus.inRange,
        );
        // Lethal 14.0 mg/L (~2.0 mmol/L) saturates cleanly at 1.0 (NOT compressed to 88.6% Langmuir!)
        expect(s.intensity[2], closeTo(1.0, 1e-6));
        expect(
          evaluateMaintenanceEffectZone(
            s.intensity[2],
            low: s.therapeuticLow!,
            high: s.therapeuticHigh!,
          ),
          TherapeuticZoneStatus.above,
        );
      },
    );

    test(
      'nortriptyline targets NET primarily (SERT secondary); mirtazapine and bupropion are separated from SERT 70%-85%',
      () {
        final nort = _drug(
          id: 'journal_nortriptyline',
          name: 'Nortriptyline',
          category: 'Antidepressant',
        );
        final mirt = _drug(
          id: 'journal_mirtazapine',
          name: 'Mirtazapine',
          category: 'Antidepressant',
        );
        final bupr = _drug(
          id: 'journal_bupropion',
          name: 'Bupropion',
          category: 'Antidepressant',
        );

        expect(resolvePdTargetGroup(nort), PdTargetGroup.net);
        final nortProf = resolveOccupancyProfile(nort)!;
        expect(nortProf.primaryIc50, closeTo(45.0, 1e-6));
        expect(nortProf.secondaryIc50, closeTo(140.0, 1e-6));

        expect(resolvePdTargetGroup(mirt), PdTargetGroup.individual);
        expect(resolvePdTargetGroup(bupr), PdTargetGroup.individual);

        final mirtPk = SimulationOutput(
          groupId: mirt.drugId,
          drugName: mirt.name,
          displayUnit: 'ng/mL',
          molecularWeight: mirt.molecularWeight,
          timeH: const [0.0, 12.0],
          concentrations: const [50.0, 50.0],
        );
        final mirtEff = simulateEffectSeries(
          [
            const DoseRecord(
              doseId: 'm1',
              drugId: 'journal_mirtazapine',
              doseAmount: 30.0,
              timestamp: 0.0,
              route: 'oral',
            ),
          ],
          (id) => mirt,
          pkResults: [mirtPk],
        );
        expect(mirtEff.first.targetGroup, PdTargetGroup.individual);
        expect(mirtEff.first.isLinearPlasmaWindow, isTrue);
        expect(mirtEff.first.therapeuticLow, isNot(closeTo(0.70, 1e-3)));
      },
    );
  });
}
