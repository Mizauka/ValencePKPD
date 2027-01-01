import 'dart:math' as math;

import '../physiology.dart';
import '../types.dart';
import '../units.dart';
import 'ddi_types.dart';
import 'dosage_tiers.dart';
import 'effect_curve.dart';
import 'mechanistic_cyp_and_depression.dart';

export 'ddi_types.dart';
export 'dosage_tiers.dart';
export 'mechanistic_cyp_and_depression.dart';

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
          throw const FormatException(
            'DdiConfig "classes" contains non-map entry',
          );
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
    if (a.isEmpty || b.isEmpty) return null;
    for (final item in interactions) {
      if ((item.a == a && item.b == b) || (item.a == b && item.b == a)) {
        return item;
      }
    }
    return null;
  }
}

/// Drugs excluded from broad category-based DDI fallback (e.g. mild dietary/
/// everyday agents whose category would otherwise falsely map to high-potency
/// amphetamine/cocaine stimulant rules).
const Set<String> _kCategoryFallbackExcludedIds = {
  'journal_nicotine',
  'journal_theobromine',
};

String? classifyDrugDdiGroup(DrugRecord? drug) {
  if (drug == null) return null;
  final configured = drug.ddiClass?.trim();
  if (configured != null && configured.isNotEmpty) {
    return configured;
  }
  // Respect explicit `ddi_class_status: "none_confirmed"` (§30.6): never
  // override confirmed-none records (e.g. PAMORAs, EPA fish oil, D2 agonists,
  // T3, octreotide) with blanket category fallbacks.
  if (drug.ddiClassConfirmedNone) {
    return null;
  }
  if (drug.source == DrugSource.hrt || drug.category == 'Endocrine') {
    return 'hrt_endocrine';
  }
  final idLow = drug.drugId.toLowerCase();
  final nameLow = drug.name.toLowerCase();
  if (idLow.contains('lithium') || nameLow.contains('lithium')) {
    return 'lithium';
  }
  if (_kCategoryFallbackExcludedIds.contains(idLow) ||
      nameLow == 'nicotine' ||
      nameLow == 'theobromine') {
    return null;
  }
  return switch (drug.category) {
    'Antipsychotic' => 'antipsychotic',
    'Opioid' => 'opioid',
    'Dissociative' => 'dissociative',
    'Stimulant' => 'stimulant',
    'Empathogen' => 'mdma_empathogen',
    'Psychedelic' => 'psychedelic',
    'Cannabinoid' => 'cannabis',
    _ => null,
  };
}

/// All DDI classes a drug participates in: the primary class from
/// [classifyDrugDdiGroup] first (when any), then its
/// `secondary_ddi_classes` in dataset order, then any distinct
/// `active_metabolite.ddi_class`, deduplicated.
List<String> classifyDrugDdiClasses(DrugRecord? drug) {
  if (drug == null) return const [];
  final out = <String>[];
  final primary = classifyDrugDdiGroup(drug);
  if (primary != null && primary.isNotEmpty) out.add(primary);
  for (final cls in drug.secondaryDdiClasses) {
    final trimmed = cls.trim();
    if (trimmed.isNotEmpty && !out.contains(trimmed)) out.add(trimmed);
  }
  final metCls = drug.activeMetabolite?.ddiClass?.trim();
  if (metCls != null && metCls.isNotEmpty && !out.contains(metCls)) {
    out.add(metCls);
  }
  return List.unmodifiable(out);
}

/// Best (highest-severity) rule across the Cartesian product of two drugs'
/// class sets (primary + secondary on both sides), or null when no pair
/// matches or every match is lookup-only (`lowRisk` or `unverifiedOnly`).
///
/// Kept for API compatibility; the active-alert paths
/// ([evaluateActiveInteractions], [evaluateCandidateInteractions],
/// [evaluateBatchCandidateInteractions]) use [lookupClassInteractions]
/// so distinct mechanisms are all retained. Both share the same gate:
/// a purely-unverified rule can neither raise an alert on its own nor
/// escalate an aggregated cluster; mixed verified + `UNVERIFIED` rules
/// alert normally. Lookup/list paths ([DdiConfig.lookupInteraction],
/// [DdiConfig.visibleInteractions]) intentionally keep all rules.
///
/// Ties keep the earliest class pair in iteration order — primary×primary
/// first — so a primary-class rule is never displaced by an equal-severity
/// secondary rule.
({DdiInteraction rule, String classA, String classB})?
lookupBestClassInteraction(
  List<String> classesA,
  List<String> classesB, {
  DdiConfig config = DdiConfig.empty,
}) {
  ({DdiInteraction rule, String classA, String classB})? best;
  for (final a in classesA) {
    for (final b in classesB) {
      // Same-class pairing only fires on an explicit intra-class (a, a)
      // rule in the dataset, exactly as lookupInteraction requires.
      final rule = config.lookupInteraction(a, b);
      if (rule == null || !rule.triggersActiveAlert) continue;
      if (best == null ||
          _kSeverityRank[rule.severity]! >
              _kSeverityRank[best.rule.severity]!) {
        best = (rule: rule, classA: a, classB: b);
      }
    }
  }
  return best;
}

/// All alerting rules across the Cartesian product of two drugs' class
/// sets (primary + secondary on both sides), retaining **distinct
/// mechanisms**: a pair that interacts by both CNS sedation and QT
/// prolongation yields both results instead of only the highest-severity
/// one. Within one mechanism only the highest-severity rule is kept
/// (ties keep the earliest class pair, primary×primary first); rules
/// without a mechanism are each kept. Lookup-only rules (`lowRisk` /
/// [DdiInteraction.unverifiedOnly]) are excluded, exactly as in
/// [lookupBestClassInteraction]. Sorted by severity descending.
List<({DdiInteraction rule, String classA, String classB})>
lookupClassInteractions(
  List<String> classesA,
  List<String> classesB, {
  DdiConfig config = DdiConfig.empty,
}) {
  final byMechanism =
      <String, ({DdiInteraction rule, String classA, String classB})>{};
  final seenRules = <DdiInteraction>{};
  for (final a in classesA) {
    for (final b in classesB) {
      final rule = config.lookupInteraction(a, b);
      if (rule == null || !rule.triggersActiveAlert) continue;
      if (!seenRules.add(rule)) continue;
      final mech = rule.mechanism;
      // Mechanism-less rules never collapse into each other.
      final key = (mech != null && mech.isNotEmpty)
          ? 'mech:$mech'
          : 'rule:${identityHashCode(rule)}';
      final existing = byMechanism[key];
      if (existing == null ||
          _kSeverityRank[rule.severity]! >
              _kSeverityRank[existing.rule.severity]!) {
        byMechanism[key] = (rule: rule, classA: a, classB: b);
      }
    }
  }
  final out = byMechanism.values.toList()
    ..sort(
      (x, y) => _kSeverityRank[y.rule.severity]!.compareTo(
        _kSeverityRank[x.rule.severity]!,
      ),
    );
  return List.unmodifiable(out);
}

DdiInteraction? lookupClassInteraction(
  String a,
  String b, {
  DdiConfig config = DdiConfig.empty,
}) => config.lookupInteraction(a, b);

double? _tryEstimatePkHalfLifeH(DrugRecord drug, String route) {
  if (drug.trackedOnly || drug.modelType == ModelType.trackedOnly) {
    return null;
  }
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
  return null;
}

double _estimatePkHalfLifeH(DrugRecord drug, String route) =>
    _tryEstimatePkHalfLifeH(drug, route) ?? 12.0;

double _estimateWidmarkClearanceSpanH(
  DrugRecord drug,
  DoseRecord dose,
  double weightKg,
) {
  final safeWeight = math.max(1.0, weightKg > 0 ? weightKg : 60.0);
  final rawR = drug.parameters['widmark_r'];
  final widmarkR = (rawR != null && rawR > 0) ? rawR : 0.615;
  final rawVmax = drug.parameters['widmark_vmax_mg_dl_h'];
  final vmax = (rawVmax != null && rawVmax > 0) ? rawVmax : 15.0;
  final rawBio = drug.parameters['bioavailability'];
  final f = (rawBio != null && rawBio > 0) ? rawBio : 1.0;
  final vdDl = widmarkR * safeWeight * 10.0;
  final peakMgDl = vdDl > 0 ? (dose.doseAmount * f) / vdDl : 0.0;
  if (peakMgDl <= 0) return 6.0;
  return (peakMgDl / vmax + 2.5).clamp(4.0, 48.0);
}

