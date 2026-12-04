import 'dart:math' as math;

import '../types.dart';
import 'ddi_types.dart';
import 'effect_curve.dart';

export 'ddi_types.dart';
export 'dosage_tiers.dart';

class DdiConfig {
  const DdiConfig({
    required this.journalOnlyClasses,
    required this.classes,
    required this.interactions,
  });

  final Set<String> journalOnlyClasses;
  final List<DdiClassInfo> classes;
  final List<DdiInteraction> interactions;

  bool get isEmpty => classes.isEmpty && interactions.isEmpty;
  bool get isNotEmpty => !isEmpty;

  factory DdiConfig.fromJson(Map<String, dynamic> json, {bool strict = false}) {
    final journalOnly = <String>{
      for (final raw
          in (json['journal_only_classes'] as List<dynamic>? ?? const []))
        raw.toString(),
    };
    final rawClasses = json['classes'] as List<dynamic>?;
    if (strict && (rawClasses == null || rawClasses.isEmpty)) {
      throw const FormatException(
        'DdiConfig JSON missing non-empty "classes" list',
      );
    }
    final classes = <DdiClassInfo>[];
    final seenClassIds = <String>{};
    for (final item in rawClasses ?? const []) {
      if (item is! Map) {
        if (strict) {
          throw const FormatException('DdiConfig "classes" contains non-map entry');
        }
        continue;
      }
      final info = DdiClassInfo.fromJson(
        Map<String, dynamic>.from(item),
        journalOnlySet: journalOnly,
      );
      if (strict && info.id.trim().isEmpty) {
        throw const FormatException('DdiConfig class entry has empty "id"');
      }
      if (strict && !seenClassIds.add(info.id)) {
        throw FormatException('DdiConfig duplicate class id "${info.id}"');
      }
      classes.add(info);
    }

    final rawInteractions = json['interactions'] as List<dynamic>?;
    if (strict && (rawInteractions == null || rawInteractions.isEmpty)) {
      throw const FormatException(
        'DdiConfig JSON missing non-empty "interactions" list',
      );
    }
    final interactions = <DdiInteraction>[];
    for (final item in rawInteractions ?? const []) {
      if (item is! Map) {
        if (strict) {
          throw const FormatException(
            'DdiConfig "interactions" contains non-map entry',
          );
        }
        continue;
      }
      final map = Map<String, dynamic>.from(item);
      if (strict) {
        final sev = tryParseDdiSeverity(map['severity']?.toString());
        if (sev == null) {
          throw FormatException(
            'DdiConfig interaction (${map['a']} + ${map['b']}) has invalid severity "${map['severity']}"',
          );
        }
      }
      final parsed = DdiInteraction.fromJson(map);
      if (strict) {
        if (!seenClassIds.contains(parsed.a) ||
            !seenClassIds.contains(parsed.b)) {
          throw FormatException(
            'DdiConfig interaction references unknown class: "${parsed.a}" + "${parsed.b}"',
          );
        }
        if (parsed.sources.isEmpty) {
          throw FormatException(
            'DdiConfig interaction (${parsed.a} + ${parsed.b}) missing non-empty "sources"',
          );
        }
        final rev = parsed.reviewedAt;
        if (rev == null || !RegExp(r'^\d{4}-\d{2}(-\d{2})?$').hasMatch(rev)) {
          throw FormatException(
            'DdiConfig interaction (${parsed.a} + ${parsed.b}) has missing or invalid "reviewed_at": "$rev"',
          );
        }
      }
      interactions.add(parsed);
    }
    return DdiConfig(
      journalOnlyClasses: journalOnly,
      classes: classes,
      interactions: interactions,
    );
  }

  /// Empty DDI configuration containing zero bundled rules.
  ///
  /// DDI datasets are owned exclusively by the external JSON asset package
  /// (`valence_drug_data_list`) so there is a single source of truth.
  static const DdiConfig empty = DdiConfig(
    journalOnlyClasses: {},
    classes: [],
    interactions: [],
  );

  bool isJournalOnlyClass(String classId) =>
      journalOnlyClasses.contains(classId);

