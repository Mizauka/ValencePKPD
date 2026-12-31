import 'dart:math' as math;

import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

DrugRecord _drug({
  required String id,
  String modelType = 'one_compartment',
  String displayUnit = 'ng/mL',
  Map<String, double> parameters = const {
    'half_life': 6.0,
    'ka': 1.0,
    'volume_of_distribution': 1.0,
    'bioavailability': 0.9,
  },
  Map<String, dynamic>? extra,
  List<Map<String, String>> routes = const [
    {'route': 'oral', 'unit': 'mg'},
  ],
}) => DrugRecord.fromRawJson({
  'drug_id': id,
  'name': id,
  'model_type': modelType,
  'group_id': id,
  'dose_unit': 'mg',
  'display_unit': displayUnit,
  'molecular_weight': 300.0,
  'routes': routes,
  'parameters': parameters,
  ...?extra,
});

DoseRecord _dose(
  String drugId, {
  double amount = 10.0,
  String route = 'oral',
  double timestamp = 1000.0,
  DoseExtras? extras,
}) => DoseRecord(
  doseId: 'd-$drugId-$timestamp',
  drugId: drugId,
  doseAmount: amount,
  timestamp: timestamp,
  route: route,
  extras: extras,
);

double _peak(SimulationOutput out) =>
    out.concentrations.fold(0.0, (a, b) => math.max(a, b));