double? _scanSimulatedPkEndH(
  DrugRecord drug,
  DoseRecord dose,
  List<SimulationOutput>? pkResults,
) {
  if (pkResults == null || pkResults.isEmpty) return null;
  final gid = drug.groupId.isNotEmpty ? drug.groupId : drug.drugId;
  SimulationOutput? matched;
  for (final r in pkResults) {
    if (r.timeH.isEmpty || r.concentrations.isEmpty) continue;
    if (r.groupId == gid ||
        r.drugName.toLowerCase() == drug.name.toLowerCase()) {
      matched = r;
      break;
    }
  }
  if (matched == null) return null;
  final xs = matched.timeH;
  final ys = matched.effectiveConcentrations;
  final n = math.min(xs.length, ys.length);
  var peak = 0.0;
  for (var i = 0; i < n; i++) {
    if (ys[i] > peak) peak = ys[i];
  }
  if (peak <= 1e-9) return null;
  final threshold = peak * 0.03125; // ~5 half-lives
  var startIdx = 0;
  while (startIdx < n && xs[startIdx] < dose.timestamp) {
    startIdx++;
  }
  if (startIdx >= n) return null;
  var sawAbove = false;
  var lastAboveH = dose.timestamp;
  for (var i = startIdx; i < n; i++) {
    if (ys[i] >= threshold) {
      sawAbove = true;
      lastAboveH = xs[i];
    } else if (sawAbove) {
      break;
    }
  }
  return sawAbove ? lastAboveH : null;
}

/// Computes the timestamp (epoch hours) until which [dose] remains in active
/// effect, clinically relevant PK clearance, or explicit pharmacological
/// washout (`ddi_washout_h`, §30.10) for DDI evaluation.
///
/// Takes `max(effectOverH, pkClearanceEndH, doseTimeH + ddi_washout_h)` so
/// long half-life agents (e.g. clonazepam, diazepam, fluoxetine) and
/// irreversible MAOIs are never truncated prematurely by short subjective
/// duration curves.
double resolveDoseActiveEndH(
  DrugRecord drug,
  DoseRecord dose, {
  List<DoseRecord>? allDoses,
  List<SimulationOutput>? pkResults,
  double weightKg = 60.0,
}) {
  final rLow = dose.route.toLowerCase();
  if (rLow == 'patchremove') return dose.timestamp;

  final rp = drug.routeParams?[rLow];
  final hl = _tryEstimatePkHalfLifeH(drug, dose.route);
  final metHlRaw = drug.activeMetabolite?.halfLife;
  final metHl =
      (metHlRaw != null && metHlRaw.isFinite && metHlRaw > 0) ? metHlRaw : null;
  final effectiveHl = (hl != null && metHl != null)
      ? math.max(hl, metHl)
      : (hl ?? metHl);
  final washoutEndH =
      (drug.ddiWashoutH != null &&
          drug.ddiWashoutH!.isFinite &&
          drug.ddiWashoutH! > 0)
      ? dose.timestamp + drug.ddiWashoutH!
      : null;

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
    final tail = ((effectiveHl ?? 12.0) * 3.0).clamp(4.0, 72.0);
    var endH = dose.timestamp + math.max(0.5, wearH) + tail;
    if (washoutEndH != null && washoutEndH > endH) endH = washoutEndH;
    final simEndH = _scanSimulatedPkEndH(drug, dose, pkResults);
    if (simEndH != null && simEndH > endH) endH = simEndH;
    return endH;
  }

  double? effectEndH;
  if ((drug.durationPhases != null && drug.durationPhases!.isNotEmpty) ||
      isEffectJournalDrug(drug)) {
    final course = resolveEffectCourse(drug, dose);
    effectEndH = dose.timestamp + course.overH;
  }

  double? pkClearanceEndH;
  if (drug.modelType == ModelType.widmarkBac) {
    pkClearanceEndH =
        dose.timestamp + _estimateWidmarkClearanceSpanH(drug, dose, weightKg);
  } else if (effectiveHl != null) {
    final maxTail = metHl != null ? 1440.0 : 336.0;
    pkClearanceEndH =
        dose.timestamp + (effectiveHl * 5.0).clamp(6.0, maxTail);
  }

  final simEndH = _scanSimulatedPkEndH(drug, dose, pkResults);

  double endH = dose.timestamp;
  var hasBound = false;
  void consider(double? candidate) {
    if (candidate == null || !candidate.isFinite) return;
    if (!hasBound || candidate > endH) {
      endH = candidate;
      hasBound = true;
    }
  }

  consider(effectEndH);
  consider(pkClearanceEndH);
  consider(washoutEndH);
  consider(simEndH);

  if (!hasBound) {
    return dose.timestamp + 60.0;
  }
  return endH;
}

bool isDoseActiveAt(
  DrugRecord drug,
  DoseRecord dose,
  double refTimeH, {
  List<DoseRecord>? allDoses,
  List<SimulationOutput>? pkResults,
  double weightKg = 60.0,
}) {
  if (refTimeH < dose.timestamp) return false;
  final endH = resolveDoseActiveEndH(
    drug,
    dose,
    allDoses: allDoses,
    pkResults: pkResults,
    weightKg: weightKg,
  );
  return refTimeH <= endH;
}

const Map<DdiSeverity, int> _kSeverityRank = {
  DdiSeverity.danger: 4,
  DdiSeverity.unsafe: 3,
  DdiSeverity.caution: 2,
  DdiSeverity.synergy: 1,
  DdiSeverity.lowRisk: 0,
};

/// Relative CNS / respiratory sedation potency per DDI class for quantitative
/// dose-weighted sedation stacking.
const Map<String, double> _kClassSedationWeight = {
  'general_anesthetic': 1.00,
  'opioid': 1.00,
  'alcohol_ghb': 1.00,
  'alcohol': 0.90,
  'tramadol': 0.85,
  'benzodiazepine': 0.85,
  'z_drug': 0.80,
  'dissociative': 0.75,
  'neurosteroid_gaba': 0.75,
  'gaba_b_agonist': 0.65,
  'orexin_antagonist': 0.65,
  'gabapentinoid': 0.55,
  'antipsychotic': 0.45,
  'sedating_antidepressant': 0.45,
  'muscle_relaxant': 0.45,
  'kava': 0.45,
  'dxm': 0.45,
  'sedating_antihistamine': 0.40,
  'anticholinergic_agent': 0.35,
  'mood_stabilizer_anticonvulsant': 0.30,
  'enzyme_inducing_anticonvulsant': 0.30,
  'valproate': 0.30,
  'snri': 0.25,
  'hypotensive_agent': 0.25,
  'qt_prolonging': 0.10,
  'cyp_inhibitor': 0.10,
};

const Set<String> _kAggregatableMechanisms = {
  'cns_sedation',
  'serotonin_toxicity',
};

double _sedationWeightOf(String ddiClass) =>
    _kClassSedationWeight[ddiClass] ?? 0.40;

/// Sedation weight across a drug's primary + secondary classes: the
/// strongest sedating class it participates in governs (a drug whose
/// primary class is mildly sedating but which secondarily acts as an
/// opioid must stack like an opioid). Max, not sum, so one molecule is
/// never double-counted for carrying two labels.
double _sedationWeightOfClasses(List<String> ddiClasses) {
  var weight = 0.40;
  var seen = false;
  for (final cls in ddiClasses) {
    final w = _sedationWeightOf(cls);
    if (!seen || w > weight) weight = w;
    seen = true;
  }
  return weight;
}

String _preferredDisplayName(DrugRecord drug) =>
    (drug.zhName?.isNotEmpty == true) ? drug.zhName! : drug.name;

class _ActiveDrugDoseContext {
  const _ActiveDrugDoseContext({
    required this.drug,
    required this.ddiClass,
    required this.ddiClasses,
    required this.endH,
    required this.doseTier,
    required this.tierLoad,
    required this.hasMeasuredDose,
  });

  final DrugRecord drug;

  /// Primary class (sedation weighting / participant display).
  final String ddiClass;

  /// Primary + secondary classes used for rule lookup.
  final List<String> ddiClasses;
  final double endH;
  final DoseSeverityTier? doseTier;
  final double tierLoad;
  final bool hasMeasuredDose;

  /// Sedation stacking weight considering secondary classes.
  double get sedationWeight => _sedationWeightOfClasses(ddiClasses);

  ActiveDdiParticipant toParticipant() => ActiveDdiParticipant(
    drugId: drug.drugId,
    drugName: _preferredDisplayName(drug),
    ddiClass: ddiClass,
    doseTier: doseTier,
    effectiveLoad: tierLoad,
    ddiClasses: ddiClasses,
  );
}