  bool isJournalOnlyInteraction(DdiInteraction item) =>
      journalOnlyClasses.contains(item.a) ||
      journalOnlyClasses.contains(item.b);

  List<DdiClassInfo> visibleClasses({required bool includeJournal}) =>
      includeJournal
      ? classes
      : classes.where((c) => !isJournalOnlyClass(c.id)).toList();

  List<DdiInteraction> visibleInteractions({required bool includeJournal}) =>
      includeJournal
      ? interactions
      : interactions.where((i) => !isJournalOnlyInteraction(i)).toList();

  DdiClassInfo? getClass(String id) {
    for (final c in classes) {
      if (c.id == id) return c;
    }
    return null;
  }

  DdiInteraction? lookupInteraction(String a, String b) {
    if (a == b) return null;
    for (final item in interactions) {
      if ((item.a == a && item.b == b) || (item.a == b && item.b == a)) {
        return item;
      }
    }
    return null;
  }
}

String? classifyDrugDdiGroup(DrugRecord? drug) {
  if (drug == null) return null;
  final configured = drug.ddiClass?.trim();
  if (configured != null && configured.isNotEmpty) {
    return configured;
  }
  if (drug.source == DrugSource.hrt || drug.category == 'Endocrine') {
    return 'hrt_endocrine';
  }
  final idLow = drug.drugId.toLowerCase();
  final nameLow = drug.name.toLowerCase();
  if (idLow.contains('lithium') || nameLow.contains('lithium')) {
    return 'lithium';
  }
  return switch (drug.category) {
    'Antipsychotic' => 'antipsychotic',
    'Opioid' => 'opioid',
    'Dissociative' => 'dissociative',
    'Stimulant' => 'stimulant',
    'Empathogen' => 'mdma_empathogen',
    'Psychedelic' => 'psychedelic',
    'Cannabinoid' => 'cannabis',
    'Depressant' => 'alcohol_ghb',
    _ => null,
  };
}

DdiInteraction? lookupClassInteraction(
  String a,
  String b, {
  DdiConfig config = DdiConfig.empty,
}) => config.lookupInteraction(a, b);

double _estimatePkHalfLifeH(DrugRecord drug, String route) {
  final rLow = (route.isEmpty ? 'oral' : route).toLowerCase();
  final rp = drug.routeParams?[rLow];
  final merged = rp != null ? {...drug.parameters, ...rp} : drug.parameters;
  final hl = merged['half_life'];
  if (hl != null && hl.isFinite && hl > 0) return hl;
  final kClear = merged['k_clear'];
  if (kClear != null && kClear.isFinite && kClear > 0) {
    return math.ln2 / kClear;
  }
  final k1 = merged['k1'];
  if (k1 != null && k1.isFinite && k1 > 0) {
    return math.ln2 / k1;
  }
  return 12.0;
}

/// Computes the timestamp (epoch hours) until which [dose] remains in active
/// effect or clinically meaningful presence for DDI evaluation.
double resolveDoseActiveEndH(
  DrugRecord drug,
  DoseRecord dose, {
  List<DoseRecord>? allDoses,
}) {
  final rLow = dose.route.toLowerCase();
  if (rLow == 'patchremove') return dose.timestamp;

  final rp = drug.routeParams?[rLow];
  final hl = _estimatePkHalfLifeH(drug, dose.route);

  if (rLow == 'patchapply') {
    var wearH =
        dose.extras?.patchWearH ??
        rp?['default_wear_h'] ??
        drug.parameters['default_wear_h'] ??
        72.0;
    if (allDoses != null) {
      for (final other in allDoses) {
        if (other.drugId == dose.drugId &&
            other.route.toLowerCase() == 'patchremove' &&
            other.timestamp > dose.timestamp) {
          wearH = math.min(wearH, other.timestamp - dose.timestamp);
        }
      }
    }
    final tail = (hl * 3.0).clamp(4.0, 72.0);
    return dose.timestamp + math.max(0.5, wearH) + tail;
  }

  if (drug.durationPhases != null && drug.durationPhases!.isNotEmpty) {
    final course = resolveEffectCourse(drug, dose);
    return dose.timestamp + course.overH;
  }

  if (isEffectJournalDrug(drug)) {
    final course = resolveEffectCourse(drug, dose);
    return dose.timestamp + course.overH;
  }

  final span = (hl * 5.0).clamp(6.0, 336.0);
  return dose.timestamp + span;
}

