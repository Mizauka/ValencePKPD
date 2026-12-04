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
    );
  }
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

  String get zhSummary => zhCnSummary;

  String summaryForCode(String localeName) => switch (localeName) {
    'en' => enSummary,
    'zhTW' => zhTwSummary,
    'ja' => jaSummary,
    _ => zhCnSummary,
  };
}
