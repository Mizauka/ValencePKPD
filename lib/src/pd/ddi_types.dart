import 'dosage_tiers.dart';

enum DdiSeverity { danger, unsafe, caution, synergy, lowRisk }

bool isHighRiskDdi(DdiSeverity severity) =>
    severity == DdiSeverity.danger || severity == DdiSeverity.unsafe;

DdiSeverity? tryParseDdiSeverity(String? raw) => switch (raw?.trim()) {
  'danger' => DdiSeverity.danger,
  'unsafe' => DdiSeverity.unsafe,
  'caution' => DdiSeverity.caution,
  'synergy' => DdiSeverity.synergy,
  'low_risk' || 'lowRisk' => DdiSeverity.lowRisk,
  _ => null,
};

DdiSeverity parseDdiSeverity(String? raw) =>
    tryParseDdiSeverity(raw) ?? DdiSeverity.lowRisk;

/// True when a DDI rule source carries the dataset's `UNVERIFIED` marker
/// (e.g. `UNVERIFIED: harm-reduction community source; ...`): the pair /
/// severity rests on community reports or class extrapolation rather than
/// direct clinical evidence for that combination.
bool isUnverifiedDdiSource(String source) =>
    source.trim().toUpperCase().startsWith('UNVERIFIED');

class DdiClassInfo {
  const DdiClassInfo({
    required this.id,
    required this.zhCn,
    required this.zhTw,
    required this.en,
    required this.ja,
    required this.examples,
    this.journalOnly = false,
  });

  final String id;
  final String zhCn;
  final String zhTw;
  final String en;
  final String ja;
  final String examples;
  final bool journalOnly;

  String labelForCode(String localeName) => switch (localeName) {
    'en' => en,
    'zhTW' => zhTw,
    'ja' => ja,
    _ => zhCn,
  };

  factory DdiClassInfo.fromJson(
    Map<String, dynamic> json, {
    Set<String> journalOnlySet = const {},
  }) {
    final id = json['id']?.toString() ?? '';
    final zhCn = (json['zh_cn'] ?? json['zh'])?.toString() ?? id;
    return DdiClassInfo(
      id: id,
      zhCn: zhCn,
      zhTw: json['zh_tw']?.toString() ?? zhCn,
      en: json['en']?.toString() ?? zhCn,
      ja: json['ja']?.toString() ?? zhCn,
      examples: json['examples']?.toString() ?? '',
      journalOnly: json['journal_only'] == true || journalOnlySet.contains(id),
    );
  }
}

class DdiInteraction {
  const DdiInteraction({
    required this.a,
    required this.b,
    required this.severity,
    required this.zhCn,
    required this.zhTw,
    required this.en,
    required this.ja,
    this.sources = const [],
    this.reviewedAt,
    this.mechanism,
    this.doseWeighted = false,
    this.highLethalityPair = false,
  });

  final String a;
  final String b;
  final DdiSeverity severity;
  final String zhCn;
  final String zhTw;
  final String en;
  final String ja;
  final List<String> sources;
  final String? reviewedAt;

  /// Canonical clinical mechanism key (e.g. `cns_sedation`, `serotonin_toxicity`,
  /// `seizure_threshold`, `cardiovascular_stimulant`, `lithium_toxicity`,
  /// `metabolic_hepatic`, `psychedelic_modulation`, `cyp_metabolic`,
  /// `qt_prolongation`, `hypotension`, `anticholinergic`, `other`).
  final String? mechanism;

  /// Whether clinical severity scales quantitatively with active dose load
  /// (e.g. CNS sedation stacking) versus an absolute mechanistic contraindication
  /// (e.g. SSRI + MAOI, DXM + SSRI, Lithium + Psychedelic).
  final bool doseWeighted;

  /// True for acute high-lethality depressant combinations (e.g. opioid + BZD,
  /// opioid/BZD + alcohol/GHB) that must never downgrade below [DdiSeverity.unsafe]
  /// even at light doses and hit [DdiSeverity.danger] at moderate/common doses.
  final bool highLethalityPair;

  /// Evidence downgrade flag: any source carries the `UNVERIFIED` marker.
  ///
  /// Derived from [sources] so it can never drift from the dataset text.
  /// A rule whose sources are *only* `UNVERIFIED`-marked
  /// ([unverifiedOnly]) keeps its [severity] and stays visible in lookup /
  /// list views (greyed, with an unverified-evidence label), but like
  /// [DdiSeverity.lowRisk] it never raises an active alert and never enters
  /// multi-drug aggregation. A mixed rule that also carries an FDA /
  /// literature source is not downgraded: the verified source supports
  /// active alerting.
  bool get unverified => sources.any(isUnverifiedDdiSource);