class _EvaluatedPairHit {
  const _EvaluatedPairHit({
    required this.itemA,
    required this.itemB,
    required this.rule,
    required this.matchedClassA,
    required this.matchedClassB,
    required this.adjustedSeverity,
    required this.overlapEndH,
    required this.isRoutineDoseDowngraded,
    this.disambiguateId = false,
  });

  final _ActiveDrugDoseContext itemA;
  final _ActiveDrugDoseContext itemB;
  final DdiInteraction rule;

  /// The class pair (possibly secondary) whose rule fired.
  final String matchedClassA;
  final String matchedClassB;
  final DdiSeverity adjustedSeverity;
  final double overlapEndH;
  final bool isRoutineDoseDowngraded;

  /// True when this drug pair produced multiple mechanism hits, so the
  /// warning id must carry the mechanism to stay unique. Single-hit
  /// pairs keep the legacy `idA::idB` form.
  final bool disambiguateId;
}

class _LocalizedSummary {
  const _LocalizedSummary({
    required this.zhCn,
    required this.zhTw,
    required this.en,
    required this.ja,
  });

  final String zhCn;
  final String zhTw;
  final String en;
  final String ja;
}

double _computeContinuousTierLoad(double amountInUnit, DosageTiers tiers) {
  if (!amountInUnit.isFinite || amountInUnit <= 0) return 0.0;
  if (amountInUnit < tiers.light && tiers.light > 0) {
    return 0.15 + 0.35 * (amountInUnit / tiers.light);
  }
  if (amountInUnit < tiers.common) {
    final span = math.max(1e-9, tiers.common - tiers.light);
    return 0.50 + 0.50 * ((amountInUnit - tiers.light) / span);
  }
  if (amountInUnit < tiers.strong) {
    final span = math.max(1e-9, tiers.strong - tiers.common);
    return 1.00 + 1.00 * ((amountInUnit - tiers.common) / span);
  }
  if (amountInUnit < tiers.danger) {
    final span = math.max(1e-9, tiers.danger - tiers.strong);
    return 2.00 + 1.20 * ((amountInUnit - tiers.strong) / span);
  }
  final excess = tiers.danger > 0 ? (amountInUnit / tiers.danger - 1.0) : 0.0;
  return 3.20 + excess.clamp(0.0, 3.0);
}

/// Resolves the systemic bioavailability `F in (0, 1]` for [drug] via [route].
double resolveRouteBioavailability(DrugRecord drug, String route) {
  final r = (route.isEmpty ? 'oral' : route).trim().toLowerCase();
  final rp = drug.routeParams?[r];
  final routeF = rp?['bioavailability'];
  if (routeF != null && routeF.isFinite && routeF > 0) {
    return routeF.clamp(0.01, 1.0);
  }
  if (r == 'intravenous' || r == 'iv' || rp?['iv_bolus'] == 1) {
    return 1.0;
  }
  if (r == 'im' || r == 'sc' || r == 'injection') {
    return drug.depotModel ? 1.0 : 0.90;
  }
  final baseF = drug.parameters['bioavailability'];
  if (baseF != null && baseF.isFinite && baseF > 0) {
    return baseF.clamp(0.01, 1.0);
  }
  return 1.0;
}

/// Resolves the canonical reference route to evaluate cumulative multi-route
/// doses against [drug]'s dosage tiers.
///
/// - When all [doses] share one route with an explicit `routeDosageTiers`
///   override, keeps that route directly.
/// - When doses span multiple routes, or when the route falls back to
///   top-level `dosageTiers`, anchors to the baseline tier route (`'oral'` when
///   oral is a listed route for [drug], else `drug.routes.first.route`).
String resolveTierBaselineRoute(DrugRecord drug, List<DoseRecord> doses) {
  final distinctRoutes = <String>{
    for (final d in doses)
      (d.route.isEmpty ? 'oral' : d.route).trim().toLowerCase(),
  };
  final routeTiers = drug.routeDosageTiers;
  bool hasExplicitRouteTier(String r) {
    if (routeTiers == null || routeTiers.isEmpty) return false;
    for (final k in routeTiers.keys) {
      if (k.trim().toLowerCase() == r) return true;
    }
    return false;
  }

  if (distinctRoutes.length == 1) {
    final only = distinctRoutes.first;
    if (hasExplicitRouteTier(only)) return only;
  }

  final hasOralRoute = drug.routes.any(
    (r) => r.route.trim().toLowerCase() == 'oral',
  );
  if (hasOralRoute &&
      (drug.dosageTiers != null || hasExplicitRouteTier('oral'))) {
    return 'oral';
  }
  if (distinctRoutes.length == 1) return distinctRoutes.first;
  if (drug.routes.isNotEmpty) {
    return drug.routes.first.route.trim().toLowerCase();
  }
  return doses.isNotEmpty
      ? (doses.last.route.isEmpty ? 'oral' : doses.last.route).trim().toLowerCase()
      : 'oral';
}

/// Computes the dimensionless dose equivalence multiplier converting a mass
/// dose administered via [fromRoute] into an equivalent mass dose via
/// [toRoute] for [drug].
///
/// Prefers explicit per-route clinical potency ratios from `routeDosageTiers`
/// when both routes define distinct tiers, otherwise uses the relative
/// systemic bioavailability ratio `F(fromRoute) / F(toRoute)`.
double resolveRouteEquivalenceFactor(
  DrugRecord drug, {
  required String fromRoute,
  required String toRoute,
  double weightKg = 60.0,
}) {
  final from = (fromRoute.isEmpty ? 'oral' : fromRoute).trim().toLowerCase();
  final to = (toRoute.isEmpty ? 'oral' : toRoute).trim().toLowerCase();
  if (from == to) return 1.0;

  final routeTiers = drug.routeDosageTiers;
  if (routeTiers != null && routeTiers.isNotEmpty) {
    DosageTiers? lookup(String key) {
      for (final entry in routeTiers.entries) {
        if (entry.key.trim().toLowerCase() == key) return entry.value;
      }
      return null;
    }

    final fromTier = lookup(from) ?? (from == 'oral' ? drug.dosageTiers : null);
    final toTier = lookup(to) ?? (to == 'oral' ? drug.dosageTiers : null);
    if (fromTier != null &&
        toTier != null &&
        !identical(fromTier, toTier) &&
        fromTier.common > 0 &&
        toTier.common > 0) {
      // Same tier unit on both routes (incl. IU / seeds / µg/h): the
      // common-dose ratio needs no mass conversion at all.
      if (normalizeDoseUnitKey(fromTier.unit) ==
              normalizeDoseUnitKey(toTier.unit) &&
          fromTier.common > 0) {
        return (toTier.common / fromTier.common).clamp(0.05, 20.0);
      }
      final density = drug.parameters['density_g_per_ml'] ?? 1.0;
      final potency = drug.parameters['iu_potency_mg_per_iu'];
      final fromCommonMg = tryDoseToMg(
        fromTier.common,
        fromTier.unit,
        densityGPerMl: density,
        weightKg: weightKg,
        iuPotencyMgPerIu: potency,
      );
      final toCommonMg = tryDoseToMg(
        toTier.common,
        toTier.unit,
        densityGPerMl: density,
        weightKg: weightKg,
        iuPotencyMgPerIu: potency,
      );
      if (fromCommonMg != null &&
          toCommonMg != null &&
          fromCommonMg > 1e-9 &&
          toCommonMg > 1e-9) {
        return (toCommonMg / fromCommonMg).clamp(0.05, 20.0);
      }
      // A tier unit without a mass equivalent (IU without potency,
      // seeds, µg/h rate) falls through to the bioavailability ratio
      // instead of throwing or assuming mg.
    }
  }

  final fFrom = resolveRouteBioavailability(drug, from);
  final fTo = resolveRouteBioavailability(drug, to);
  if (fTo <= 1e-9) return 1.0;
  return (fFrom / fTo).clamp(0.05, 20.0);
}

