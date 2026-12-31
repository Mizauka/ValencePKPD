import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

DrugRecord _makeAcuteDrug({
  String id = 'journal_alprazolam',
  String name = 'Alprazolam',
  double halfLife = 11.0,
  double? kClear,
  double commonDose = 1.0,
  String commonUnit = 'mg',
}) => DrugRecord(
  drugId: id,
  name: name,
  category: 'Depressant',
  ddiClass: 'benzodiazepine',
  modelType: ModelType.oneCompartment,
  groupId: id,
  doseUnit: 'mg',
  routes: const [RouteInfo(route: 'oral', unit: 'mg')],
  displayUnit: 'ng/mL',
  molecularWeight: 308.76,
  depotModel: false,
  parameters: {
    'half_life': halfLife,
    'k_clear': ?kClear,
    'ka': 1.6,
    'bioavailability': 0.9,
    'volume_of_distribution': 1.0,
  },
  dosageTiers: DosageTiers(
    unit: commonUnit,
    light: commonDose * 0.5,
    common: commonDose,
    strong: commonDose * 2.0,
    danger: commonDose * 4.0,
  ),
  source: DrugSource.journal,
);

void main() {
  group('P0 #1: estimateSubstanceEc50 reference weight & ke priority', () {
    test(
      'absolute-mass common dose produces weight-invariant EC50 so lighter users experience higher PD effect & tolerance',
      () {
        final drug = _makeAcuteDrug();
        final drugsById = {drug.drugId: drug};
        final dose = DoseRecord(
          doseId: 'd1',
          drugId: drug.drugId,
          doseAmount: 1.0,
          timestamp: 100.0,
          route: 'oral',
        );

        final pk45 = simulatePk(
          doses: [dose],
          drugsById: drugsById,
          weightKg: 45.0,
        );
        final pk90 = simulatePk(
          doses: [dose],
          drugsById: drugsById,
          weightKg: 90.0,
        );

        final ec50Light = estimateSubstanceEc50(
          drug: drug,
          pk: pk45.first,
          weightKg: 45.0,
        );
        final ec50Heavy = estimateSubstanceEc50(
          drug: drug,
          pk: pk90.first,
          weightKg: 90.0,
        );

        // EC50 is a plasma concentration anchored to the 70 kg reference adult
        expect(ec50Light, closeTo(ec50Heavy, 1e-9));

        // Same absolute 1 mg dose causes stronger subjective peak & tolerance in 45 kg vs 90 kg
        final eff45 = simulateEffectSeries(
          [dose],
          (id) => drugsById[id],
          pkResults: pk45,
          weightKg: 45.0,
        );
        final eff90 = simulateEffectSeries(
          [dose],
          (id) => drugsById[id],
          pkResults: pk90,
          weightKg: 90.0,
        );
        final peakEff45 = eff45.first.intensity.reduce((a, b) => a > b ? a : b);
        final peakEff90 = eff90.first.intensity.reduce((a, b) => a > b ? a : b);
        expect(peakEff45, greaterThan(peakEff90 + 0.08));

        final tol45 = computeToleranceStates(
          doses: [dose],
          resolveDrug: (id) => drugsById[id],
          referenceTimeH: 104.0,
          pkResults: pk45,
          effectSeries: eff45,
          weightKg: 45.0,
        );
        final tol90 = computeToleranceStates(
          doses: [dose],
          resolveDrug: (id) => drugsById[id],
          referenceTimeH: 104.0,
          pkResults: pk90,
          effectSeries: eff90,
          weightKg: 90.0,
        );
        expect(
          tol45.first.peakTolerance,
          greaterThan(tol90.first.peakTolerance),
        );
      },
    );

    test(
      'weight-normalized commonUnit (mg/kg) preserves identical plasma EC50 across weights',
      () {
        final drug = _makeAcuteDrug(
          id: 'journal_dxm',
          name: 'DXM',
          commonDose: 2.5,
          commonUnit: 'mg/kg',
        );
        final pk = SimulationOutput(
          groupId: drug.drugId,
          drugName: drug.name,
          displayUnit: 'ng/mL',
          molecularWeight: drug.molecularWeight,
          timeH: const [0.0, 2.0],
          concentrations: const [0.0, 100.0],
        );

        final ec50Light = estimateSubstanceEc50(
          drug: drug,
          pk: pk,
          weightKg: 45.0,
        );
        final ec50Heavy = estimateSubstanceEc50(
          drug: drug,
          pk: pk,
          weightKg: 90.0,
        );
        expect(ec50Light, closeTo(ec50Heavy, 1e-9));
      },
    );

    test(
      'prioritizes half_life over k_clear matching one_comp.dart',
      () {
        final drugWithBoth = _makeAcuteDrug(
          id: 'custom_dual_ke',
          name: 'DualKe',
          halfLife: 10.0,
          kClear: 0.9, // stale/conflicting k_clear should be overridden by half_life
        );
        final drugHalfLifeOnly = _makeAcuteDrug(
          id: 'custom_hl_only',
          name: 'HalfLifeOnly',
          halfLife: 10.0,
        );
        final pk = SimulationOutput(
          groupId: 'g',
          drugName: 'g',
          displayUnit: 'ng/mL',
          molecularWeight: 300.0,
          timeH: const [0.0, 2.0],
          concentrations: const [0.0, 50.0],
        );

        final ec50Both = estimateSubstanceEc50(
          drug: drugWithBoth,
          pk: pk,
          weightKg: 70.0,
        );
        final ec50HlOnly = estimateSubstanceEc50(
          drug: drugHalfLifeOnly,
          pk: pk,
          weightKg: 70.0,
        );
        expect(ec50Both, closeTo(ec50HlOnly, 1e-9));
      },
    );
  });
}
