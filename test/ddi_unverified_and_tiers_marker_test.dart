import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

DrugRecord _drug({required String id, Map<String, dynamic>? extra}) =>
    DrugRecord.fromRawJson({
      'drug_id': id,
      'name': id,
      'model_type': 'one_compartment',
      'group_id': id,
      'dose_unit': 'mg',
      'display_unit': 'ng/mL',
      'molecular_weight': 300.0,
      'routes': [
        {'route': 'oral', 'unit': 'mg'},
      ],
      'parameters': const {
        'half_life': 12.0,
        'ka': 1.0,
        'volume_of_distribution': 1.0,
        'bioavailability': 0.9,
      },
      ...?extra,
    });

DoseRecord _dose(String drugId) => DoseRecord(
  doseId: 'd-$drugId',
  drugId: drugId,
  doseAmount: 10,
  timestamp: 1000.0,
  route: 'oral',
);

Map<String, dynamic> _cls(String id) => {
  'id': id,
  'zh_cn': id,
  'zh_tw': id,
  'en': id,
  'ja': id,
  'examples': id,
};

Map<String, dynamic> _rule(
  String a,
  String b,
  String severity,
  List<String> sources, {
  String mechanism = 'other',
}) => {
  'a': a,
  'b': b,
  'severity': severity,
  'mechanism': mechanism,
  'zh_cn': '$a+$b',
  'zh_tw': '$a+$b',
  'en': '$a+$b',
  'ja': '$a+$b',
  'sources': sources,
  'reviewed_at': '2026-12',
};

const _kUnverified =
    'UNVERIFIED: harm-reduction community source; no direct clinical '
    'evidence for this pair/severity';

DdiConfig _config() => DdiConfig.fromJson({
  'version': 2,
  'journal_only_classes': <String>[],
  'classes': [
    _cls('opioid'),
    _cls('dissociative'),
    _cls('ssri'),
    _cls('maoi'),
    _cls('alcohol'),
    _cls('benzodiazepine'),
  ],
  'interactions': [
    // danger, mixed FDA class warning + UNVERIFIED: still alerts.
    _rule('opioid', 'dissociative', 'danger', [
      'FDA Drug Safety Communication 2016-08-31 (CNS depressants)',
      _kUnverified,
    ], mechanism: 'cns_sedation'),
    // unverified-only caution.
    _rule('ssri', 'dissociative', 'caution', [_kUnverified]),
    // fully verified danger.
    _rule(
      'ssri',
      'maoi',
      'danger',
      ['FDA DailyMed SPL'],
      mechanism: 'serotonin_toxicity',
    ),
    // verified caution reachable via a secondary class.
    _rule('ssri', 'alcohol', 'caution', ['FDA DailyMed SPL']),
    _rule('benzodiazepine', 'alcohol', 'lowRisk', ['FDA DailyMed SPL']),
  ],
});