({DoseSeverityTier? tier, double tierLoad, bool hasMeasuredDose})
_evaluateActiveDrugLoad({
  required DrugRecord drug,
  required List<DoseRecord> activeDoses,
  required double evalTimeH,
  required double weightKg,
}) {
  if (activeDoses.isEmpty) {
    return (tier: null, tierLoad: 0.0, hasMeasuredDose: false);
  }
  final baselineRoute = resolveTierBaselineRoute(drug, activeDoses);
  final tiers = getDosageTiers(drug, baselineRoute);
  if (tiers == null) {
    return (tier: null, tierLoad: 1.0, hasMeasuredDose: false);
  }
  final density = drug.parameters['density_g_per_ml'] ?? 1.0;
  final potency = drug.parameters['iu_potency_mg_per_iu'];
  var decayWeightedInTierUnit = 0.0;
  var maxSingleInTierUnit = 0.0;
  var dailyInTierUnit = 0.0;
  var anyConvertible = false;

  for (final d in activeDoses) {
    if (!d.doseAmount.isFinite || d.doseAmount <= 0) continue;
    final dt = evalTimeH > d.timestamp ? evalTimeH - d.timestamp : 0.0;
    final hl = _estimatePkHalfLifeH(drug, d.route).clamp(1.0, 168.0);
    // Keep 100% weight during the first hour (absorption/peak onset), then
    // exponential half-life decay bounded to [0.05, 1.0].
    final decayWeight = dt <= 1.0
        ? 1.0
        : math.pow(0.5, (dt - 1.0) / hl).toDouble().clamp(0.05, 1.0);
    final routeEq = resolveRouteEquivalenceFactor(
      drug,
      fromRoute: d.route,
      toRoute: baselineRoute,
      weightKg: weightKg,
    );
    // doseAmount is mg by engine convention. A tier unit without a
    // mass equivalent (IU without potency, seeds, µg/h) cannot judge
    // this dose: skip it rather than assuming mg.
    final singleInTierUnit = tryMgToDoseUnit(
      d.doseAmount * routeEq,
      tiers.unit,
      densityGPerMl: density,
      weightKg: weightKg,
      iuPotencyMgPerIu: potency,
    );
    if (singleInTierUnit == null) continue;
    anyConvertible = true;
    decayWeightedInTierUnit += singleInTierUnit * decayWeight;
    if (singleInTierUnit * decayWeight > maxSingleInTierUnit) {
      maxSingleInTierUnit = singleInTierUnit * decayWeight;
    }
    // 24 h cumulative intake (undecayed) for daily-scope / max_daily
    // judgement.
    if (dt <= 24.0) dailyInTierUnit += singleInTierUnit;
  }

  if (!anyConvertible || decayWeightedInTierUnit <= 0) {
    // Doses exist but none could be expressed in the tier unit:
    // report an unmeasured common load instead of a fabricated tier.
    return (tier: null, tierLoad: 1.0, hasMeasuredDose: false);
  }
  // Scope-aware judgement: single-scope tiers judge the decay-weighted
  // active amount as the single-dose yardstick; daily-scope tiers
  // judge the 24 h cumulative, with the largest single dose checked
  // against max_single/danger_single.
  // A still-active dose older than 24 h has no intake inside the
  // daily window; its decay-weighted remaining burden is the honest
  // proxy for the daily yardstick rather than a zero load.
  final effectiveDaily = dailyInTierUnit > 0
      ? dailyInTierUnit
      : decayWeightedInTierUnit;
  final eval = tiers.scope == 'daily'
      ? evaluateDoseLoad(
          singleAmount: maxSingleInTierUnit,
          dailyAmount: effectiveDaily,
          tiers: tiers,
        )
      : evaluateDoseLoad(
          singleAmount: decayWeightedInTierUnit,
          dailyAmount: dailyInTierUnit,
          tiers: tiers,
        );
  var load = _computeContinuousTierLoad(
    tiers.scope == 'daily' ? effectiveDaily : decayWeightedInTierUnit,
    tiers,
  );
  // Field exceedances floor the continuous load at the corresponding
  // tier anchor so dose-weighted severity sees them.
  if (eval.exceedsDangerSingle && load < 3.2) load = 3.2;
  if ((eval.exceedsMaxSingle || eval.exceedsMaxDaily) && load < 2.0) {
    load = 2.0;
  }
  return (tier: eval.tier, tierLoad: load, hasMeasuredDose: true);
}

DdiSeverity _maxSeverity(DdiSeverity a, DdiSeverity b) =>
    _kSeverityRank[a]! >= _kSeverityRank[b]! ? a : b;

({DdiSeverity severity, bool downgraded}) _evaluatePairDoseWeightedSeverity({
  required DdiInteraction rule,
  required _ActiveDrugDoseContext a,
  required _ActiveDrugDoseContext b,
}) {
  final mech = rule.mechanism?.trim();
  const sedationMechs = {'cns_sedation', 'cns_respiratory_depression'};
  if (!rule.doseWeighted ||
      (mech != null && mech.isNotEmpty && !sedationMechs.contains(mech)) ||
      !a.hasMeasuredDose ||
      !b.hasMeasuredDose) {
    return (severity: rule.severity, downgraded: false);
  }

  final tierA = a.doseTier;
  final tierB = b.doseTier;
  final anyDanger =
      tierA == DoseSeverityTier.danger || tierB == DoseSeverityTier.danger;
  final strongCount =
      (tierA == DoseSeverityTier.strong ? 1 : 0) +
      (tierB == DoseSeverityTier.strong ? 1 : 0);
  final anyStrong = strongCount > 0;
  final anyCommon =
      tierA == DoseSeverityTier.common || tierB == DoseSeverityTier.common;
  final combinedLoad = a.tierLoad + b.tierLoad;
  final weightedLoad =
      a.tierLoad * a.sedationWeight + b.tierLoad * b.sedationWeight;

  // High-lethality acute respiratory depressant pairs (e.g. opioid + BZD,
  // BZD + alcohol/GHB, opioid + alcohol/GHB, gabapentinoid + opioid/GHB):
  // NEVER downgrade below `unsafe`, and hit red `danger` at common/moderate or
  // strong/overdose levels.
  if (rule.highLethalityPair) {
    if (anyDanger || anyStrong) {
      return (severity: DdiSeverity.danger, downgraded: false);
    }
    if (rule.severity == DdiSeverity.danger) {
      if (anyCommon || combinedLoad >= 1.35) {
        return (severity: DdiSeverity.danger, downgraded: false);
      }
      // Strictly both light doses: downgrade from red danger to orange unsafe.
      return (severity: DdiSeverity.unsafe, downgraded: true);
    }
    // Base severity `unsafe` high-lethality pair (e.g. gabapentinoid + opioid):
    if (combinedLoad >= 2.2) {
      return (severity: DdiSeverity.danger, downgraded: false);
    }
    return (severity: DdiSeverity.unsafe, downgraded: false);
  }

  // Routine dose-weighted CNS sedation pairs (e.g. antipsychotic + BZD,
  // valproate + BZD, trazodone + BZD, antipsychotic + alcohol):
  if (anyDanger || strongCount >= 2 || weightedLoad >= 3.2) {
    return (severity: DdiSeverity.danger, downgraded: false);
  }
  if (anyStrong || weightedLoad >= 2.1) {
    return (severity: DdiSeverity.unsafe, downgraded: false);
  }

  if (rule.severity == DdiSeverity.unsafe) {
    // Pairs like antipsychotic/anticonvulsant/gabapentinoid + alcohol: keep
    // `unsafe` unless both doses are strictly sub-common / very light
    // (weightedLoad < 1.0, e.g. <1 standard drink + low prescription dose).
    if (anyCommon || weightedLoad >= 1.0) {
      return (severity: DdiSeverity.unsafe, downgraded: false);
    }
    return (severity: DdiSeverity.caution, downgraded: true);
  }

  return (severity: rule.severity, downgraded: false);
}