bool isDoseActiveAt(
  DrugRecord drug,
  DoseRecord dose,
  double refTimeH, {
  List<DoseRecord>? allDoses,
}) {
  if (refTimeH < dose.timestamp) return false;
  final endH = resolveDoseActiveEndH(drug, dose, allDoses: allDoses);
  return refTimeH <= endH;
}

const Map<DdiSeverity, int> _kSeverityRank = {
  DdiSeverity.danger: 4,
  DdiSeverity.unsafe: 3,
  DdiSeverity.caution: 2,
  DdiSeverity.synergy: 1,
  DdiSeverity.lowRisk: 0,
};

String _preferredDisplayName(DrugRecord drug) =>
    (drug.zhName?.isNotEmpty == true) ? drug.zhName! : drug.name;

ActiveDdiWarning _buildWarning({
  required DrugRecord drugA,
  required DrugRecord drugB,
  required String classA,
  required String classB,
  required DdiInteraction hit,
  required double activeUntilH,
}) {
  final ids = [drugA.drugId, drugB.drugId]..sort();
  return ActiveDdiWarning(
    id: ids.join('::'),
    drugAId: drugA.drugId,
    drugBId: drugB.drugId,
    drugAName: _preferredDisplayName(drugA),
    drugBName: _preferredDisplayName(drugB),
    classA: classA,
    classB: classB,
    severity: hit.severity,
    zhCnSummary: hit.zhCn,
    zhTwSummary: hit.zhTw,
    enSummary: hit.en,
    jaSummary: hit.ja,
    activeUntilH: activeUntilH,
    sources: hit.sources,
    reviewedAt: hit.reviewedAt,
  );
}

List<ActiveDdiWarning> evaluateActiveInteractions(
  List<DoseRecord> doses,
  DrugRecord? Function(String drugId) getDrug, {
  DdiConfig config = DdiConfig.empty,
  double? nowH,
}) {
  final refNowH = nowH ?? (DateTime.now().millisecondsSinceEpoch / 3600000.0);
  final activeDrugMap =
      <String, ({DrugRecord drug, String ddiClass, double endH})>{};

  for (final d in doses) {
    final drug = getDrug(d.drugId);
    if (drug == null) continue;
    final ddiClass = classifyDrugDdiGroup(drug);
    if (ddiClass == null) continue;
    if (refNowH < d.timestamp) continue;
    final endH = resolveDoseActiveEndH(drug, d, allDoses: doses);
    if (refNowH > endH) continue;

    final prev = activeDrugMap[d.drugId];
    if (prev == null || endH > prev.endH) {
      activeDrugMap[d.drugId] = (drug: drug, ddiClass: ddiClass, endH: endH);
    }
  }

  final list = activeDrugMap.values.toList();
  final warnings = <ActiveDdiWarning>[];
  final seenPairs = <String>{};

  for (var i = 0; i < list.length; i++) {
    for (var j = i + 1; j < list.length; j++) {
      final itemA = list[i];
      final itemB = list[j];
      final hit = config.lookupInteraction(itemA.ddiClass, itemB.ddiClass);
      if (hit == null || hit.severity == DdiSeverity.lowRisk) continue;
      final ids = [itemA.drug.drugId, itemB.drug.drugId]..sort();
      final pairKey = ids.join('::');
      if (!seenPairs.add(pairKey)) continue;
      warnings.add(
        _buildWarning(
          drugA: itemA.drug,
          drugB: itemB.drug,
          classA: itemA.ddiClass,
          classB: itemB.ddiClass,
          hit: hit,
          activeUntilH: math.min(itemA.endH, itemB.endH),
        ),
      );
    }
  }

  warnings.sort(
    (a, b) =>
        _kSeverityRank[b.severity]!.compareTo(_kSeverityRank[a.severity]!),
  );
  return warnings;
}

