import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

DdiConfig _v2DdiConfig() => DdiConfig.fromJson({
  'version': 2,
  'journal_only_classes': ['dxm', 'psychedelic', 'opioid'],
  'classes': [
    {
      'id': 'alcohol',
      'zh_cn': '酒精 (乙醇)',
      'zh_tw': '酒精 (乙醇)',
      'en': 'Alcohol',
      'ja': 'アルコール',
      'examples': 'Ethanol',
    },
    {
      'id': 'alcohol_ghb',
      'zh_cn': 'GHB / 巴比妥',
      'zh_tw': 'GHB / 巴比妥',
      'en': 'GHB / Barbiturates',
      'ja': 'GHB',
      'examples': 'GHB',
    },
    {
      'id': 'benzodiazepine',
      'zh_cn': '苯二氮䓬',
      'zh_tw': '苯二氮䓬',
      'en': 'Benzodiazepine',
      'ja': 'ベンゾジアゼピン',
      'examples': 'Alprazolam',
    },
    {
      'id': 'lithium',
      'zh_cn': '锂盐',
      'zh_tw': '鋰鹽',
      'en': 'Lithium',
      'ja': 'リチウム',
      'examples': 'Lithium',
    },
    {
      'id': 'mood_stabilizer_anticonvulsant',
      'zh_cn': '抗癫痫 / 心境稳定剂',
      'zh_tw': '抗癲癇 / 心境穩定劑',
      'en': 'Mood Stabilizers',
      'ja': '気分安定薬',
      'examples': 'Valproate',
    },
    {
      'id': 'sedating_antidepressant',
      'zh_cn': '镇静性抗抑郁药',
      'zh_tw': '鎮靜性抗抑鬱藥',
      'en': 'Sedating Antidepressants',
      'ja': '鎮静系抗うつ薬',
      'examples': 'Trazodone',
    },
    {
      'id': 'antipsychotic',
      'zh_cn': '抗精神病药',
      'zh_tw': '抗精神病藥',
      'en': 'Antipsychotic',
      'ja': '抗精神病薬',
      'examples': 'Risperidone',
    },
    {
      'id': 'ssri',
      'zh_cn': 'SSRI',
      'zh_tw': 'SSRI',
      'en': 'SSRI',
      'ja': 'SSRI',
      'examples': 'Sertraline',
    },
    {
      'id': 'maoi',
      'zh_cn': 'MAOI',
      'zh_tw': 'MAOI',
      'en': 'MAOI',
      'ja': 'MAOI',
      'examples': 'Moclobemide',
    },
    {
      'id': 'dxm',
      'zh_cn': '右美沙芬',
      'zh_tw': '右美沙芬',
      'en': 'DXM',
      'ja': 'DXM',
      'examples': 'DXM',
    },
    {
      'id': 'psychedelic',
      'zh_cn': '致幻剂',
      'zh_tw': '致幻劑',
      'en': 'Psychedelic',
      'ja': 'サイケデリックス',
      'examples': 'LSD',
    },
    {
      'id': 'opioid',
      'zh_cn': '阿片类',
      'zh_tw': '阿片類',
      'en': 'Opioid',
      'ja': 'オピオイド',
      'examples': 'Morphine',
    },
  ],
  'interactions': [
    {
      'a': 'benzodiazepine',
      'b': 'alcohol',
      'severity': 'danger',
      'mechanism': 'cns_sedation',
      'dose_weighted': true,
      'high_lethality_pair': true,
      'zh_cn': '苯二氮䓬与酒精协同抑制呼吸。',
      'zh_tw': '苯二氮䓬與酒精協同抑制呼吸。',
      'en': 'BZD + Alcohol respiratory depression.',
      'ja': 'BZD + アルコール呼吸抑制。',
      'sources': ['FDA'],
      'reviewed_at': '2026-12',
    },
    {
      'a': 'antipsychotic',
      'b': 'alcohol',
      'severity': 'unsafe',
      'mechanism': 'cns_sedation',
      'dose_weighted': true,
      'zh_cn': '饮酒加重抗精神病药嗜睡与低血压。',
      'zh_tw': '飲酒加重抗精神病藥嗜睡與低血壓。',
      'en': 'Alcohol compounds antipsychotic sedation.',
      'ja': '飲酒により鎮静増強。',
      'sources': ['FDA'],
      'reviewed_at': '2026-12',
    },
    {
      'a': 'mood_stabilizer_anticonvulsant',
      'b': 'alcohol',
      'severity': 'unsafe',
      'mechanism': 'cns_sedation',
      'dose_weighted': true,
      'zh_cn': '饮酒加重丙戊酸镇静。',
      'zh_tw': '飲酒加重丙戊酸鎮靜。',
      'en': 'Alcohol compounds valproate sedation.',
      'ja': '飲酒によりバルプロ酸鎮静増強。',
      'sources': ['FDA'],
      'reviewed_at': '2026-12',
    },
    {
      'a': 'lithium',
      'b': 'alcohol',
      'severity': 'caution',
      'mechanism': 'lithium_toxicity',
      'dose_weighted': false,
      'zh_cn': '饮酒引起的脱水可能升高血锂浓度。',
      'zh_tw': '飲酒引起的脫水可能升高血鋰濃度。',
      'en': 'Alcohol dehydration can elevate serum lithium.',
      'ja': '飲酒による脱水で血中リチウム上昇。',
      'sources': ['FDA'],
      'reviewed_at': '2026-12',
    },
    {
      'a': 'lithium',
      'b': 'mood_stabilizer_anticonvulsant',
      'severity': 'lowRisk',
      'mechanism': 'lithium_toxicity',
      'dose_weighted': false,
      'zh_cn': '双相常用联合方案，常规监测即可。',
      'zh_tw': '雙相常用聯合方案，常規監測即可。',
      'en': 'Standard bipolar combo.',
      'ja': '一般的な双極性障害併用。',
      'sources': ['CANMAT'],
      'reviewed_at': '2026-12',
    },
    {
      'a': 'lithium',
      'b': 'sedating_antidepressant',
      'severity': 'lowRisk',
      'mechanism': 'serotonin_toxicity',
      'dose_weighted': false,
      'zh_cn': '低剂量联用耐受良好。',
      'zh_tw': '低劑量聯用耐受良好。',
      'en': 'Well tolerated at low doses.',
      'ja': '低用量で忍容良好。',
      'sources': ['Stockley'],
      'reviewed_at': '2026-12',
    },
    {
      'a': 'antipsychotic',
      'b': 'benzodiazepine',
      'severity': 'caution',
      'mechanism': 'cns_sedation',
      'dose_weighted': true,
      'zh_cn': '常规剂量下留意嗜睡与体位性低血压。',
      'zh_tw': '常規劑量下留意嗜睡與體位性低血壓。',
      'en': 'Additive drowsiness at routine doses.',
      'ja': '眠気と起立性低血圧に留意。',
      'sources': ['FDA'],
      'reviewed_at': '2026-12',
    },
    {
      'a': 'antipsychotic',
      'b': 'mood_stabilizer_anticonvulsant',
      'severity': 'caution',
      'mechanism': 'cns_sedation',
      'dose_weighted': true,
      'zh_cn': '常用双相方案，留意嗜睡。',
      'zh_tw': '常用雙相方案，留意嗜睡。',
      'en': 'Common bipolar regimen.',
      'ja': '一般的な双極性障害併用。',
      'sources': ['CANMAT'],
      'reviewed_at': '2026-12',
    },
    {
      'a': 'antipsychotic',
      'b': 'sedating_antidepressant',
      'severity': 'caution',
      'mechanism': 'cns_sedation',
      'dose_weighted': true,
      'zh_cn': '留意嗜睡与体位性低血压。',
      'zh_tw': '留意嗜睡與體位性低血壓。',
      'en': 'Watch for drowsiness and orthostatic hypotension.',
      'ja': '眠気と立ちくらみに留意。',
      'sources': ['FDA'],
      'reviewed_at': '2026-12',
    },
    {
      'a': 'benzodiazepine',
      'b': 'mood_stabilizer_anticonvulsant',
      'severity': 'caution',
      'mechanism': 'cns_sedation',
      'dose_weighted': true,
      'zh_cn': '常规剂量轻度叠加嗜睡。',
      'zh_tw': '常規劑量輕度疊加嗜睡。',
      'en': 'Mild additive drowsiness.',
      'ja': '軽度の眠気重複。',
      'sources': ['FDA'],
      'reviewed_at': '2026-12',
    },
    {
      'a': 'benzodiazepine',
      'b': 'sedating_antidepressant',
      'severity': 'caution',
      'mechanism': 'cns_sedation',
      'dose_weighted': true,
      'zh_cn': '睡前常规低剂量留意嗜睡与体位性低血压。',
      'zh_tw': '睡前常規低劑量留意嗜睡與體位性低血壓。',
      'en': 'Bedtime additive drowsiness.',
      'ja': '就寝前併用の眠気に留意。',
      'sources': ['FDA'],
      'reviewed_at': '2026-12',
    },
    {
      'a': 'mood_stabilizer_anticonvulsant',
      'b': 'sedating_antidepressant',
      'severity': 'caution',
      'mechanism': 'cns_sedation',
      'dose_weighted': true,
      'zh_cn': '常规剂量多可耐受，留意轻度嗜睡。',
      'zh_tw': '常規劑量多可耐受，留意輕度嗜睡。',
      'en': 'Mild drowsiness.',
      'ja': '軽度の眠気。',
      'sources': ['FDA'],
      'reviewed_at': '2026-12',
    },
    {
      'a': 'dxm',
      'b': 'ssri',
      'severity': 'danger',
      'mechanism': 'serotonin_toxicity',
      'dose_weighted': false,
      'zh_cn': '极易诱发血清素综合征。',
      'zh_tw': '極易誘發血清素症候群。',
      'en': 'High risk of serotonin syndrome.',
      'ja': 'セロトニン症候群の高危険。',
      'sources': ['Boyer & Shannon'],
      'reviewed_at': '2026-12',
    },
    {
      'a': 'sedating_antidepressant',
      'b': 'maoi',
      'severity': 'danger',
      'mechanism': 'serotonin_toxicity',
      'dose_weighted': false,
      'zh_cn': '禁忌联用：血清素综合征风险。',
      'zh_tw': '禁忌聯用：血清素症候群風險。',
      'en': 'Contraindicated: serotonin syndrome.',
      'ja': '併用禁忌：セロトニン症候群。',
      'sources': ['FDA'],
      'reviewed_at': '2026-12',
    },
    {
      'a': 'lithium',
      'b': 'psychedelic',
      'severity': 'danger',
      'mechanism': 'seizure_threshold',
      'dose_weighted': false,
      'zh_cn': '高危禁忌：癫痫大发作风险。',
      'zh_tw': '高危禁忌：癲癇大發作風險。',
      'en': 'Contraindicated: seizure risk.',
      'ja': '併用禁忌：けいれん発作リスク。',
      'sources': ['Nayak 2021'],
      'reviewed_at': '2026-12',
    },
  ],
}, strict: true);