void main() {
  group('1. Dose units are strict (no silent mg fallback)', () {
    test('known units convert exactly', () {
      expect(doseToMg(500, 'µg'), closeTo(0.5, 1e-12));
      expect(doseToMg(2, 'g'), closeTo(2000, 1e-9));
      expect(doseToMg(10, 'mg THC'), closeTo(10, 1e-12));
      expect(doseToMg(100, 'mg/day'), closeTo(100, 1e-12));
      expect(doseToMg(100, 'µg/day'), closeTo(0.1, 1e-12));
      expect(mgToDoseUnit(0.5, 'µg'), closeTo(500, 1e-9));
      expect(mgToDoseUnit(2000, 'g'), closeTo(2, 1e-12));
    });

    test('rate units need a duration, then convert as rate x time', () {
      expect(() => doseToMg(25, 'µg/h'), throwsArgumentError);
      expect(() => mgToDoseUnit(1.8, 'µg/h'), throwsArgumentError);
      // 25 µg/h patch worn 72 h delivers 1.8 mg.
      expect(doseToMg(25, 'µg/h', durationH: 72), closeTo(1.8, 1e-9));
      expect(mgToDoseUnit(1.8, 'µg/h', durationH: 72), closeTo(25, 1e-9));
      expect(isDoseRateUnit('µg/h'), isTrue);
      expect(isDailyDoseUnit('mg/day'), isTrue);
    });

    test('IU needs drug-specific potency', () {
      expect(() => doseToMg(5, 'IU'), throwsArgumentError);
      expect(
        doseToMg(5, 'IU', iuPotencyMgPerIu: 0.0017),
        closeTo(0.0085, 1e-12),
      );
      expect(
        mgToDoseUnit(0.0085, 'IU', iuPotencyMgPerIu: 0.0017),
        closeTo(5, 1e-9),
      );
    });

    test('unknown / empty units throw; try-variants return null', () {
      expect(() => doseToMg(175, 'seeds'), throwsArgumentError);
      expect(() => doseToMg(10, ''), throwsArgumentError);
      expect(() => doseToMg(10, 'mgg'), throwsArgumentError);
      expect(() => mgToDoseUnit(10, 'seeds'), throwsArgumentError);
      expect(tryDoseToMg(175, 'seeds'), isNull);
      expect(tryMgToDoseUnit(10, 'IU'), isNull);
      expect(tryDoseToMg(500, 'µg'), closeTo(0.5, 1e-12));
    });

    test('route equivalence falls back instead of throwing on µg/h tiers', () {
      final fentanyl = _drug(
        id: 'fent_like',
        extra: {
          'dosage_tiers': {
            'unit': 'µg',
            'light': 10,
            'common': 25,
            'strong': 50,
            'danger': 100,
            'routes': {
              'transdermal': {
                'unit': 'µg/h',
                'light': 12,
                'common': 25,
                'strong': 50,
                'danger': 100,
              },
            },
          },
        },
        routes: const [
          {'route': 'oral', 'unit': 'µg'},
          {'route': 'transdermal', 'unit': 'µg/h'},
        ],
      );
      final factor = resolveRouteEquivalenceFactor(
        fentanyl,
        fromRoute: 'transdermal',
        toRoute: 'oral',
      );
      expect(factor.isFinite, isTrue);
      expect(factor, greaterThan(0));
    });
  });

  group('2. MAP clearance scaling residuals', () {
    test('scaleDrugClearance scales vmax/beta/metabolite, keeps markers', () {
      final drug = _drug(
        id: 'map_scale',
        modelType: 'widmark_bac',
        parameters: const {
          'half_life': 12.0,
          'ka': 1.0,
          'volume_of_distribution': 1.0,
          'bioavailability': 0.9,
          'widmark_vmax_mg_dl_h': 15.0,
          'widmark_km_mg_dl': 5.0,
          'beta': 0.02,
          'k10': 0.05,
        },
        extra: {
          'tiers_not_applicable': 'inhaled_mac',
          'tiers_status': 'no_verifiable_data',
          'vd_basis': 'vd_over_f',
          'estimated_pk': {'half_life': true},
          'active_metabolite': {
            'name': 'met',
            'formation_frac': 0.5,
            'half_life': 20.0,
            'volume_of_distribution': 1.0,
          },
        },
      );
      final scaled = scaleDrugClearance(drug, 2.0);
      expect(scaled.parameters['widmark_vmax_mg_dl_h'], closeTo(30, 1e-9));
      expect(scaled.parameters['widmark_km_mg_dl'], closeTo(5, 1e-9));
      // beta scales even though k10 is present (bi-exponential path).
      expect(scaled.parameters['beta'], closeTo(0.04, 1e-12));
      expect(scaled.parameters['half_life'], closeTo(6, 1e-9));
      expect(scaled.activeMetabolite!.halfLife, closeTo(10, 1e-9));
      expect(scaled.tiersNotApplicable, 'inhaled_mac');
      expect(scaled.tiersStatus, 'no_verifiable_data');
      expect(scaled.tiersUnavailableReason, 'inhaled_mac');
      expect(scaled.vdBasis, VdBasis.vdOverF);
      expect(scaled.isPkParameterEstimated('half_life'), isTrue);
      expect(getDosageTiers(scaled, 'oral'), isNull);
    });

    test('gel/sublingual/patch derive ke from half_life, not 0.41', () {
      // half_life 24 h, no k_clear: tail at +72 h must still be
      // substantial; the old 0.41/h default (t1/2 1.7 h) erased it.
      final gel = _drug(
        id: 'gel_hl',
        parameters: const {
          'half_life': 24.0,
          'ka': 0.5,
          'gel_arm': 0.5,
          'volume_of_distribution': 1.0,
          'bioavailability': 0.5,
        },
        routes: const [
          {'route': 'gel', 'unit': 'mg'},
        ],
      );
      final gelOut = simulatePk(
        doses: [_dose('gel_hl', route: 'gel')],
        drugsById: {'gel_hl': gel},
        weightKg: 70,
      ).first;
      final gelTail = interpolateConcentration(
        gelOut.timeH,
        gelOut.concentrations,
        1072,
      )!;
      expect(gelTail / _peak(gelOut), greaterThan(0.05));

      final patch = _drug(
        id: 'patch_hl',
        modelType: 'zero_order_patch',
        parameters: const {
          'half_life': 24.0,
          'ka': 0.5,
          'k_skin': 0.0,
          'volume_of_distribution': 1.0,
          'bioavailability': 0.9,
        },
        routes: const [
          {'route': 'patchapply', 'unit': 'mg'},
        ],
      );
      final patchOut = simulatePk(
        doses: [
          _dose(
            'patch_hl',
            route: 'patchapply',
            amount: 0,
            extras: const DoseExtras(releaseRateUgDay: 100, patchWearH: 24),
          ),
        ],
        drugsById: {'patch_hl': patch},
        weightKg: 70,
      ).first;
      final patchTail = interpolateConcentration(
        patchOut.timeH,
        patchOut.concentrations,
        1000 + 24 + 48,
      )!;
      expect(patchTail / _peak(patchOut), greaterThan(0.05));

      final sl = _drug(
        id: 'sl_hl',
        parameters: const {
          'half_life': 24.0,
          'ka': 1.0,
          'oral_ka': 0.32,
          'volume_of_distribution': 1.0,
          'bioavailability': 0.9,
        },
        extra: {
          'route_params': {
            'sublingual': {'sublingual_dual': 1},
          },
        },
        routes: const [
          {'route': 'sublingual', 'unit': 'mg'},
        ],
      );
      final slOut = simulatePk(
        doses: [_dose('sl_hl', route: 'sublingual')],
        drugsById: {'sl_hl': sl},
        weightKg: 70,
      ).first;
      final slTail = interpolateConcentration(
        slOut.timeH,
        slOut.concentrations,
        1072,
      )!;
      expect(slTail / _peak(slOut), greaterThan(0.02));
    });

    test('two-compartment record stating only beta reads beta', () {
      final params = createTwoCompartment(const {
        'ka': 1.0,
        'k12': 0.1,
        'k21': 0.04,
        'beta': 0.02,
        'bioavailability': 0.9,
      });
      expect(params.beta, closeTo(0.02, 1e-9));
      expect(params.betaTargetUnreachable, isFalse);
      expect(params.betaTargetNearSingular, isFalse);
    });
  });

  group('3. EC50 multiplier cap matches ODE R floor', () {
    test('cap is 100x, R=0.017 gives ~58.8x', () {
      SubstanceToleranceState state(double tolerance) =>
          SubstanceToleranceState(
            drugId: 'x',
            name: 'x',
            groupId: 'x',
            profile: const ToleranceProfile(
              halfDays: 5,
              zeroDays: 10,
              halfRangeDays: (3, 7),
              zeroRangeDays: (7, 14),
              buildSpeed: ToleranceBuildSpeed.fewDays,
              kDown: 0.05,
            ),
            segments: const [],
            curveTimeH: const [],
            receptorR: const [],
            toleranceCurve: const [],
            currentTolerance: tolerance,
            peakTolerance: tolerance,
            lastDoseTimeH: 0,
            crossTolerantDrugNames: const [],
          );
      expect(state(1.0).ec50Multiplier, closeTo(100, 1e-9));
      expect(state(0.983).ec50Multiplier, closeTo(1 / 0.017, 0.1));
      expect(state(0.0).ec50Multiplier, closeTo(1, 1e-12));
      // Hill effect uses the same floor.
      expect(
        evalHillEffect(1.0, 1.0, receptorR: 0.01),
        lessThan(evalHillEffect(1.0, 1.0, receptorR: 0.05)),
      );
    });
  });

  group('4. Tiers scope/maxSingle/dangerSingle/maxDaily judgement', () {
    const dailyTiers = DosageTiers(
      unit: 'mg',
      light: 300,
      common: 900,
      strong: 1200,
      danger: 2700,
      scope: 'daily',
      maxDaily: 1800,
      maxSingle: 300,
      dangerSingle: 900,
    );
    const singleTiers = DosageTiers(
      unit: 'mg',
      light: 10,
      common: 25,
      strong: 50,
      danger: 100,
      maxDaily: 100,
      maxSingle: 50,
      dangerSingle: 80,
    );

    test('daily scope: single judged vs max_single, total vs daily tiers', () {
      // Whole day's common taken as one 300 mg single = max_single.
      final eval = evaluateDoseLoad(
        singleAmount: 300,
        dailyAmount: 900,
        tiers: dailyTiers,
      );
      expect(eval.dailyTier, DoseSeverityTier.common);
      expect(eval.exceedsMaxSingle, isTrue);
      expect(eval.tier, DoseSeverityTier.strong);

      final danger = evaluateDoseLoad(
        singleAmount: 900,
        dailyAmount: 900,
        tiers: dailyTiers,
      );
      expect(danger.exceedsDangerSingle, isTrue);
      expect(danger.tier, DoseSeverityTier.danger);

      // evaluateDoseSeverity on daily tiers judges a daily total.
      expect(
        evaluateDoseSeverity(900, dailyTiers).tier,
        DoseSeverityTier.common,
      );
    });

    test('single scope: 24h total judged vs max_daily', () {
      final eval = evaluateDoseLoad(
        singleAmount: 25,
        dailyAmount: 150,
        tiers: singleTiers,
      );
      expect(eval.singleTier, DoseSeverityTier.common);
      expect(eval.exceedsMaxDaily, isTrue);
      expect(eval.tier, DoseSeverityTier.strong);

      final dangerSingle = evaluateDoseLoad(
        singleAmount: 80,
        dailyAmount: 80,
        tiers: singleTiers,
      );
      expect(dangerSingle.tier, DoseSeverityTier.danger);
      expect(dangerSingle.exceedsDangerSingle, isTrue);
    });

    test('EC50 anchor for daily scope is steady-state average', () {
      final drug = _drug(
        id: 'daily_ec50',
        parameters: const {
          'half_life': 12.0,
          'ka': 1.0,
          'volume_of_distribution': 1.0,
          'bioavailability': 0.9,
        },
        extra: {
          'dosage_tiers': {
            'unit': 'mg',
            'light': 50,
            'common': 100,
            'strong': 200,
            'danger': 400,
            'scope': 'daily',
            'max_daily': 200,
          },
        },
      );
      const pk = SimulationOutput(
        timeH: [0.0, 1.0],
        concentrations: [0.0, 100.0],
        drugName: 'daily_ec50',
        groupId: 'daily_ec50',
        displayUnit: 'ng/mL',
        molecularWeight: 300,
      );
      final detailed = estimateSubstanceEc50Detailed(
        drug: drug,
        pk: pk,
        weightKg: 70,
      );
      expect(detailed.anchor, Ec50Anchor.dailySteadyStateAverage);
      // Css,avg = F*(100/24) / (ke*Vd) in ng/mL:
      final ke = math.ln2 / 12;
      final expected = 0.9 * 100 / (24 * ke * 70 * 1000) * 1e6;
      expect(detailed.ec50, closeTo(expected, expected * 0.01));
    });

    test('EC50 anchor falls back for IU tiers without potency', () {
      final drug = _drug(
        id: 'iu_ec50',
        extra: {
          'dosage_tiers': {
            'unit': 'IU',
            'light': 1,
            'common': 5,
            'strong': 10,
            'danger': 20,
            'scope': 'single',
          },
        },
      );
      const pk = SimulationOutput(
        timeH: [0.0, 1.0],
        concentrations: [0.0, 100.0],
        drugName: 'iu_ec50',
        groupId: 'iu_ec50',
        displayUnit: 'ng/mL',
        molecularWeight: 300,
      );
      final detailed = estimateSubstanceEc50Detailed(
        drug: drug,
        pk: pk,
        weightKg: 70,
      );
      expect(detailed.anchor, Ec50Anchor.pkPeakFallback);
      expect(detailed.ec50, closeTo(55, 1e-9));
    });
  });

  group('5. UNVERIFIED whitelist', () {
    DdiInteraction rule(List<String> sources) => DdiInteraction(
      a: 'a',
      b: 'b',
      severity: DdiSeverity.danger,
      zhCn: '',
      zhTw: '',
      en: '',
      ja: '',
      sources: sources,
    );

    test('empty / arbitrary sources are unverified-only', () {
      expect(rule(const []).unverifiedOnly, isTrue);
      expect(rule(const []).triggersActiveAlert, isFalse);
      expect(rule(const ['some blog']).unverifiedOnly, isTrue);
      expect(rule(const ['my blog citing FDA']).unverifiedOnly, isTrue);
      expect(rule(const ['trust me']).hasVerifiedSource, isFalse);
    });

    test('whitelisted markers verify', () {
      for (final src in [
        'FDA DailyMed SPL: Valium (diazepam)',
        'EMA SmPC: estradiol',
        'WHO Guidelines on community management (2014)',
        'CredibleMeds QTdrugs List (AZCERT)',
        'Boyer & Shannon, N Engl J Med 2005',
        'Boustani et al., Aging Health 2008',
        'doi:10.1056/NEJMra041867',
        'label: carbamazepine',
      ]) {
        expect(isVerifiedDdiSource(src), isTrue, reason: src);
        expect(rule([src]).triggersActiveAlert, isTrue, reason: src);
      }
      // UNVERIFIED marker never verifies, mixed still alerts.
      expect(
        isVerifiedDdiSource('UNVERIFIED: FDA mentioned in passing'),
        isFalse,
      );
      final mixed = rule(const [
        'UNVERIFIED: community source',
        'FDA DailyMed SPL',
      ]);
      expect(mixed.unverified, isTrue);
      expect(mixed.unverifiedOnly, isFalse);
      expect(mixed.triggersActiveAlert, isTrue);
    });
  });

  group('6. Secondary classes keep multiple mechanisms', () {
    DdiConfig config() => DdiConfig.fromJson({
      'classes': [
        for (final id in ['opioid', 'benzodiazepine', 'qt_prolonging', 'ssri'])
          {
            'id': id,
            'zh_cn': id,
            'zh_tw': id,
            'en': id,
            'ja': id,
            'examples': id,
          },
      ],
      'interactions': [
        {
          'a': 'opioid',
          'b': 'benzodiazepine',
          'severity': 'danger',
          'mechanism': 'cns_sedation',
          'dose_weighted': true,
          'zh_cn': 'sed',
          'zh_tw': 'sed',
          'en': 'sed',
          'ja': 'sed',
          'sources': ['FDA DailyMed SPL'],
          'reviewed_at': '2026-12',
        },
        {
          'a': 'qt_prolonging',
          'b': 'benzodiazepine',
          'severity': 'caution',
          'mechanism': 'qt_prolongation',
          'zh_cn': 'qt',
          'zh_tw': 'qt',
          'en': 'qt',
          'ja': 'qt',
          'sources': ['CredibleMeds QTdrugs List'],
          'reviewed_at': '2026-12',
        },
        {
          'a': 'ssri',
          'b': 'benzodiazepine',
          'severity': 'caution',
          'mechanism': 'cns_sedation',
          'zh_cn': 'sed2',
          'zh_tw': 'sed2',
          'en': 'sed2',
          'ja': 'sed2',
          'sources': ['FDA DailyMed SPL'],
          'reviewed_at': '2026-12',
        },
      ],
    });

    test('lookupClassInteractions retains distinct mechanisms', () {
      final matches = lookupClassInteractions(
        ['opioid', 'qt_prolonging', 'ssri'],
        ['benzodiazepine'],
        config: config(),
      );
      // cns_sedation collapses to the danger rule; qt is retained.
      expect(matches, hasLength(2));
      expect(matches.first.rule.mechanism, 'cns_sedation');
      expect(matches.first.rule.severity, DdiSeverity.danger);
      expect(matches.last.rule.mechanism, 'qt_prolongation');
    });

    test('active evaluation emits both mechanism warnings', () {
      final a = _drug(
        id: 'multi_a',
        extra: {
          'ddi_class': 'opioid',
          'secondary_ddi_classes': ['qt_prolonging'],
        },
      );
      final b = _drug(id: 'multi_b', extra: {'ddi_class': 'benzodiazepine'});
      final warnings = evaluateActiveInteractions(
        [_dose('multi_a'), _dose('multi_b')],
        (id) => {'multi_a': a, 'multi_b': b}[id],
        config: config(),
        nowH: 1001,
      );
      final mechanisms = warnings.map((w) => w.mechanism).toSet();
      expect(mechanisms, containsAll(['cns_sedation', 'qt_prolongation']));
      // Unique ids per mechanism; participants carry secondary classes.
      expect(warnings.map((w) => w.id).toSet(), hasLength(warnings.length));
      expect(
        warnings.first.participants.first.ddiClasses,
        contains('qt_prolonging'),
      );
    });
  });

  group('7. Two-compartment near-singular boundary', () {
    test('k21 barely above betaTarget clamps k10 and flags', () {
      // betaTarget = ln2/69.3 = 0.01, k21 = 0.0101: exact k10 ~ 10/h.
      final params = createTwoCompartment(const {
        'half_life': 69.3147,
        'ka': 1.0,
        'k12': 0.1,
        'k21': 0.0101,
        'bioavailability': 0.9,
      });
      expect(params.betaTargetNearSingular, isTrue);
      expect(params.betaTargetUnreachable, isFalse);
      expect(params.isOneCompDegenerate, isFalse);
      // Clamped terminal rate 0.9*k21, not the singular derivation.
      expect(params.beta, closeTo(0.9 * 0.0101, 1e-6));
      // AUC (amount integral / dose) stays finite and substantial:
      // exact derivation would give ~F/k10 = 0.09 h.
      var auc = 0.0;
      for (var t = 0.0; t < 2000; t += 0.5) {
        auc += twoCompartmentAmount(t, 10, params) * 0.5;
      }
      expect(auc / 10, greaterThan(0.5));
    });

    test('diagnostic propagates simulatePk -> snapshot', () {
      final drug = _drug(
        id: 'tc_near',
        modelType: 'two_compartment',
        parameters: const {
          'half_life': 69.3147,
          'ka': 1.0,
          'k12': 0.1,
          'k21': 0.0101,
          'volume_of_distribution': 1.0,
          'bioavailability': 0.9,
        },
      );
      final out = simulatePk(
        doses: [_dose('tc_near')],
        drugsById: {'tc_near': drug},
        weightKg: 70,
      ).first;
      expect(out.betaTargetNearSingular, isTrue);
      expect(out.betaTargetUnreachable, isFalse);
      final snap = buildPharmacologicalSnapshotAt(
        epochH: 1002,
        pkResults: [out],
        calibrationBands: const {},
        effectSeries: const [],
        toleranceStates: const [],
        allDoses: const [],
        resolveDrug: (_) => null,
      );
      expect(snap.concentrations.single.betaTargetNearSingular, isTrue);
      expect(snap.anyBetaTargetNearSingular, isTrue);
    });
  });

  group('8. vd_basis', () {
    test('parses aliases, route override, strict unknown', () {
      final drug = _drug(
        id: 'vd1',
        extra: {
          'vd_basis': 'Vd/F',
          'route_params': {
            'oral': {'vd_basis': 'vss'},
          },
        },
      );
      expect(drug.vdBasis, VdBasis.vdOverF);
      expect(drug.vdBasisForRoute('oral'), VdBasis.vss);
      expect(drug.vdBasisForRoute('iv'), VdBasis.vdOverF);
      expect(drug.toRawJson()['vd_basis'], 'vd_over_f');
      expect(
        () => _drug(id: 'vd_bad', extra: {'vd_basis': 'banana'}),
        throwsFormatException,
      );
    });

    test('Vd/F restores true Vd so F is not counted twice', () {
      // Stated apparent Vd/F = 2 L/kg with F = 0.5 -> true Vd 1 L/kg.
      // Peak must equal a drug stating true Vd = 1 directly, and be
      // 2x a drug stating Vd = 2 as a true volume.
      Map<String, double> params(double vd) => {
        'half_life': 6.0,
        'ka': 1.0,
        'volume_of_distribution': vd,
        'bioavailability': 0.5,
      };
      final apparent = _drug(
        id: 'vd_app',
        parameters: params(2.0),
        extra: {'vd_basis': 'vd_over_f'},
      );
      final trueVd = _drug(id: 'vd_true', parameters: params(1.0));
      final statedAsTrue = _drug(id: 'vd_stated', parameters: params(2.0));
      double peakOf(DrugRecord d) => _peak(
        simulatePk(
          doses: [_dose(d.drugId)],
          drugsById: {d.drugId: d},
          weightKg: 70,
        ).first,
      );
      expect(apparent.effectiveVdPerKg(), closeTo(1.0, 1e-12));
      expect(peakOf(apparent), closeTo(peakOf(trueVd), peakOf(trueVd) * 0.01));
      expect(
        peakOf(apparent),
        closeTo(2 * peakOf(statedAsTrue), peakOf(apparent) * 0.01),
      );
      // No basis: unchanged legacy behaviour.
      expect(statedAsTrue.effectiveVdPerKg(), closeTo(2.0, 1e-12));
      expect(statedAsTrue.vdBasis, isNull);
    });
  });

  group('9. estimated_pk per-parameter', () {
    test('map / list / nested / legacy bool all parse', () {
      final map = _drug(
        id: 'est_map',
        extra: {
          'estimated_pk': {'half_life': true, 'ka': false},
        },
      );
      expect(map.estimatedPk, isTrue);
      expect(map.isPkParameterEstimated('half_life'), isTrue);
      expect(map.isPkParameterEstimated('ka'), isFalse);
      expect(map.toRawJson()['estimated_pk'], {'half_life': true});
      expect(
        DrugRecord.fromRawJson(map.toRawJson())
            .isPkParameterEstimated('half_life'),
        isTrue,
      );

      final list = _drug(
        id: 'est_list',
        extra: {
          'estimated_parameters': ['ka', 'volume_of_distribution'],
        },
      );
      expect(list.isPkParameterEstimated('ka'), isTrue);
      expect(list.isPkParameterEstimated('half_life'), isFalse);

      final legacy = _drug(id: 'est_legacy', extra: {'estimated_pk': true});
      expect(legacy.estimatedPk, isTrue);
      expect(legacy.isPkParameterEstimated('anything'), isTrue);
      expect(legacy.toRawJson()['estimated_pk'], isTrue);

      final none = _drug(id: 'est_none');
      expect(none.estimatedPk, isFalse);
      expect(none.estimatedPkParameters, isEmpty);

      expect(
        () => _drug(id: 'est_bad', extra: {'estimated_pk': 'yes'}),
        throwsFormatException,
      );
    });
  });
}