_LocalizedSummary _sedationSummaryForSeverity(
  DdiSeverity severity, {
  required bool aggregated,
}) => switch (severity) {
  DdiSeverity.danger =>
    aggregated
        ? const _LocalizedSummary(
            zhCn:
                '高危中枢与呼吸抑制叠加：检测到高危抑制剂组合或大剂量镇静叠加，存在意识丧失、断片、呕吐误吸及致命性呼吸抑制风险，切勿继续叠加并务必留意呼吸与生命体征。',
            zhTw:
                '高危中樞與呼吸抑制疊加：偵測到高危抑制劑組合或大劑量鎮靜疊加，存在意識喪失、斷片、嘔吐誤吸及致命性呼吸抑制風險，切勿繼續疊加並務必留意呼吸與生命體徵。',
            en: 'High-risk CNS & respiratory depression stacking: a high-lethality depressant combination or heavy/overdose sedative load is active, carrying severe risks of unconsciousness, aspiration, and respiratory arrest.',
            ja: '高危険の中枢・呼吸抑制重複：高危険な抑制薬の組み合わせまたは高用量鎮静の重複が検出されました。意識消失・誤嚥・致死的呼吸抑制の危険が高く、追加摂取を避け呼吸状態を確認してください。',
          )
        : const _LocalizedSummary(
            zhCn:
                '大剂量镇静叠加预警：检测到超常规/高危剂量叠加，可能引发深度镇静、共济失调、体位性低血压及呼吸抑制风险，切勿继续追加并注意生命体征。',
            zhTw:
                '大劑量鎮靜疊加預警：偵測到超常規／高危劑量疊加，可能引發深度鎮靜、共濟失調、體位性低血壓及呼吸抑制風險，切勿繼續追加並注意生命體徵。',
            en: 'Heavy-dose sedation stacking warning: high/overdose-range doses elevate risks of deep sedation, ataxia, hypotension, and respiratory depression. Do not take additional doses.',
            ja: '高用量鎮静重複の警告：高用量域での併用により深い鎮静・運動失調・低血圧・呼吸抑制の危険が高まっています。追加服用は避け体調に十分注意してください。',
          ),
  DdiSeverity.unsafe =>
    aggregated
        ? const _LocalizedSummary(
            zhCn:
                '多药中枢镇静负荷较高：当前叠加剂量可能加重深度嗜睡、共济失调、明显体位性低血压及呼吸减慢风险，请勿追加镇静剂或饮酒，并密切留意清醒度与呼吸状态。',
            zhTw:
                '多藥中樞鎮靜負荷較高：當前疊加劑量可能加重深度嗜睡、共濟失調、明顯體位性低血壓及呼吸減慢風險，請勿追加鎮靜劑或飲酒，並密切留意清醒度與呼吸狀態。',
            en: 'Elevated multi-drug CNS sedation load: combined doses heighten risks of heavy drowsiness, ataxia, orthostatic hypotension, and slowed breathing. Avoid alcohol or further sedatives and monitor alertness.',
            ja: '複数薬による中枢鎮静負荷が高まっています：強い眠気・運動失調・起立性低血圧・呼吸低下のリスクが増すため、飲酒や追加服用を避け意識と呼吸に注意してください。',
          )
        : const _LocalizedSummary(
            zhCn: '较高剂量下的镇静叠加：易加重明显嗜睡、头晕、体位性低血压与反应迟缓，请避免饮酒、驾驶或继续加量。',
            zhTw: '較高劑量下的鎮靜疊加：易加重明顯嗜睡、頭暈、體位性低血壓與反應遲緩，請避免飲酒、駕駛或繼續加量。',
            en: 'Elevated-dose additive sedation: increases risk of heavy drowsiness, orthostatic hypotension, and slowed reactions. Avoid alcohol, driving, or further dosing.',
            ja: '高めの用量による鎮静重複：強い眠気・めまい・起立性低血圧・反応低下が生じやすいため、飲酒・運転・追加服用は避けてください。',
          ),
  _ =>
    aggregated
        ? const _LocalizedSummary(
            zhCn:
                '多药常规剂量下的轻中度镇静叠加：建议留意嗜睡、头晕或起立时体位性低血压，避免饮酒或驾驶；若为医生处方方案，请勿因本提示自行停药。',
            zhTw:
                '多藥常規劑量下的輕中度鎮靜疊加：建議留意嗜睡、頭暈或起立時體位性低血壓，避免飲酒或駕駛；若為醫生處方方案，請勿因本提示自行停藥。',
            en: 'Mild-to-moderate additive sedation across routine doses: watch for drowsiness, dizziness, or orthostatic hypotension, and avoid alcohol or driving. Do not stop prescribed medications abruptly.',
            ja: '通常用量での軽〜中等度の鎮静重複：眠気・めまい・起立性低血圧に留意し、飲酒や運転を避けてください。処方薬は自己判断で中止しないでください。',
          )
        : const _LocalizedSummary(
            zhCn: '低剂量下的轻度镇静叠加：留意嗜睡、头晕或起立时体位性低血压，避免继续加量或饮酒。',
            zhTw: '低劑量下的輕度鎮靜疊加：留意嗜睡、頭暈或起立時體位性低血壓，避免繼續加量或飲酒。',
            en: 'Mild additive sedation at low doses: watch for drowsiness or orthostatic dizziness and avoid escalating doses or adding alcohol.',
            ja: '低用量での軽度な鎮静重複：眠気やめまい・立ちくらみに留意し、増量や飲酒は避けてください。',
          ),
};

const _LocalizedSummary _kAggregatedSerotoninSummary = _LocalizedSummary(
  zhCn:
      '多重血清素能药物叠加：当前多种药物共同作用于血清素通路，存在显著的血清素综合征风险（高热、震颤、心悸、出汗或意识改变），高危组合应严格避免。',
  zhTw:
      '多重血清素能藥物疊加：當前多種藥物共同作用於血清素通路，存在顯著的血清素症候群風險（高熱、震顫、心悸、出汗或意識改變），高危組合應嚴格避免。',
  en: 'Multi-agent serotonergic stacking: multiple active drugs elevate serotonin signaling, risking serotonin syndrome (hyperthermia, tremor, tachycardia, diaphoresis, confusion). Avoid contraindicated combinations.',
  ja: '複数薬によるセロトニン負荷重複：複数の活性物質がセロトニン系に重なり、セロトニン症候群（高熱・振戦・頻脈・発汗・意識変化）の危険が高まっています。禁忌併用は厳に避けてください。',
);

ActiveDdiWarning _buildSinglePairWarning(_EvaluatedPairHit pair) {
  final ids = [pair.itemA.drug.drugId, pair.itemB.drug.drugId]..sort();
  final rule = pair.rule;
  final severityChanged = pair.adjustedSeverity != rule.severity;
  final useDynamicSedationCopy =
      severityChanged && rule.mechanism == 'cns_sedation';
  final dynamicCopy = useDynamicSedationCopy
      ? _sedationSummaryForSeverity(pair.adjustedSeverity, aggregated: false)
      : null;

  return ActiveDdiWarning(
    id: pair.disambiguateId
        ? '${ids.join('::')}::${rule.mechanism ?? 'other'}'
        : ids.join('::'),
    drugAId: pair.itemA.drug.drugId,
    drugBId: pair.itemB.drug.drugId,
    drugAName: _preferredDisplayName(pair.itemA.drug),
    drugBName: _preferredDisplayName(pair.itemB.drug),
    classA: pair.matchedClassA,
    classB: pair.matchedClassB,
    severity: pair.adjustedSeverity,
    zhCnSummary: dynamicCopy?.zhCn ?? rule.zhCn,
    zhTwSummary: dynamicCopy?.zhTw ?? rule.zhTw,
    enSummary: dynamicCopy?.en ?? rule.en,
    jaSummary: dynamicCopy?.ja ?? rule.ja,
    activeUntilH: pair.overlapEndH,
    sources: rule.sources,
    reviewedAt: rule.reviewedAt,
    mechanism: rule.mechanism,
    participants: List.unmodifiable([
      pair.itemA.toParticipant(),
      pair.itemB.toParticipant(),
    ]),
    pairCount: 1,
    isDoseWeighted: rule.doseWeighted,
    isRoutineDoseDowngraded: pair.isRoutineDoseDowngraded,
  );
}

/// Evaluated hits for one drug pair, one per distinct mechanism
/// (see [lookupClassInteractions]): a pair interacting by several
/// mechanisms keeps every mechanism's result through aggregation
/// instead of only the highest-severity rule.
List<_EvaluatedPairHit> _evaluatePairHits({
  required _ActiveDrugDoseContext itemA,
  required _ActiveDrugDoseContext itemB,
  required DdiConfig config,
  required double overlapEndH,
}) {
  final matches = lookupClassInteractions(
    itemA.ddiClasses,
    itemB.ddiClasses,
    config: config,
  );
  return [
    for (final match in matches)
      () {
        final evaluated = _evaluatePairDoseWeightedSeverity(
          rule: match.rule,
          a: itemA,
          b: itemB,
        );
        return _EvaluatedPairHit(
          itemA: itemA,
          itemB: itemB,
          rule: match.rule,
          matchedClassA: match.classA,
          matchedClassB: match.classB,
          adjustedSeverity: evaluated.severity,
          overlapEndH: overlapEndH,
          isRoutineDoseDowngraded: evaluated.downgraded,
          disambiguateId: matches.length > 1,
        );
      }(),
  ];
}