  /// True when at least one source is not `UNVERIFIED`-marked.
  bool get hasVerifiedSource =>
      sources.any((s) => s.trim().isNotEmpty && !isUnverifiedDdiSource(s));

  /// True when the rule's only evidence is `UNVERIFIED`-marked.
  bool get unverifiedOnly => unverified && !hasVerifiedSource;

  /// Whether this rule may raise an active (popup) alert: every severity
  /// except [DdiSeverity.lowRisk], and never when [unverifiedOnly]
  /// (mixed verified + `UNVERIFIED` sources still alert).
  bool get triggersActiveAlert =>
      severity != DdiSeverity.lowRisk && !unverifiedOnly;

  String get zhSummary => zhCn;
  String get enSummary => en;

  String summaryForCode(String localeName) => switch (localeName) {
    'en' => en,
    'zhTW' => zhTw,
    'ja' => ja,
    _ => zhCn,
  };

  factory DdiInteraction.fromJson(Map<String, dynamic> json) {
    final zhCn = (json['zh_cn'] ?? json['zh_summary'])?.toString() ?? '';
    final rawSources = json['sources'];
    final sources = <String>[
      if (rawSources is List)
        for (final item in rawSources)
          if (item != null && item.toString().trim().isNotEmpty)
            item.toString().trim(),
    ];
    final rawReviewedAt = json['reviewed_at']?.toString().trim();
    final rawMechanism = json['mechanism']?.toString().trim();
    return DdiInteraction(
      a: json['a']?.toString() ?? '',
      b: json['b']?.toString() ?? '',
      severity: parseDdiSeverity(json['severity']?.toString()),
      zhCn: zhCn,
      zhTw: json['zh_tw']?.toString() ?? zhCn,
      en: (json['en'] ?? json['en_summary'])?.toString() ?? zhCn,
      ja: json['ja']?.toString() ?? zhCn,
      sources: List.unmodifiable(sources),
      reviewedAt: (rawReviewedAt != null && rawReviewedAt.isNotEmpty)
          ? rawReviewedAt
          : null,
      mechanism: (rawMechanism != null && rawMechanism.isNotEmpty)
          ? rawMechanism
          : null,
      doseWeighted: json['dose_weighted'] == true,
      highLethalityPair: json['high_lethality_pair'] == true,
    );
  }
}

/// One active drug participating in a pairwise or multi-drug aggregated DDI alert.
class ActiveDdiParticipant {
  const ActiveDdiParticipant({
    required this.drugId,
    required this.drugName,
    required this.ddiClass,
    this.doseTier,
    this.effectiveLoad = 0.0,
  });

  final String drugId;
  final String drugName;
  final String ddiClass;
  final DoseSeverityTier? doseTier;

  /// Continuous dose-normalized load relative to calibrated dosage tiers
  /// (~0.2..0.5 sub-light/light, ~1.0 common, ~2.0 strong, >=3.2 danger).
  final double effectiveLoad;
}

class ActiveDdiWarning {
  const ActiveDdiWarning({
    required this.id,
    required this.drugAId,
    required this.drugBId,
    required this.drugAName,
    required this.drugBName,
    required this.classA,
    required this.classB,
    required this.severity,
    required this.zhCnSummary,
    required this.zhTwSummary,
    required this.enSummary,
    required this.jaSummary,
    required this.activeUntilH,
    this.sources = const [],
    this.reviewedAt,
    this.mechanism,
    this.participants = const [],
    this.pairCount = 1,
    this.isDoseWeighted = false,
    this.isRoutineDoseDowngraded = false,
  });

  final String id;
  final String drugAId;
  final String drugBId;
  final String drugAName;
  final String drugBName;
  final String classA;
  final String classB;
  final DdiSeverity severity;
  final String zhCnSummary;
  final String zhTwSummary;
  final String enSummary;
  final String jaSummary;
  final double activeUntilH;
  final List<String> sources;
  final String? reviewedAt;
  final String? mechanism;
  final List<ActiveDdiParticipant> participants;
  final int pairCount;
  final bool isDoseWeighted;
  final bool isRoutineDoseDowngraded;

  bool get isAggregated => participants.length > 2 || pairCount > 1;

  Set<String> get involvedClasses => participants.isNotEmpty
      ? {for (final p in participants) p.ddiClass}
      : {classA, classB};

  String get zhSummary => zhCnSummary;

  String summaryForCode(String localeName) => switch (localeName) {
    'en' => enSummary,
    'zhTW' => zhTwSummary,
    'ja' => jaSummary,
    _ => zhCnSummary,
  };
}
