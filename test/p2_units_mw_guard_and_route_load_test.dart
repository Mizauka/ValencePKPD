import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

DrugRecord _morphine({Map<String, dynamic>? routeDosageTiers}) =>
    DrugRecord.fromRawJson({
      'drug_id': 'journal_morphine',
      'name': 'Morphine',
      'zh_name': '吗啡',
      'category': 'Opioid',
      'ddi_class': 'opioid',
      'model_type': 'one_compartment',
      'group_id': 'morphine',
      'dose_unit': 'mg',
      'display_unit': 'ng/mL',
      'molecular_weight': 285.34,
      'routes': [
        {'route': 'oral', 'unit': 'mg'},
        {'route': 'intravenous', 'unit': 'mg'},
      ],
      'parameters': {
        'half_life': 3.0,
        'ka': 1.2,
        'volume_of_distribution': 3.5,
        'bioavailability': 0.30, // oral F = 0.30 vs IV F = 1.0
      },
      'dosage_tiers': {
        'unit': 'mg',
        'light': 10.0,
        'common': 20.0,
        'strong': 40.0,
        'danger': 60.0,
        'routes': ?routeDosageTiers,
      },
    });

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

DdiConfig _opioidBzdConfig() => DdiConfig.fromJson({
  'version': 2,
  'classes': [
    {
      'id': 'opioid',
      'en': 'Opioid',
      'zh_cn': '阿片类',
      'zh_tw': '鴉片類',
      'ja': 'オピオイド',
      'examples': 'Morphine',
    },
    {
      'id': 'benzodiazepine',
      'en': 'Benzodiazepine',
      'zh_cn': '苯二氮䓬类',
      'zh_tw': '苯二氮䓬類',
      'ja': 'ベンゾジアゼピン',
      'examples': 'Alprazolam',
    },
  ],
  'interactions': [
    {
      'a': 'opioid',
      'b': 'benzodiazepine',
      'severity': 'danger',
      'mechanism': 'cns_respiratory_depression',
      'dose_weighted': true,
      'high_lethality_pair': true,
      'summary_en': 'Respiratory depression risk.',
      'summary_zh_cn': '呼吸抑制风险。',
      'summary_zh_tw': '呼吸抑制風險。',
      'summary_ja': '呼吸抑制の危険。',
      'sources': ['FDA Boxed Warning'],
      'reviewed_at': '2026-01-01',
    },
  ],
}, strict: true);