DrugRecord _drug({
  required String id,
  required String name,
  required String zhName,
  required String category,
  String? ddiClass,
  required double halfLife,
  Map<String, dynamic>? tiers,
  String doseUnit = 'mg',
}) => DrugRecord.fromRawJson({
  'drug_id': id,
  'name': name,
  'zh_name': zhName,
  'category': category,
  'ddi_class': ?ddiClass,
  'model_type': 'one_compartment',
  'group_id': id,
  'dose_unit': doseUnit,
  'routes': [
    {'route': 'oral', 'unit': doseUnit},
  ],
  'display_unit': 'ng/mL',
  'molecular_weight': 300.0,
  'depot_model': false,
  'parameters': {
    'ka': 1.4,
    'half_life': halfLife,
    'volume_of_distribution': 1.2,
    'bioavailability': 0.85,
  },
  'dosage_tiers': ?tiers,
});

void main() {
  final config = _v2DdiConfig();
  final lithium = _drug(
    id: 'journal_lithium',
    name: 'Lithium',
    zhName: '碳酸锂',
    category: 'Other',
    ddiClass: 'lithium',
    halfLife: 20,
    tiers: {'unit': 'mg', 'light': 300, 'common': 900, 'strong': 1500, 'danger': 2100},
  );
  final valproate = _drug(
    id: 'journal_valproic_acid',
    name: 'Valproic acid',
    zhName: '丙戊酸',
    category: 'Depressant',
    ddiClass: 'mood_stabilizer_anticonvulsant',
    halfLife: 13,
    tiers: {'unit': 'mg', 'light': 250, 'common': 750, 'strong': 1500, 'danger': 2500},
  );
  final risperidone = _drug(
    id: 'journal_risperidone',
    name: 'Risperidone',
    zhName: '利培酮',
    category: 'Antipsychotic',
    ddiClass: 'antipsychotic',
    halfLife: 20,
    tiers: {'unit': 'mg', 'light': 1, 'common': 3, 'strong': 6, 'danger': 16},
  );
  final aripiprazole = _drug(
    id: 'journal_aripiprazole',
    name: 'Aripiprazole',
    zhName: '阿立哌唑',
    category: 'Antipsychotic',
    ddiClass: 'antipsychotic',
    halfLife: 75,
    tiers: {'unit': 'mg', 'light': 5, 'common': 10, 'strong': 20, 'danger': 35},
  );
  final alprazolam = _drug(
    id: 'journal_alprazolam',
    name: 'Alprazolam',
    zhName: '阿普唑仑',
    category: 'Depressant',
    ddiClass: 'benzodiazepine',
    halfLife: 12,
    tiers: {'unit': 'mg', 'light': 0.25, 'common': 0.5, 'strong': 1.5, 'danger': 3},
  );
  final trazodone = _drug(
    id: 'journal_trazodone',
    name: 'Trazodone',
    zhName: '曲唑酮',
    category: 'Antidepressant',
    ddiClass: 'sedating_antidepressant',
    halfLife: 9.5,
    tiers: {'unit': 'mg', 'light': 50, 'common': 150, 'strong': 300, 'danger': 600},
  );
  final alcohol = _drug(
    id: 'journal_alcohol',
    name: 'Alcohol',
    zhName: '酒精',
    category: 'Depressant',
    ddiClass: 'alcohol',
    halfLife: 3,
    doseUnit: 'g',
    tiers: {'unit': 'g', 'light': 14, 'common': 28, 'strong': 56, 'danger': 85},
  );
  final sertraline = _drug(
    id: 'journal_sertraline',
    name: 'Sertraline',
    zhName: '舍曲林',
    category: 'Antidepressant',
    ddiClass: 'ssri',
    halfLife: 26,
    tiers: {'unit': 'mg', 'light': 50, 'common': 100, 'strong': 200, 'danger': 300},
  );
  final dxm = _drug(
    id: 'journal_dextromethorphan',
    name: 'Dextromethorphan',
    zhName: '右美沙芬',
    category: 'Dissociative',
    ddiClass: 'dxm',
    halfLife: 6,
    tiers: {'unit': 'mg', 'light': 100, 'common': 200, 'strong': 400, 'danger': 700},
  );
  final moclobemide = _drug(
    id: 'journal_moclobemide',
    name: 'Moclobemide',
    zhName: '吗氯贝胺',
    category: 'Antidepressant',
    ddiClass: 'maoi',
    halfLife: 2,
    tiers: {'unit': 'mg', 'light': 150, 'common': 300, 'strong': 450, 'danger': 600},
  );
  final lsd = _drug(
    id: 'journal_lsd',
    name: 'LSD',
    zhName: 'LSD',
    category: 'Psychedelic',
    ddiClass: 'psychedelic',
    halfLife: 4,
    doseUnit: 'µg',
    tiers: {'unit': 'µg', 'light': 50, 'common': 100, 'strong': 200, 'danger': 350},
  );

  final catalog = {
    for (final d in [
      lithium,
      valproate,
      risperidone,
      aripiprazole,
      alprazolam,
      trazodone,
      alcohol,
      sertraline,
      dxm,
      moclobemide,
      lsd,
    ])
      d.drugId: d,
  };

  group('Quantitative Dose-Weighted & Aggregated DDI', () {
    test('routine psychiatric prescription aggregates into 1 gentle caution card without alcohol tag', () {
      const tMorning = 500000.0;
      const tNight = tMorning + 15.0;
      final doses = const [
        DoseRecord(doseId: '1', drugId: 'journal_lithium', doseAmount: 300, timestamp: tMorning, route: 'oral'),
        DoseRecord(doseId: '2', drugId: 'journal_valproic_acid', doseAmount: 500, timestamp: tMorning, route: 'oral'),
        DoseRecord(doseId: '3', drugId: 'journal_valproic_acid', doseAmount: 500, timestamp: tNight, route: 'oral'),
        DoseRecord(doseId: '4', drugId: 'journal_risperidone', doseAmount: 1.0, timestamp: tNight, route: 'oral'),
        DoseRecord(doseId: '5', drugId: 'journal_alprazolam', doseAmount: 0.4, timestamp: tNight, route: 'oral'),
        DoseRecord(doseId: '6', drugId: 'journal_trazodone', doseAmount: 25, timestamp: tNight, route: 'oral'),
        DoseRecord(doseId: '7', drugId: 'journal_aripiprazole', doseAmount: 5.0, timestamp: tMorning - 12, route: 'oral'),
      ];

      final warnings = evaluateActiveInteractions(
        doses,
        (id) => catalog[id],
        config: config,
        nowH: tNight + 0.5,
      );

      // Merged from 10 pairwise cards down to 1 unified CNS sedation card!
      expect(warnings.length, 1);
      final w = warnings.first;
      expect(w.mechanism, 'cns_sedation');
      expect(w.severity, DdiSeverity.caution);
      expect(isHighRiskDdi(w.severity), isFalse);
      expect(w.isAggregated, isTrue);
      expect(w.participants.length, 5);
      expect(w.pairCount, greaterThanOrEqualTo(6));
      expect(w.zhCnSummary, contains('嗜睡'));
      expect(w.zhCnSummary, contains('体位性低血压'));
      expect(w.zhCnSummary, isNot(contains('脱水')));
    });

    test('overdose of alprazolam on top of routine prescription escalates aggregated card to RED danger', () {
      const t0 = 500000.0;
      final doses = const [
        DoseRecord(doseId: '1', drugId: 'journal_valproic_acid', doseAmount: 500, timestamp: t0, route: 'oral'),
        DoseRecord(doseId: '2', drugId: 'journal_risperidone', doseAmount: 1.0, timestamp: t0, route: 'oral'),
        DoseRecord(doseId: '3', drugId: 'journal_alprazolam', doseAmount: 3.0, timestamp: t0, route: 'oral'),
        DoseRecord(doseId: '4', drugId: 'journal_trazodone', doseAmount: 25, timestamp: t0, route: 'oral'),
      ];

      final warnings = evaluateActiveInteractions(
        doses,
        (id) => catalog[id],
        config: config,
        nowH: t0 + 0.5,
      );

      expect(warnings.length, 1);
      expect(warnings.first.severity, DdiSeverity.danger);
      expect(isHighRiskDdi(warnings.first.severity), isTrue);
      expect(warnings.first.zhCnSummary, contains('高危'));
    });

    test('adding alcohol to psychiatric prescription escalates sedation to danger AND triggers lithium+alcohol caution', () {
      const t0 = 500000.0;
      final doses = const [
        DoseRecord(doseId: '1', drugId: 'journal_lithium', doseAmount: 300, timestamp: t0, route: 'oral'),
        DoseRecord(doseId: '2', drugId: 'journal_valproic_acid', doseAmount: 500, timestamp: t0, route: 'oral'),
        DoseRecord(doseId: '3', drugId: 'journal_alprazolam', doseAmount: 0.4, timestamp: t0, route: 'oral'),
        DoseRecord(doseId: '4', drugId: 'journal_trazodone', doseAmount: 25, timestamp: t0, route: 'oral'),
        DoseRecord(doseId: '5', drugId: 'journal_alcohol', doseAmount: 42000, timestamp: t0, route: 'oral'), // 42g (~3 drinks)
      ];

      final warnings = evaluateActiveInteractions(
        doses,
        (id) => catalog[id],
        config: config,
        nowH: t0 + 0.5,
      );

      expect(warnings.length, 2);
      // 1st: Aggregated RED danger CNS sedation (alcohol + alprazolam + valproate + trazodone)
      expect(warnings[0].mechanism, 'cns_sedation');
      expect(warnings[0].severity, DdiSeverity.danger);
      expect(warnings[0].participants.length, 4);
      // 2nd: Separate lithium + alcohol dehydration caution
      expect(warnings[1].mechanism, 'lithium_toxicity');
      expect(warnings[1].severity, DdiSeverity.caution);
      expect(warnings[1].zhCnSummary, contains('饮酒'));
    });

    test('absolute mechanistic contraindications stay RED danger even at light/sub-light doses', () {
      const t0 = 500000.0;

      final ssriDxm = evaluateActiveInteractions(
        const [
          DoseRecord(doseId: 'a', drugId: 'journal_sertraline', doseAmount: 25, timestamp: t0, route: 'oral'),
          DoseRecord(doseId: 'b', drugId: 'journal_dextromethorphan', doseAmount: 60, timestamp: t0, route: 'oral'),
        ],
        (id) => catalog[id],
        config: config,
        nowH: t0 + 0.5,
      );
      expect(ssriDxm.length, 1);
      expect(ssriDxm.first.severity, DdiSeverity.danger);

      final trazMaoi = evaluateActiveInteractions(
        const [
          DoseRecord(doseId: 'a', drugId: 'journal_trazodone', doseAmount: 25, timestamp: t0, route: 'oral'),
          DoseRecord(doseId: 'b', drugId: 'journal_moclobemide', doseAmount: 150, timestamp: t0, route: 'oral'),
        ],
        (id) => catalog[id],
        config: config,
        nowH: t0 + 0.5,
      );
      expect(trazMaoi.length, 1);
      expect(trazMaoi.first.severity, DdiSeverity.danger);

      final liLsd = evaluateActiveInteractions(
        const [
          DoseRecord(doseId: 'a', drugId: 'journal_lithium', doseAmount: 300, timestamp: t0, route: 'oral'),
          DoseRecord(doseId: 'b', drugId: 'journal_lsd', doseAmount: 0.05, timestamp: t0, route: 'oral'), // 50µg
        ],
        (id) => catalog[id],
        config: config,
        nowH: t0 + 0.5,
      );
      expect(liLsd.length, 1);
      expect(liLsd.first.severity, DdiSeverity.danger);
    });

    test('high-lethality pair (BZD + Alcohol) stays at least unsafe at light doses and danger at common+', () {
      const t0 = 500000.0;

      final lightPair = evaluateActiveInteractions(
        const [
          DoseRecord(doseId: 'a', drugId: 'journal_alprazolam', doseAmount: 0.25, timestamp: t0, route: 'oral'),
          DoseRecord(doseId: 'b', drugId: 'journal_alcohol', doseAmount: 10000, timestamp: t0, route: 'oral'), // 10g (< light 14g)
        ],
        (id) => catalog[id],
        config: config,
        nowH: t0 + 0.5,
      );
      expect(lightPair.length, 1);
      expect(lightPair.first.severity, DdiSeverity.unsafe);

      final commonPair = evaluateActiveInteractions(
        const [
          DoseRecord(doseId: 'a', drugId: 'journal_alprazolam', doseAmount: 0.5, timestamp: t0, route: 'oral'),
          DoseRecord(doseId: 'b', drugId: 'journal_alcohol', doseAmount: 28000, timestamp: t0, route: 'oral'), // 28g
        ],
        (id) => catalog[id],
        config: config,
        nowH: t0 + 0.5,
      );
      expect(commonPair.length, 1);
      expect(commonPair.first.severity, DdiSeverity.danger);
    });

    test('candidate and batch evaluation aggregate into single warning without pairwise spam', () {
      const t0 = 500000.0;
      final existing = const [
        DoseRecord(doseId: '1', drugId: 'journal_lithium', doseAmount: 300, timestamp: t0, route: 'oral'),
        DoseRecord(doseId: '2', drugId: 'journal_valproic_acid', doseAmount: 500, timestamp: t0, route: 'oral'),
        DoseRecord(doseId: '3', drugId: 'journal_risperidone', doseAmount: 1.0, timestamp: t0, route: 'oral'),
        DoseRecord(doseId: '4', drugId: 'journal_alprazolam', doseAmount: 0.4, timestamp: t0, route: 'oral'),
      ];

      final candidateAlerts = evaluateCandidateInteractions(
        candidateDrug: trazodone,
        candidateTimeH: t0 + 0.2,
        candidateRoute: 'oral',
        candidateDoseMg: 25,
        existingDoses: existing,
        getDrug: (id) => catalog[id],
        config: config,
      );
      expect(candidateAlerts.length, 1);
      expect(candidateAlerts.first.severity, DdiSeverity.caution);
      expect(candidateAlerts.first.participants.first.drugId, 'journal_trazodone');
      expect(candidateAlerts.first.participants.length, 4);

      final batchAlerts = evaluateBatchCandidateInteractions(
        candidates: [
          (drug: valproate, route: 'oral', timeH: t0, doseMg: 500),
          (drug: risperidone, route: 'oral', timeH: t0, doseMg: 1.0),
          (drug: alprazolam, route: 'oral', timeH: t0, doseMg: 0.4),
          (drug: trazodone, route: 'oral', timeH: t0, doseMg: 25),
        ],
        existingDoses: const [],
        getDrug: (id) => catalog[id],
        config: config,
      );
      expect(batchAlerts.length, 1);
      expect(batchAlerts.first.severity, DdiSeverity.caution);
      expect(batchAlerts.first.participants.length, 4);
    });

    test('classifyDrugDdiGroup does not blindly map unknown Depressant or nicotine', () {
      final melatonin = _drug(
        id: 'journal_melatonin',
        name: 'Melatonin',
        zhName: '褪黑素',
        category: 'Depressant',
        halfLife: 1.0,
      );
      final nicotine = _drug(
        id: 'journal_nicotine',
        name: 'Nicotine',
        zhName: '尼古丁',
        category: 'Stimulant',
        halfLife: 2.0,
      );
      expect(classifyDrugDdiGroup(melatonin), isNull);
      expect(classifyDrugDdiGroup(nicotine), isNull);
    });
  });
}