List<ActiveDdiWarning> evaluateCandidateInteractions({
  required DrugRecord candidateDrug,
  required double candidateTimeH,
  required String candidateRoute,
  double candidateDoseMg = 1.0,
  DoseExtras? candidateExtras,
  required List<DoseRecord> existingDoses,
  required DrugRecord? Function(String drugId) getDrug,
  DdiConfig config = DdiConfig.empty,
}) {
  final candidateClass = classifyDrugDdiGroup(candidateDrug);
  if (candidateClass == null || candidateRoute.toLowerCase() == 'patchremove') {
    return const [];
  }

  final probeDose = DoseRecord(
    doseId: '_candidate_',
    drugId: candidateDrug.drugId,
    doseAmount: candidateDoseMg > 0 ? candidateDoseMg : 1.0,
    timestamp: candidateTimeH,
    route: candidateRoute,
    extras: candidateExtras,
  );
  final candidateEndH = resolveDoseActiveEndH(
    candidateDrug,
    probeDose,
    allDoses: existingDoses,
  );

  final activeOtherMap =
      <String, ({DrugRecord drug, String ddiClass, double overlapEndH})>{};
  for (final d in existingDoses) {
    if (d.drugId == candidateDrug.drugId) continue;
    final other = getDrug(d.drugId);
    if (other == null) continue;
    final otherClass = classifyDrugDdiGroup(other);
    if (otherClass == null) continue;
    final otherEndH = resolveDoseActiveEndH(other, d, allDoses: existingDoses);
    if (candidateTimeH <= otherEndH && d.timestamp <= candidateEndH) {
      final overlapEnd = math.min(candidateEndH, otherEndH);
      final prev = activeOtherMap[d.drugId];
      if (prev == null || overlapEnd > prev.overlapEndH) {
        activeOtherMap[d.drugId] = (
          drug: other,
          ddiClass: otherClass,
          overlapEndH: overlapEnd,
        );
      }
    }
  }

  final warnings = <ActiveDdiWarning>[];
  for (final item in activeOtherMap.values) {
    final hit = config.lookupInteraction(candidateClass, item.ddiClass);
    if (hit == null || hit.severity == DdiSeverity.lowRisk) continue;
    warnings.add(
      _buildWarning(
        drugA: candidateDrug,
        drugB: item.drug,
        classA: candidateClass,
        classB: item.ddiClass,
        hit: hit,
        activeUntilH: item.overlapEndH,
      ),
    );
  }

  warnings.sort(
    (a, b) =>
        _kSeverityRank[b.severity]!.compareTo(_kSeverityRank[a.severity]!),
  );
  return warnings;
}

List<ActiveDdiWarning> evaluateBatchCandidateInteractions({
  required List<({DrugRecord drug, String route, double timeH, double doseMg})>
  candidates,
  required List<DoseRecord> existingDoses,
  required DrugRecord? Function(String drugId) getDrug,
  DdiConfig config = DdiConfig.empty,
}) {
  final syntheticDoses = [
    ...existingDoses,
    for (var i = 0; i < candidates.length; i++)
      DoseRecord(
        doseId: '_batch_$i',
        drugId: candidates[i].drug.drugId,
        doseAmount: candidates[i].doseMg > 0 ? candidates[i].doseMg : 1.0,
        timestamp: candidates[i].timeH,
        route: candidates[i].route,
      ),
  ];

  final warnings = <ActiveDdiWarning>[];
  final seenPairs = <String>{};

  for (final cand in candidates) {
    final hits = evaluateCandidateInteractions(
      candidateDrug: cand.drug,
      candidateTimeH: cand.timeH,
      candidateRoute: cand.route,
      candidateDoseMg: cand.doseMg,
      existingDoses: syntheticDoses,
      getDrug: getDrug,
      config: config,
    );
    for (final w in hits) {
      if (seenPairs.add(w.id)) {
        warnings.add(w);
      }
    }
  }

  warnings.sort(
    (a, b) =>
        _kSeverityRank[b.severity]!.compareTo(_kSeverityRank[a.severity]!),
  );
  return warnings;
}