void main() {
  group('P2 #12: Molar MW safety guard in units.dart', () {
    test('rejects mass <-> molar conversion when molecularWeight <= 0 instead of using 272.38', () {
      expect(isMolarConcentrationUnit('pmol/L'), isTrue);
      expect(isMolarConcentrationUnit('nmol/L'), isTrue);
      expect(isMolarConcentrationUnit('µmol/L'), isTrue);
      expect(isMolarConcentrationUnit('mmol/L'), isTrue);
      expect(isMolarConcentrationUnit('ng/mL'), isFalse);

      expect(
        () => convertConcentration(100.0, 'pg/mL', 'pmol/L', 0),
        throwsArgumentError,
      );
      expect(
        () => convertConcentration(100.0, 'pmol/L', 'pg/mL', -10),
        throwsArgumentError,
      );
      expect(
        () => convertConcentration(1.0, 'mmol/L', 'mg/L', double.nan),
        throwsArgumentError,
      );

      expect(tryConvertConcentration(100.0, 'pg/mL', 'pmol/L', 0), isNull);

      // Pure mass <-> mass and pure molar <-> molar do not require MW.
      expect(convertConcentration(100.0, 'mg/dL', 'g/L', 0), closeTo(1.0, 1e-9));
      expect(convertConcentration(1.0, 'nmol/L', 'pmol/L', 0), closeTo(1000.0, 1e-9));
      expect(convertConcentration(1.0, 'mmol/L', 'µmol/L', 0), closeTo(1000.0, 1e-9));

      // Lithium mmol/L <-> mg/L with positive MW (6.941 g/mol): 1 mmol/L = 6.941 mg/L.
      expect(convertConcentration(1.0, 'mmol/L', 'mg/L', 6.941), closeTo(6.941, 1e-6));
      expect(convertConcentration(6.941, 'mg/L', 'mmol/L', 6.941), closeTo(1.0, 1e-6));
    });

    test('calibration skips unconvertible molar labs safely when MW is missing', () {
      final res = buildOUKalman(
        const [0.0, 1.0, 2.0],
        const [50.0, 100.0, 80.0],
        const [
          LabResult(
            id: 'bad-molar',
            timeH: 1.0,
            concValue: 500.0,
            unit: 'pmol/L',
            groupId: 'custom_no_mw',
          ),
        ],
        'ng/mL',
        0.0, // missing MW
      );
      expect(res.usedObsCount, 0);
    });
  });

  group('P2 #12: Cross-route bioavailability weighting in 24h load & DDI', () {
    test('normalizes mixed IV + oral morphine doses by relative bioavailability in 24h snapshot load', () {
      final morph = _morphine();
      final drugs = {morph.drugId: morph};
      const t0 = 5000.0;

      // 15 mg oral (F=0.30) + 10 mg IV (F=1.0 -> 33.33 mg oral-eq) = 48.33 mg oral-eq (strong, >= 40 mg).
      // Raw mg sum would only be 25 mg (common).
      const mixedDoses = [
        DoseRecord(
          doseId: 'm-oral',
          drugId: 'journal_morphine',
          doseAmount: 15.0,
          timestamp: t0,
          route: 'oral',
        ),
        DoseRecord(
          doseId: 'm-iv',
          drugId: 'journal_morphine',
          doseAmount: 10.0,
          timestamp: t0 + 2.0,
          route: 'intravenous',
        ),
      ];

      final snap = buildPharmacologicalSnapshotAt(
        epochH: t0 + 3.0,
        pkResults: const [],
        calibrationBands: const {},
        effectSeries: const [],
        toleranceStates: const [],
        allDoses: mixedDoses,
        resolveDrug: (id) => drugs[id],
        weightKg: 70.0,
      );

      final load = snap.doseLoadFor(morph.drugId);
      expect(load, isNotNull);
      expect(load!.totalInTierUnit, closeTo(15.0 + 10.0 * (1.0 / 0.30), 0.1));
      expect(load.evaluation.tier, DoseSeverityTier.strong);
    });

    test('uses explicit routeDosageTiers potency ratio when both routes define tiers', () {
      final morphWithRouteTiers = _morphine(
        routeDosageTiers: {
          'oral': {
            'unit': 'mg',
            'light': 10.0,
            'common': 30.0,
            'strong': 60.0,
            'danger': 90.0,
          },
          'intravenous': {
            'unit': 'mg',
            'light': 3.0,
            'common': 10.0, // explicit 3.0x oral:IV ratio
            'strong': 20.0,
            'danger': 30.0,
          },
        },
      );
      final eq = resolveRouteEquivalenceFactor(
        morphWithRouteTiers,
        fromRoute: 'intravenous',
        toRoute: 'oral',
      );
      expect(eq, closeTo(3.0, 1e-9));
    });

    test('escalates DDI dose-weighted severity when IV morphine exceeds light oral equivalent', () {
      final morph = _morphine();
      final alp = _alprazolam();
      final drugs = {morph.drugId: morph, alp.drugId: alp};
      final config = _opioidBzdConfig();
      const t0 = 6000.0;

      // 8 mg oral morphine (sub-light) + 0.25 mg alprazolam (light) -> downgraded to unsafe.
      final lightOralWarnings = evaluateActiveInteractions(
        const [
          DoseRecord(
            doseId: 'm-oral-light',
            drugId: 'journal_morphine',
            doseAmount: 8.0,
            timestamp: t0,
            route: 'oral',
          ),
          DoseRecord(
            doseId: 'a-light',
            drugId: 'journal_alprazolam',
            doseAmount: 0.25,
            timestamp: t0,
            route: 'oral',
          ),
        ],
        (id) => drugs[id],
        config: config,
        nowH: t0 + 0.5,
      );
      expect(lightOralWarnings, isNotEmpty);
      expect(lightOralWarnings.first.severity, DdiSeverity.unsafe);

      // Same raw 8 mg via IV (F=1.0 vs oral F=0.30 -> ~26.7 mg oral-eq, common!)
      // + 0.25 mg alprazolam MUST escalate to red danger!
      final ivWarnings = evaluateActiveInteractions(
        const [
          DoseRecord(
            doseId: 'm-iv',
            drugId: 'journal_morphine',
            doseAmount: 8.0,
            timestamp: t0,
            route: 'intravenous',
          ),
          DoseRecord(
            doseId: 'a-light',
            drugId: 'journal_alprazolam',
            doseAmount: 0.25,
            timestamp: t0,
            route: 'oral',
          ),
        ],
        (id) => drugs[id],
        config: config,
        nowH: t0 + 0.5,
      );
      expect(ivWarnings, isNotEmpty);
      expect(ivWarnings.first.severity, DdiSeverity.danger);
    });
  });
}
