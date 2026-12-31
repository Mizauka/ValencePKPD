import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

DrugRecord _drug({
  required String id,
  String? groupId,
  String modelType = 'one_compartment',
  Map<String, dynamic> parameters = const {
    'half_life': 12.0,
    'ka': 1.0,
    'volume_of_distribution': 1.0,
    'bioavailability': 0.9,
  },
  Map<String, dynamic>? extra,
}) => DrugRecord.fromRawJson({
  'drug_id': id,
  'name': id,
  'model_type': modelType,
  'group_id': groupId ?? id,
  'dose_unit': 'mg',
  'display_unit': 'ng/mL',
  'molecular_weight': 300.0,
  'routes': [
    {'route': 'oral', 'unit': 'mg'},
    {'route': 'rectal', 'unit': 'mg'},
    {'route': 'transdermal', 'unit': 'mg'},
  ],
  'parameters': parameters,
  ...?extra,
});

DoseRecord _dose(String drugId, {String route = 'oral', double amount = 10}) =>
    DoseRecord(
      doseId: 'd-$drugId-$route',
      drugId: drugId,
      doseAmount: amount,
      timestamp: 1000.0,
      route: route,
    );

void main() {
  group('half_life_apparent parsing', () {
    test('parameters-level flag parses and round-trips', () {
      final drug = _drug(
        id: 'depot_ap',
        parameters: const {
          'half_life': 1320.0,
          'half_life_apparent': true,
          'ka': 0.01,
          'volume_of_distribution': 1.0,
          'bioavailability': 1.0,
        },
      );
      expect(drug.halfLifeApparent, isTrue);
      expect(drug.hasApparentHalfLife, isTrue);
      expect(drug.isHalfLifeApparentForRoute('oral'), isTrue);
      // The bool must not leak into the numeric parameter map.
      expect(drug.parameters.containsKey('half_life_apparent'), isFalse);
      final raw = drug.toRawJson();
      expect((raw['parameters'] as Map)['half_life_apparent'], isTrue);
      final reparsed = DrugRecord.fromRawJson(raw);
      expect(reparsed.halfLifeApparent, isTrue);
    });

    test('route-level flag wins; route half-life override does not inherit',
        () {
      final drug = _drug(
        id: 'progesterone_like',
        parameters: const {
          'half_life': 5.0,
          'ka': 1.0,
          'volume_of_distribution': 1.0,
          'bioavailability': 0.9,
        },
        extra: {
          'route_params': {
            'rectal': {'half_life': 10.0, 'half_life_apparent': true},
            'transdermal': {'half_life': 20.0},
          },
        },
      );
      expect(drug.halfLifeApparent, isFalse);
      expect(drug.isHalfLifeApparentForRoute('rectal'), isTrue);
      // Own half-life stated without the flag: systemic, no inheritance.
      expect(drug.isHalfLifeApparentForRoute('transdermal'), isFalse);
      expect(drug.isHalfLifeApparentForRoute('oral'), isFalse);
      expect(drug.hasApparentHalfLife, isTrue);
      final raw = drug.toRawJson();
      final rectal = (raw['route_params'] as Map)['rectal'] as Map;
      expect(rectal['half_life_apparent'], isTrue);
    });

    test('non-bool flag fails strict parsing', () {
      expect(
        () => _drug(
          id: 'bad_flag',
          parameters: const {
            'half_life': 12.0,
            'half_life_apparent': 'yes',
            'ka': 1.0,
            'volume_of_distribution': 1.0,
          },
        ),
        throwsFormatException,
      );
    });
  });

  group('half_life_apparent semantics', () {
    DrugRecord apparentDrug({required bool apparent}) => _drug(
      id: 'lai_like',
      parameters: {
        'half_life': 100.0,
        if (apparent) 'half_life_apparent': true,
        'ka': 1.0,
        'volume_of_distribution': 1.0,
        'bioavailability': 0.9,
      },
    );

    test('SimulationOutput and snapshot expose the diagnostic', () {
      final drug = apparentDrug(apparent: true);
      final sim = simulatePk(
        doses: [_dose('lai_like')],
        drugsById: {'lai_like': drug},
        weightKg: 70.0,
      ).first;
      expect(sim.halfLifeApparent, isTrue);

      final snapshot = buildPharmacologicalSnapshotAt(
        epochH: 1010.0,
        pkResults: [sim],
        calibrationBands: const {},
        effectSeries: const [],
        toleranceStates: const [],
        allDoses: [_dose('lai_like')],
        resolveDrug: (id) => id == 'lai_like' ? drug : null,
      );
      expect(snapshot.anyHalfLifeApparent, isTrue);
      expect(snapshot.concentrations.single.halfLifeApparent, isTrue);
    });

    test('MAP clearance calibration cannot move an apparent half-life', () {
      // Labs come from a twice-as-fast terminal slope. With a systemic
      // half-life MAP identifies clMultiplier ~2; with an apparent
      // (release-limited) half-life the terminal slope must not be read
      // as clearance, so clMultiplier stays at its prior (1.0) and only
      // the F/V scale absorbs level differences.
      List<LabResult> labsFromTruth() {
        final truth = _drug(
          id: 'lai_like',
          parameters: const {
            'half_life': 50.0,
            'ka': 1.0,
            'volume_of_distribution': 1.0,
            'bioavailability': 0.9,
          },
        );
        final sim = simulatePk(
          doses: [_dose('lai_like')],
          drugsById: {'lai_like': truth},
          weightKg: 70.0,
        ).first;
        return [
          for (final dt in [4.0, 24.0, 72.0, 168.0, 336.0])
            LabResult(
              id: 'lab_$dt',
              timeH: 1000.0 + dt,
              concValue: interpolateConcentration(
                sim.timeH,
                sim.concentrations,
                1000.0 + dt,
              )!,
              unit: 'ng/mL',
              groupId: 'lai_like',
            ),
        ];
      }

      final labs = labsFromTruth();
      final systemic = estimateIndividualPkMap(
        doses: [_dose('lai_like')],
        drugsById: {'lai_like': apparentDrug(apparent: false)},
        weightKg: 70.0,
        groupId: 'lai_like',
        labResults: labs,
      );
      expect(systemic, isNotNull);
      expect(systemic!.clMultiplier, greaterThan(1.3));
      expect(systemic.halfLifeApparent, isFalse);

      final apparent = estimateIndividualPkMap(
        doses: [_dose('lai_like')],
        drugsById: {'lai_like': apparentDrug(apparent: true)},
        weightKg: 70.0,
        groupId: 'lai_like',
        labResults: labs,
      );
      expect(apparent, isNotNull);
      expect(apparent!.clMultiplier, closeTo(1.0, 0.05));
      expect(apparent.halfLifeApparent, isTrue);
      expect(apparent.calibratedOutput!.halfLifeApparent, isTrue);
    });

    test('allometric scaling does not stretch an apparent half-life', () {
      double normalizedLateConc(bool apparent, double weightKg) {
        final drug = _drug(
          id: 'allo_like',
          parameters: {
            'half_life': 24.0,
            if (apparent) 'half_life_apparent': true,
            'ka': 1.0,
            'volume_of_distribution': 1.0,
            'bioavailability': 0.9,
          },
          extra: const {'allometric_weight': true},
        );
        final sim = simulatePk(
          doses: [_dose('allo_like')],
          drugsById: {'allo_like': drug},
          weightKg: weightKg,
        ).first;
        final peak = sim.concentrations.reduce((a, b) => a > b ? a : b);
        final late = interpolateConcentration(
          sim.timeH,
          sim.concentrations,
          1000.0 + 72.0,
        )!;
        return late / peak;
      }

      // Release-limited terminal slope is weight-invariant in shape.
      expect(
        normalizedLateConc(true, 35.0),
        closeTo(normalizedLateConc(true, 140.0), 1e-6),
      );
      // Systemic half-life shape does move with allometric clearance.
      expect(
        (normalizedLateConc(false, 35.0) -
                normalizedLateConc(false, 140.0))
            .abs(),
        greaterThan(0.01),
      );
    });
  });

  group('secondary_ddi_classes', () {
    DdiConfig config() => DdiConfig.fromJson({
      'classes': [
        for (final id in [
          'nnrti',
          'enzyme_inducer',
          'hrt_endocrine',
          'stimulant',
        ])
          {'id': id, 'en': id},
      ],
      'interactions': [
        {
          'a': 'enzyme_inducer',
          'b': 'hrt_endocrine',
          'severity': 'caution',
          'mechanism': 'cyp_metabolic',
          'en': 'Enzyme induction lowers estrogen exposure.',
          'sources': ['FDA'],
          'reviewed_at': '2026-12',
        },
        {
          'a': 'nnrti',
          'b': 'stimulant',
          'severity': 'caution',
          'mechanism': 'cyp_metabolic',
          'en': 'Primary-class rule.',
          'sources': ['FDA'],
          'reviewed_at': '2026-12',
        },
        {
          'a': 'enzyme_inducer',
          'b': 'stimulant',
          'severity': 'unsafe',
          'mechanism': 'cyp_metabolic',
          'en': 'Secondary-class rule.',
          'sources': ['FDA'],
          'reviewed_at': '2026-12',
        },
      ],
    });

    DrugRecord efavirenz() => _drug(
      id: 'journal_efavirenz',
      extra: const {
        'ddi_class': 'nnrti',
        'secondary_ddi_classes': ['enzyme_inducer', 'nnrti', 'enzyme_inducer'],
      },
    );
    DrugRecord estrogen() => _drug(
      id: 'hrt_e2',
      extra: const {'ddi_class': 'hrt_endocrine'},
    );

    test('parsing deduplicates and drops the primary class', () {
      final drug = efavirenz();
      expect(drug.secondaryDdiClasses, ['enzyme_inducer']);
      expect(classifyDrugDdiClasses(drug), ['nnrti', 'enzyme_inducer']);
      expect(
        drug.toRawJson()['secondary_ddi_classes'],
        ['enzyme_inducer'],
      );
    });

    test('secondary enzyme-inducer class triggers against estrogen', () {
      final drugs = {
        'journal_efavirenz': efavirenz(),
        'hrt_e2': estrogen(),
      };
      final warnings = evaluateActiveInteractions(
        [_dose('journal_efavirenz'), _dose('hrt_e2')],
        (id) => drugs[id],
        config: config(),
        nowH: 1001.0,
      );
      expect(warnings, hasLength(1));
      expect(warnings.single.severity, DdiSeverity.caution);
      expect(warnings.single.classA, 'enzyme_inducer');
      expect(warnings.single.classB, 'hrt_endocrine');
    });

    test('primary + secondary matches dedupe to highest severity, one warning',
        () {
      final stimulant = _drug(
        id: 'journal_stimulant_x',
        extra: const {'ddi_class': 'stimulant'},
      );
      final drugs = {
        'journal_efavirenz': efavirenz(),
        'journal_stimulant_x': stimulant,
      };
      final warnings = evaluateActiveInteractions(
        [_dose('journal_efavirenz'), _dose('journal_stimulant_x')],
        (id) => drugs[id],
        config: config(),
        nowH: 1001.0,
      );
      // nnrti×stimulant (caution) and enzyme_inducer×stimulant (unsafe)
      // both match; exactly one warning at the higher severity.
      expect(warnings, hasLength(1));
      expect(warnings.single.severity, DdiSeverity.unsafe);
      expect(warnings.single.classA, 'enzyme_inducer');
    });

    test('candidate evaluation also uses secondary classes', () {
      final drugs = {'hrt_e2': estrogen()};
      final warnings = evaluateCandidateInteractions(
        candidateDrug: efavirenz(),
        candidateTimeH: 1001.0,
        candidateRoute: 'oral',
        candidateDoseMg: 600,
        existingDoses: [_dose('hrt_e2')],
        getDrug: (id) => drugs[id],
        config: config(),
      );
      expect(warnings, hasLength(1));
      expect(warnings.single.classA, 'enzyme_inducer');
    });
  });

  group('alias_of', () {
    DrugRecord canonical() => _drug(id: 'journal_lisdexamfetamine');
    DrugRecord alias() => _drug(
      id: 'journal_vyvanse',
      parameters: const {
        'half_life': 99.0,
        'ka': 1.0,
        'volume_of_distribution': 1.0,
        'bioavailability': 0.9,
      },
      extra: const {'alias_of': 'journal_lisdexamfetamine'},
    );

    test('resolveAlias follows chains, survives cycles and missing targets',
        () {
      final drugs = {
        'journal_lisdexamfetamine': canonical(),
        'journal_vyvanse': alias(),
        'a': _drug(id: 'a', extra: const {'alias_of': 'b'}),
        'b': _drug(id: 'b', extra: const {'alias_of': 'a'}),
        'orphan': _drug(id: 'orphan', extra: const {'alias_of': 'missing'}),
      };
      expect(
        resolveAliasId('journal_vyvanse', drugs),
        'journal_lisdexamfetamine',
      );
      expect(
        resolveAlias('journal_vyvanse', drugs)!.drugId,
        'journal_lisdexamfetamine',
      );
      // Cycle: terminates on a resolvable entry instead of looping.
      expect(resolveAliasId('a', drugs), anyOf('a', 'b'));
      // Missing target: the alias entry itself remains resolvable.
      expect(resolveAliasId('orphan', drugs), 'orphan');
      expect(resolveAlias('nope', drugs), isNull);
      expect(alias().toRawJson()['alias_of'], 'journal_lisdexamfetamine');
    });

    test('engine getDrug follows alias; getDrugExact does not', () {
      final engine = ValenceEngine()
        ..registerDrugRecord(canonical())
        ..registerDrugRecord(alias());
      expect(engine.getDrug('journal_vyvanse')!.drugId,
          'journal_lisdexamfetamine');
      expect(engine.getDrugExact('journal_vyvanse')!.drugId,
          'journal_vyvanse');
      expect(engine.canonicalDrugId('journal_vyvanse'),
          'journal_lisdexamfetamine');
      expect(engine.resolveDrugId('journal_vyvanse'),
          'journal_lisdexamfetamine');
    });

    test('simulatePk merges alias doses into the canonical record', () {
      final drugs = {
        'journal_lisdexamfetamine': canonical(),
        'journal_vyvanse': alias(),
      };
      final viaAlias = simulatePk(
        doses: [_dose('journal_vyvanse')],
        drugsById: drugs,
        weightKg: 70.0,
      ).first;
      final viaCanonical = simulatePk(
        doses: [_dose('journal_lisdexamfetamine')],
        drugsById: drugs,
        weightKg: 70.0,
      ).first;
      expect(viaAlias.groupId, viaCanonical.groupId);
      // Canonical parameters (half-life 12 h), not the alias entry's 99 h.
      expect(
        interpolateConcentration(
          viaAlias.timeH,
          viaAlias.concentrations,
          1024.0,
        ),
        closeTo(
          interpolateConcentration(
            viaCanonical.timeH,
            viaCanonical.concentrations,
            1024.0,
          )!,
          1e-9,
        ),
      );
    });

    test('alias + canonical doses do not DDI-pair with themselves', () {
      final cfg = DdiConfig.fromJson({
        'classes': [
          {'id': 'stimulant', 'en': 'Stimulant'},
        ],
        'interactions': [
          {
            'a': 'stimulant',
            'b': 'stimulant',
            'severity': 'unsafe',
            'en': 'Intra-class rule.',
            'sources': ['FDA'],
            'reviewed_at': '2026-12',
          },
        ],
      });
      final canon = _drug(
        id: 'journal_lisdexamfetamine',
        extra: const {'ddi_class': 'stimulant'},
      );
      final aliasRec = _drug(
        id: 'journal_vyvanse',
        extra: const {
          'ddi_class': 'stimulant',
          'alias_of': 'journal_lisdexamfetamine',
        },
      );
      final drugs = {canon.drugId: canon, aliasRec.drugId: aliasRec};
      final warnings = evaluateActiveInteractions(
        [_dose('journal_vyvanse'), _dose('journal_lisdexamfetamine')],
        (id) => resolveAlias(id, drugs),
        config: cfg,
        nowH: 1001.0,
      );
      expect(warnings, isEmpty);
    });
  });

  group('curated dosage tiers mirror the dataset', () {
    // Records without dataset tiers fall back to the curated table; those
    // values must equal the ValenceDrugDataList tiers for the same drug.
    final expected = <String, (double, double, double, double)>{
      'journal_gabapentin': (300, 600, 1200, 3600),
      'journal_pregabalin': (75, 150, 300, 600),
      'journal_risperidone': (1, 3, 6, 24),
      'journal_tramadol': (50, 100, 200, 400),
      'journal_diphenhydramine': (25, 50, 150, 300),
    };
    for (final entry in expected.entries) {
      test(entry.key, () {
        final tiers = getDosageTiers(_drug(id: entry.key), 'oral')!;
        expect(
          (tiers.light, tiers.common, tiers.strong, tiers.danger),
          entry.value,
        );
      });
    }

    test('risperidone curated fallback keeps daily scope and caps', () {
      final tiers = getDosageTiers(_drug(id: 'journal_risperidone'), 'oral')!;
      expect(tiers.scope, 'daily');
      expect(tiers.maxDaily, 16);
      expect(tiers.maxSingle, 16);
    });
  });
}