List<ActiveDdiWarning> _aggregateEvaluatedPairs(
  List<_EvaluatedPairHit> pairs, {
  String? leadDrugId,
}) {
  if (pairs.isEmpty) return const [];

  final byMechanism = <String, List<_EvaluatedPairHit>>{};
  final passthrough = <_EvaluatedPairHit>[];

  for (final p in pairs) {
    final mech = p.rule.mechanism;
    if (mech != null && _kAggregatableMechanisms.contains(mech)) {
      byMechanism.putIfAbsent(mech, () => []).add(p);
    } else {
      passthrough.add(p);
    }
  }

  final out = <ActiveDdiWarning>[
    for (final p in passthrough) _buildSinglePairWarning(p),
  ];

  for (final entry in byMechanism.entries) {
    final mech = entry.key;
    final group = entry.value;
    if (group.length == 1) {
      out.add(_buildSinglePairWarning(group.first));
      continue;
    }

    // Collect distinct active participants across all pairs in this cluster.
    final ctxById = <String, _ActiveDrugDoseContext>{};
    var maxOverlapEndH = group.first.overlapEndH;
    var highestPairSeverity = group.first.adjustedSeverity;
    var anyDoseWeighted = false;
    var anyDowngraded = false;
    final mergedSources = <String>[];
    final seenSources = <String>{};
    String? latestReviewedAt;

    for (final p in group) {
      ctxById[p.itemA.drug.drugId] = p.itemA;
      ctxById[p.itemB.drug.drugId] = p.itemB;
      if (p.overlapEndH > maxOverlapEndH) {
        maxOverlapEndH = p.overlapEndH;
      }
      highestPairSeverity = _maxSeverity(
        highestPairSeverity,
        p.adjustedSeverity,
      );
      if (p.rule.doseWeighted) anyDoseWeighted = true;
      if (p.isRoutineDoseDowngraded) anyDowngraded = true;
      for (final s in p.rule.sources) {
        if (seenSources.add(s)) mergedSources.add(s);
      }
      final rev = p.rule.reviewedAt;
      if (rev != null &&
          (latestReviewedAt == null || rev.compareTo(latestReviewedAt) > 0)) {
        latestReviewedAt = rev;
      }
    }

    // Sort participants: keep leadDrugId first when evaluating a candidate
    // addition, otherwise order by potency weight & effective dose load desc.
    final sortedContexts = ctxById.values.toList()
      ..sort((a, b) {
        if (leadDrugId != null) {
          if (a.drug.drugId == leadDrugId && b.drug.drugId != leadDrugId) {
            return -1;
          }
          if (b.drug.drugId == leadDrugId && a.drug.drugId != leadDrugId) {
            return 1;
          }
        }
        final scoreA = a.tierLoad * a.sedationWeight;
        final scoreB = b.tierLoad * b.sedationWeight;
        final cmp = scoreB.compareTo(scoreA);
        if (cmp != 0) return cmp;
        return a.drug.drugId.compareTo(b.drug.drugId);
      });

    var clusterSeverity = highestPairSeverity;

    // Quantitative cluster-level escalation for multi-drug CNS sedation
    if (mech == 'cns_sedation' && anyDoseWeighted) {
      var anyDangerTier = false;
      var strongCount = 0;
      var weightedTotalLoad = 0.0;
      var measuredCount = 0;

      for (final ctx in sortedContexts) {
        if (!ctx.hasMeasuredDose) continue;
        measuredCount++;
        if (ctx.doseTier == DoseSeverityTier.danger) anyDangerTier = true;
        if (ctx.doseTier == DoseSeverityTier.strong) strongCount++;
        weightedTotalLoad += ctx.tierLoad * ctx.sedationWeight;
      }

      if (measuredCount >= 2) {
        if (anyDangerTier || strongCount >= 2 || weightedTotalLoad >= 4.2) {
          clusterSeverity = _maxSeverity(clusterSeverity, DdiSeverity.danger);
        } else if (strongCount >= 1 || weightedTotalLoad >= 2.6) {
          clusterSeverity = _maxSeverity(clusterSeverity, DdiSeverity.unsafe);
        }
      }
    }

    final summary = mech == 'cns_sedation'
        ? _sedationSummaryForSeverity(clusterSeverity, aggregated: true)
        : _kAggregatedSerotoninSummary;

    final sortedIds = ctxById.keys.toList()..sort();
    final first = sortedContexts[0];
    final second = sortedContexts[1];

    out.add(
      ActiveDdiWarning(
        id: 'agg:$mech:${sortedIds.join('+')}',
        drugAId: first.drug.drugId,
        drugBId: second.drug.drugId,
        drugAName: _preferredDisplayName(first.drug),
        drugBName: _preferredDisplayName(second.drug),
        classA: first.ddiClass,
        classB: second.ddiClass,
        severity: clusterSeverity,
        zhCnSummary: summary.zhCn,
        zhTwSummary: summary.zhTw,
        enSummary: summary.en,
        jaSummary: summary.ja,
        activeUntilH: maxOverlapEndH,
        sources: List.unmodifiable(mergedSources),
        reviewedAt: latestReviewedAt,
        mechanism: mech,
        participants: List.unmodifiable([
          for (final ctx in sortedContexts) ctx.toParticipant(),
        ]),
        pairCount: group.length,
        isDoseWeighted: anyDoseWeighted,
        isRoutineDoseDowngraded:
            anyDowngraded && clusterSeverity == DdiSeverity.caution,
      ),
    );
  }

  out.sort((a, b) {
    final rankCmp = _kSeverityRank[b.severity]!.compareTo(
      _kSeverityRank[a.severity]!,
    );
    if (rankCmp != 0) return rankCmp;
    return b.participants.length.compareTo(a.participants.length);
  });
  return out;
}

double _cypPersistenceTailH(DrugRecord drug) {
  var tail = 0.0;
  for (final r in drug.cypRoles) {
    if (r.role == CypRoleKind.inducer && r.pathway.isInducible) {
      if (tail < 336.0) tail = 336.0;
    } else if (r.role == CypRoleKind.inhibitor && r.mbi) {
      if (tail < 168.0) tail = 168.0;
    }
  }
  return tail;
}

bool _isCypMechanism(String? mech) =>
    mech == 'cyp_metabolic' || mech == 'cyp_efficacy_loss';

String _unorderedPairKey(String a, String b) =>
    a.compareTo(b) <= 0 ? '$a::$b' : '$b::$a';

/// Merges class-matrix DDI warnings with directional mechanistic CYP warnings
/// while deduplicating overlapping `cyp_metabolic` / `cyp_efficacy_loss` hits
/// for the same unordered drug pair. Orthogonal mechanisms (e.g. serotonin
/// syndrome alongside CYP2D6 prodrug blockade) are always preserved.
List<ActiveDdiWarning> _mergeAndDeduplicateCypWarnings(
  List<ActiveDdiWarning> classWarnings,
  List<ActiveDdiWarning> cypWarnings,
) {
  if (cypWarnings.isEmpty) return classWarnings;
  if (classWarnings.isEmpty) return cypWarnings;

  // Index pairwise class-matrix CYP warnings by unordered drug pair.
  final classCypByPair = <String, List<int>>{};
  for (var i = 0; i < classWarnings.length; i++) {
    final w = classWarnings[i];
    if (!_isCypMechanism(w.mechanism)) continue;
    if (w.participants.length > 2) continue;
    final key = _unorderedPairKey(w.drugAId, w.drugBId);
    classCypByPair.putIfAbsent(key, () => []).add(i);
  }

  final suppressedClassIndices = <int>{};
  final keptCyp = <ActiveDdiWarning>[];

  for (final cw in cypWarnings) {
    final key = _unorderedPairKey(cw.drugAId, cw.drugBId);
    final matchingClassIdxs = classCypByPair[key];
    if (matchingClassIdxs == null || matchingClassIdxs.isEmpty) {
      keptCyp.add(cw);
      continue;
    }

    // Check if an existing curated class-matrix CYP card already covers this
    // same polarity at equal or higher severity.
    var coveredByCurated = false;
    final cwRank = _kSeverityRank[cw.severity] ?? 0;
    for (final idx in matchingClassIdxs) {
      final mw = classWarnings[idx];
      final mwRank = _kSeverityRank[mw.severity] ?? 0;
      final samePolarity = mw.mechanism == cw.mechanism;
      if (samePolarity && mwRank >= cwRank) {
        coveredByCurated = true;
      } else if (cwRank > mwRank || !samePolarity) {
        // Mechanistic card is strictly higher severity or adds efficacyLoss
        // distinction -> suppress generic lower-rank class CYP duplicate.
        if (samePolarity) {
          suppressedClassIndices.add(idx);
        }
      }
    }
    if (!coveredByCurated) {
      keptCyp.add(cw);
    }
  }

  final merged = <ActiveDdiWarning>[
    for (var i = 0; i < classWarnings.length; i++)
      if (!suppressedClassIndices.contains(i)) classWarnings[i],
    ...keptCyp,
  ]..sort((a, b) {
    final cmp = _kSeverityRank[b.severity]!.compareTo(
      _kSeverityRank[a.severity]!,
    );
    if (cmp != 0) return cmp;
    return b.participants.length.compareTo(a.participants.length);
  });
  return merged;
}