void main() {
  group('DDI UNVERIFIED evidence downgrade', () {
    test('unverified flag derives from sources, severity untouched', () {
      final cfg = _config();
      final mixed = cfg.lookupInteraction('opioid', 'dissociative')!;
      expect(mixed.severity, DdiSeverity.danger);
      expect(mixed.unverified, isTrue);
      expect(mixed.hasVerifiedSource, isTrue);
      expect(mixed.unverifiedOnly, isFalse);
      // Mixed FDA + UNVERIFIED: verified source restores active alert.
      expect(mixed.triggersActiveAlert, isTrue);

      final only = cfg.lookupInteraction('dissociative', 'ssri')!;
      expect(only.unverified, isTrue);
      expect(only.unverifiedOnly, isTrue);
      expect(only.triggersActiveAlert, isFalse);

      final verified = cfg.lookupInteraction('ssri', 'maoi')!;
      expect(verified.unverified, isFalse);
      expect(verified.triggersActiveAlert, isTrue);

      final low = cfg.lookupInteraction('benzodiazepine', 'alcohol')!;
      expect(low.unverified, isFalse);
      expect(low.triggersActiveAlert, isFalse);
    });

    test('lookup/list paths retain unverified rules', () {
      final cfg = _config();
      expect(cfg.lookupInteraction('opioid', 'dissociative'), isNotNull);
      expect(
        cfg
            .visibleInteractions(includeJournal: true)
            .where((i) => i.unverified)
            .length,
        2,
      );
      expect(
        lookupClassInteraction('opioid', 'dissociative', config: cfg),
        isNotNull,
      );
    });

    test('active gate alerts on mixed, skips unverified-only', () {
      final cfg = _config();
      // Mixed FDA + UNVERIFIED danger rule alerts.
      final mixedBest = lookupBestClassInteraction(
        ['opioid'],
        ['dissociative'],
        config: cfg,
      );
      expect(mixedBest, isNotNull);
      expect(mixedBest!.rule.severity, DdiSeverity.danger);
      // Purely-unverified caution rule never alerts.
      expect(
        lookupBestClassInteraction(['ssri'], ['dissociative'], config: cfg),
        isNull,
      );
    });

    test('evaluateActiveInteractions: mixed alerts, unverified-only does not',
        () {
      final cfg = _config();
      final opioid = _drug(id: 'op', extra: {'ddi_class': 'opioid'});
      final dissoc = _drug(id: 'di', extra: {'ddi_class': 'dissociative'});
      final maoi = _drug(id: 'ma', extra: {'ddi_class': 'maoi'});
      final ssri = _drug(id: 'ss', extra: {'ddi_class': 'ssri'});
      final byId = {for (final d in [opioid, dissoc, maoi, ssri]) d.drugId: d};

      final mixedPair = evaluateActiveInteractions(
        [_dose('op'), _dose('di')],
        (id) => byId[id],
        config: cfg,
        nowH: 1001.0,
      );
      expect(mixedPair, hasLength(1));
      expect(mixedPair.single.severity, DdiSeverity.danger);

      final unverifiedOnlyPair = evaluateActiveInteractions(
        [_dose('ss'), _dose('di')],
        (id) => byId[id],
        config: cfg,
        nowH: 1001.0,
      );
      expect(unverifiedOnlyPair, isEmpty);

      final verifiedPair = evaluateActiveInteractions(
        [_dose('ss'), _dose('ma')],
        (id) => byId[id],
        config: cfg,
        nowH: 1001.0,
      );
      expect(verifiedPair, hasLength(1));
      expect(verifiedPair.single.severity, DdiSeverity.danger);
    });

    test('candidate evaluation: mixed alerts, unverified-only skipped', () {
      final cfg = _config();
      final opioid = _drug(id: 'op', extra: {'ddi_class': 'opioid'});
      final ssri = _drug(id: 'ss', extra: {'ddi_class': 'ssri'});
      final dissoc = _drug(id: 'di', extra: {'ddi_class': 'dissociative'});
      final mixedWarnings = evaluateCandidateInteractions(
        candidateDrug: opioid,
        candidateTimeH: 1001.0,
        candidateRoute: 'oral',
        candidateDoseMg: 10,
        existingDoses: [_dose('di')],
        getDrug: (id) => id == 'di' ? dissoc : null,
        config: cfg,
      );
      expect(mixedWarnings, isNotEmpty);

      final pureWarnings = evaluateCandidateInteractions(
        candidateDrug: ssri,
        candidateTimeH: 1001.0,
        candidateRoute: 'oral',
        candidateDoseMg: 10,
        existingDoses: [_dose('di')],
        getDrug: (id) => id == 'di' ? dissoc : null,
        config: cfg,
      );
      expect(pureWarnings, isEmpty);
    });
  });

  group('tiers_not_applicable / tiers_status markers', () {
    test('tiers_not_applicable parses, exposes reason, blocks tiers', () {
      final drug = _drug(
        id: 'inhaled_agent',
        extra: {'tiers_not_applicable': 'inhaled_mac'},
      );
      expect(drug.tiersNotApplicable, 'inhaled_mac');
      expect(drug.tiersUnavailableReason, 'inhaled_mac');
      expect(getDosageTiers(drug, 'oral'), isNull);
      final raw = drug.toRawJson();
      expect(raw['tiers_not_applicable'], 'inhaled_mac');
      expect(
        DrugRecord.fromRawJson(raw).tiersUnavailableReason,
        'inhaled_mac',
      );
    });

    test('tiers_status no_verifiable_data blocks synthesized tiers', () {
      final drug = _drug(
        id: 'obscure_agent',
        extra: {'tiers_status': 'no_verifiable_data'},
      );
      expect(drug.tiersStatus, 'no_verifiable_data');
      expect(drug.tiersUnavailableReason, 'no_verifiable_data');
      expect(getDosageTiers(drug, 'oral'), isNull);
      expect(drug.toRawJson()['tiers_status'], 'no_verifiable_data');
    });

    test('marker wins over the curated fallback table', () {
      final drug = _drug(
        id: 'journal_caffeine',
        extra: {'tiers_not_applicable': 'topical_local'},
      );
      expect(getDosageTiers(drug, 'oral'), isNull);
    });

    test('explicit dosage_tiers win over a stale marker', () {
      final drug = _drug(
        id: 'has_tiers',
        extra: {
          'tiers_not_applicable': 'metabolite_no_dosing',
          'dosage_tiers': {
            'unit': 'mg',
            'light': 5,
            'common': 10,
            'strong': 20,
            'danger': 40,
          },
        },
      );
      expect(drug.tiersUnavailableReason, isNull);
      expect(getDosageTiers(drug, 'oral')?.common, 10);
    });

    test('nested marker, bare true, and unknown status handling', () {
      final nested = _drug(
        id: 'nested_marker',
        extra: {
          'dosage_tiers': {'tiers_not_applicable': 'metabolite_no_dosing'},
        },
      );
      expect(nested.tiersUnavailableReason, 'metabolite_no_dosing');
      expect(getDosageTiers(nested, 'oral'), isNull);

      final bare = _drug(
        id: 'bare_marker',
        extra: {'tiers_not_applicable': true},
      );
      expect(bare.tiersUnavailableReason, 'not_applicable');

      final unknown = _drug(
        id: 'unknown_status',
        extra: {'tiers_status': 'under_review'},
      );
      expect(unknown.tiersStatus, 'under_review');
      expect(unknown.tiersUnavailableReason, isNull);
      // No marker semantics: legacy synthesized tiers still apply.
      expect(getDosageTiers(unknown, 'oral'), isNotNull);
    });

    test('strict parsing rejects non-string marker values', () {
      expect(
        () => _drug(id: 'bad_marker', extra: {'tiers_not_applicable': 42}),
        throwsFormatException,
      );
    });
  });
}