List<ActiveDdiWarning> evaluateActiveInteractions(
  List<DoseRecord> doses,
  DrugRecord? Function(String drugId) getDrug, {
  DdiConfig config = DdiConfig.empty,
  double? nowH,
  double weightKg = 60.0,
  UserPhysiology? physiology,
  List<SimulationOutput>? pkResults,
}) {
  final effectiveWeightKg = physiology?.safeWeightKg ?? weightKg;
  final refNowH = nowH ?? (DateTime.now().millisecondsSinceEpoch / 3600000.0);
  final activeDosesByDrug = <String, List<DoseRecord>>{};
  final endHByDrug = <String, double>{};
  final drugById = <String, DrugRecord>{};
  final classesById = <String, List<String>>{};
  final cypEndHByDrug = <String, ({DrugRecord drug, double activeUntilH})>{};

  for (final d in doses) {
    final drug = getDrug(d.drugId);
    if (drug == null) continue;
    final ddiClasses = classifyDrugDdiClasses(drug);
    if (ddiClasses.isEmpty && drug.cypRoles.isEmpty) continue;
    if (refNowH < d.timestamp) continue;
    final endH = resolveDoseActiveEndH(
      drug,
      d,
      allDoses: doses,
      pkResults: pkResults,
      weightKg: effectiveWeightKg,
    );

    // MBI inhibitors (+168 h) and nuclear-receptor inducers (+336 h) remain
    // enzymatically active well after plasma clearance, so track their CYP
    // persistence window even when refNowH > plasma endH.
    if (drug.cypRoles.isNotEmpty) {
      final cypEndH = endH + _cypPersistenceTailH(drug);
      if (refNowH <= cypEndH) {
        final prevCyp = cypEndHByDrug[drug.drugId];
        if (prevCyp == null || cypEndH > prevCyp.activeUntilH) {
          cypEndHByDrug[drug.drugId] = (drug: drug, activeUntilH: cypEndH);
        }
      }
    }

    if (refNowH > endH) continue;
    if (ddiClasses.isEmpty) continue;

    // Key by the resolved record's id so doses recorded under an alias
    // entry and its canonical entry merge into one participant instead of
    // pairing with themselves.
    drugById[drug.drugId] = drug;
    classesById[drug.drugId] = ddiClasses;
    activeDosesByDrug.putIfAbsent(drug.drugId, () => []).add(d);
    final prevEnd = endHByDrug[drug.drugId];
    if (prevEnd == null || endH > prevEnd) {
      endHByDrug[drug.drugId] = endH;
    }
  }

  final contexts = <_ActiveDrugDoseContext>[];
  for (final entry in activeDosesByDrug.entries) {
    final drug = drugById[entry.key]!;
    final load = _evaluateActiveDrugLoad(
      drug: drug,
      activeDoses: entry.value,
      evalTimeH: refNowH,
      weightKg: effectiveWeightKg,
    );
    contexts.add(
      _ActiveDrugDoseContext(
        drug: drug,
        ddiClass: classesById[entry.key]!.first,
        ddiClasses: classesById[entry.key]!,
        endH: endHByDrug[entry.key]!,
        doseTier: load.tier,
        tierLoad: load.tierLoad,
        hasMeasuredDose: load.hasMeasuredDose,
      ),
    );
  }

  final pairHits = <_EvaluatedPairHit>[];
  final seenPairs = <String>{};

  for (var i = 0; i < contexts.length; i++) {
    for (var j = i + 1; j < contexts.length; j++) {
      final itemA = contexts[i];
      final itemB = contexts[j];
      final ids = [itemA.drug.drugId, itemB.drug.drugId]..sort();
      final pairKey = ids.join('::');
      if (!seenPairs.add(pairKey)) continue;
      pairHits.addAll(
        _evaluatePairHits(
          itemA: itemA,
          itemB: itemB,
          config: config,
          overlapEndH: math.min(itemA.endH, itemB.endH),
        ),
      );
    }
  }

  final aggregated = _aggregateEvaluatedPairs(pairHits);
  if (cypEndHByDrug.length < 2) return aggregated;
  final cypWarnings = buildActiveMechanisticCypWarnings(
    activeDrugs: cypEndHByDrug.values.toList(),
  );
  return _mergeAndDeduplicateCypWarnings(aggregated, cypWarnings);
}

List<ActiveDdiWarning> evaluateCandidateInteractions({
  required DrugRecord candidateDrug,
  required double candidateTimeH,
  required String candidateRoute,
  double candidateDoseMg = 0.0,
  DoseExtras? candidateExtras,
  required List<DoseRecord> existingDoses,
  required DrugRecord? Function(String drugId) getDrug,
  DdiConfig config = DdiConfig.empty,
  double weightKg = 60.0,
  UserPhysiology? physiology,
}) {
  final effectiveWeightKg = physiology?.safeWeightKg ?? weightKg;
  final candidateClasses = classifyDrugDdiClasses(candidateDrug);
  if ((candidateClasses.isEmpty && candidateDrug.cypRoles.isEmpty) ||
      candidateRoute.toLowerCase() == 'patchremove') {
    return const [];
  }

  final probeDose = DoseRecord(
    doseId: '_candidate_',
    drugId: candidateDrug.drugId,
    doseAmount: candidateDoseMg > 0 ? candidateDoseMg : 0.0,
    timestamp: candidateTimeH,
    route: candidateRoute,
    extras: candidateExtras,
  );
  final candidateEndH = resolveDoseActiveEndH(
    candidateDrug,
    probeDose,
    allDoses: existingDoses,
  );
  final candidateCypEndH = candidateEndH + _cypPersistenceTailH(candidateDrug);

  // Include any already-active prior doses of the same candidate drug so
  // repeated redosing accumulates into the candidate's active dose load.
  final candidateActiveDoses = <DoseRecord>[
    for (final d in existingDoses)
      if (d.drugId == candidateDrug.drugId &&
          d.timestamp <= candidateTimeH &&
          candidateTimeH <=
              resolveDoseActiveEndH(candidateDrug, d, allDoses: existingDoses))
        d,
    probeDose,
  ];
  final candidateLoad = _evaluateActiveDrugLoad(
    drug: candidateDrug,
    activeDoses: candidateActiveDoses,
    evalTimeH: candidateTimeH,
    weightKg: effectiveWeightKg,
  );
  final candidateCtx = candidateClasses.isEmpty
      ? null
      : _ActiveDrugDoseContext(
          drug: candidateDrug,
          ddiClass: candidateClasses.first,
          ddiClasses: candidateClasses,
          endH: candidateEndH,
          doseTier: candidateLoad.tier,
          tierLoad: candidateLoad.tierLoad,
          hasMeasuredDose: candidateLoad.hasMeasuredDose,
        );

  final otherDosesByDrug = <String, List<DoseRecord>>{};
  final otherOverlapEndByDrug = <String, double>{};
  final otherDrugById = <String, DrugRecord>{};
  final otherClassesById = <String, List<String>>{};
  final cypOthers = <String, ({DrugRecord drug, double activeUntilH})>{};

  for (final d in existingDoses) {
    if (d.drugId == candidateDrug.drugId) continue;
    final other = getDrug(d.drugId);
    if (other == null || other.drugId == candidateDrug.drugId) continue;
    final otherClasses = classifyDrugDdiClasses(other);
    if (otherClasses.isEmpty && other.cypRoles.isEmpty) continue;
    final otherEndH = resolveDoseActiveEndH(other, d, allDoses: existingDoses);
    final otherCypEndH = otherEndH + _cypPersistenceTailH(other);

    if (candidateDrug.cypRoles.isNotEmpty &&
        other.cypRoles.isNotEmpty &&
        candidateTimeH <= otherCypEndH &&
        d.timestamp <= candidateCypEndH) {
      final cypOverlap = math.min(candidateCypEndH, otherCypEndH);
      final prevCyp = cypOthers[other.drugId];
      if (prevCyp == null || cypOverlap > prevCyp.activeUntilH) {
        cypOthers[other.drugId] = (drug: other, activeUntilH: cypOverlap);
      }
    }

    if (candidateTimeH <= otherEndH && d.timestamp <= candidateEndH) {
      final overlapEnd = math.min(candidateEndH, otherEndH);
      if (otherClasses.isEmpty) continue;
      otherDrugById[other.drugId] = other;
      otherClassesById[other.drugId] = otherClasses;
      otherDosesByDrug.putIfAbsent(other.drugId, () => []).add(d);
      final prevEnd = otherOverlapEndByDrug[other.drugId];
      if (prevEnd == null || overlapEnd > prevEnd) {
        otherOverlapEndByDrug[other.drugId] = overlapEnd;
      }
    }
  }

  final pairHits = <_EvaluatedPairHit>[];
  if (candidateCtx != null) {
    for (final entry in otherDosesByDrug.entries) {
      final other = otherDrugById[entry.key]!;
      final otherClasses = otherClassesById[entry.key]!;

      final otherLoad = _evaluateActiveDrugLoad(
        drug: other,
        activeDoses: entry.value,
        evalTimeH: candidateTimeH,
        weightKg: effectiveWeightKg,
      );
      final otherCtx = _ActiveDrugDoseContext(
        drug: other,
        ddiClass: otherClasses.first,
        ddiClasses: otherClasses,
        endH: otherOverlapEndByDrug[entry.key]!,
        doseTier: otherLoad.tier,
        tierLoad: otherLoad.tierLoad,
        hasMeasuredDose: otherLoad.hasMeasuredDose,
      );
      pairHits.addAll(
        _evaluatePairHits(
          itemA: candidateCtx,
          itemB: otherCtx,
          config: config,
          overlapEndH: otherOverlapEndByDrug[entry.key]!,
        ),
      );
    }
  }

  final classWarnings = _aggregateEvaluatedPairs(
    pairHits,
    leadDrugId: candidateDrug.drugId,
  );
  if (candidateDrug.cypRoles.isEmpty || cypOthers.isEmpty) return classWarnings;

  final candCypWarnings = <ActiveDdiWarning>[];
  for (final otherEntry in cypOthers.values) {
    final pairCyp = buildActiveMechanisticCypWarnings(
      activeDrugs: [
        (drug: candidateDrug, activeUntilH: candidateCypEndH),
        otherEntry,
      ],
    );
    candCypWarnings.addAll(pairCyp);
  }
  return _mergeAndDeduplicateCypWarnings(classWarnings, candCypWarnings);
}

List<ActiveDdiWarning> evaluateBatchCandidateInteractions({
  required List<({DrugRecord drug, String route, double timeH, double doseMg})>
  candidates,
  required List<DoseRecord> existingDoses,
  required DrugRecord? Function(String drugId) getDrug,
  DdiConfig config = DdiConfig.empty,
  double weightKg = 60.0,
}) {
  if (candidates.isEmpty) return const [];

  final syntheticDoses = [
    ...existingDoses,
    for (var i = 0; i < candidates.length; i++)
      DoseRecord(
        doseId: '_batch_$i',
        drugId: candidates[i].drug.drugId,
        doseAmount: candidates[i].doseMg > 0 ? candidates[i].doseMg : 0.0,
        timestamp: candidates[i].timeH,
        route: candidates[i].route,
      ),
  ];

  final candidateDrugById = <String, DrugRecord>{
    for (final c in candidates) c.drug.drugId: c.drug,
  };
  DrugRecord? resolveAnyDrug(String id) => getDrug(id) ?? candidateDrugById[id];

  // Collect all unique overlapping pairs involving at least one candidate,
  // then aggregate once across the whole batch so a multi-drug regimen never
  // emits duplicate overlapping cluster cards.
  final pairHits = <_EvaluatedPairHit>[];
  final seenPairs = <String>{};
  final batchCypWarnings = <ActiveDdiWarning>[];
  final seenCypPairs = <String>{};

  for (final cand in candidates) {
    final candClasses = classifyDrugDdiClasses(cand.drug);
    if ((candClasses.isEmpty && cand.drug.cypRoles.isEmpty) ||
        cand.route.toLowerCase() == 'patchremove') {
      continue;
    }
    final probeDose = DoseRecord(
      doseId: '_cand_probe_',
      drugId: cand.drug.drugId,
      doseAmount: cand.doseMg > 0 ? cand.doseMg : 0.0,
      timestamp: cand.timeH,
      route: cand.route,
    );
    final candEndH = resolveDoseActiveEndH(
      cand.drug,
      probeDose,
      allDoses: syntheticDoses,
    );
    final candCypEndH = candEndH + _cypPersistenceTailH(cand.drug);
    final candActive = [
      for (final d in syntheticDoses)
        if (d.drugId == cand.drug.drugId &&
            d.timestamp <= cand.timeH &&
            cand.timeH <=
                resolveDoseActiveEndH(cand.drug, d, allDoses: syntheticDoses))
          d,
    ];
    final candLoad = _evaluateActiveDrugLoad(
      drug: cand.drug,
      activeDoses: candActive.isEmpty ? [probeDose] : candActive,
      evalTimeH: cand.timeH,
      weightKg: weightKg,
    );
    final candCtx = candClasses.isEmpty
        ? null
        : _ActiveDrugDoseContext(
            drug: cand.drug,
            ddiClass: candClasses.first,
            ddiClasses: candClasses,
            endH: candEndH,
            doseTier: candLoad.tier,
            tierLoad: candLoad.tierLoad,
            hasMeasuredDose: candLoad.hasMeasuredDose,
          );

    final otherDosesByDrug = <String, List<DoseRecord>>{};
    final otherOverlapByDrug = <String, double>{};
    final otherDrugById = <String, DrugRecord>{};
    final otherClassesById = <String, List<String>>{};
    final cypOthers = <String, ({DrugRecord drug, double activeUntilH})>{};

    for (final d in syntheticDoses) {
      if (d.drugId == cand.drug.drugId) continue;
      final other = resolveAnyDrug(d.drugId);
      if (other == null || other.drugId == cand.drug.drugId) continue;
      final otherClasses = classifyDrugDdiClasses(other);
      if (otherClasses.isEmpty && other.cypRoles.isEmpty) continue;
      final otherEndH = resolveDoseActiveEndH(
        other,
        d,
        allDoses: syntheticDoses,
      );
      final otherCypEndH = otherEndH + _cypPersistenceTailH(other);

      if (cand.drug.cypRoles.isNotEmpty &&
          other.cypRoles.isNotEmpty &&
          cand.timeH <= otherCypEndH &&
          d.timestamp <= candCypEndH) {
        final cypOverlap = math.min(candCypEndH, otherCypEndH);
        final prevCyp = cypOthers[other.drugId];
        if (prevCyp == null || cypOverlap > prevCyp.activeUntilH) {
          cypOthers[other.drugId] = (drug: other, activeUntilH: cypOverlap);
        }
      }

      if (cand.timeH <= otherEndH && d.timestamp <= candEndH) {
        final overlapEnd = math.min(candEndH, otherEndH);
        if (otherClasses.isEmpty) continue;
        otherDrugById[other.drugId] = other;
        otherClassesById[other.drugId] = otherClasses;
        otherDosesByDrug.putIfAbsent(other.drugId, () => []).add(d);
        final prevEnd = otherOverlapByDrug[other.drugId];
        if (prevEnd == null || overlapEnd > prevEnd) {
          otherOverlapByDrug[other.drugId] = overlapEnd;
        }
      }
    }

    if (cand.drug.cypRoles.isNotEmpty) {
      for (final otherEntry in cypOthers.values) {
        final ids = [cand.drug.drugId, otherEntry.drug.drugId]..sort();
        if (!seenCypPairs.add(ids.join('::'))) continue;
        batchCypWarnings.addAll(
          buildActiveMechanisticCypWarnings(
            activeDrugs: [
              (drug: cand.drug, activeUntilH: candCypEndH),
              otherEntry,
            ],
          ),
        );
      }
    }

    if (candCtx != null) {
      for (final entry in otherDosesByDrug.entries) {
        final other = otherDrugById[entry.key]!;
        final otherClasses = otherClassesById[entry.key]!;
        final ids = [cand.drug.drugId, other.drugId]..sort();
        final pairKey = ids.join('::');
        if (!seenPairs.add(pairKey)) continue;

        final otherLoad = _evaluateActiveDrugLoad(
          drug: other,
          activeDoses: entry.value,
          evalTimeH: cand.timeH,
          weightKg: weightKg,
        );
        final otherCtx = _ActiveDrugDoseContext(
          drug: other,
          ddiClass: otherClasses.first,
          ddiClasses: otherClasses,
          endH: otherOverlapByDrug[entry.key]!,
          doseTier: otherLoad.tier,
          tierLoad: otherLoad.tierLoad,
          hasMeasuredDose: otherLoad.hasMeasuredDose,
        );
        pairHits.addAll(
          _evaluatePairHits(
            itemA: candCtx,
            itemB: otherCtx,
            config: config,
            overlapEndH: otherOverlapByDrug[entry.key]!,
          ),
        );
      }
    }
  }

  final classWarnings = _aggregateEvaluatedPairs(pairHits);
  return _mergeAndDeduplicateCypWarnings(classWarnings, batchCypWarnings);
}
