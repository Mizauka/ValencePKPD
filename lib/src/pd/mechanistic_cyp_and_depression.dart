import 'dart:math' as math;
import 'dart:typed_data';

import '../types.dart';
import '../units.dart';
import 'ddi.dart';
import 'effect_curve.dart';
import 'tolerance.dart' show estimateSubstanceEc50;

/// Polarity of a directional enzyme/transporter pharmacokinetic interaction
/// (`spec/30` §30.17, ICH M12).
enum CypInteractionPolarity {
  /// Perpetrator inhibits systemic clearance of victim (or induces prodrug
  /// activation) -> plasma/active exposure rises -> toxicity hazard.
  exposureIncrease('exposure_increase'),

  /// Perpetrator induces systemic clearance of victim, OR inhibits prodrug
  /// bioactivation (e.g. fluoxetine/paroxetine inhibiting codeine/tramadol via
  /// CYP2D6) -> active exposure drops -> loss of efficacy.
  efficacyLoss('efficacy_loss');

  const CypInteractionPolarity(this.id);
  final String id;
}

/// One directional (`perpetrator -> victim`) enzyme or transporter PK finding.
class MechanisticCypFinding {
  const MechanisticCypFinding({
    required this.perpetratorId,
    required this.perpetratorName,
    required this.victimId,
    required this.victimName,
    required this.pathway,
    required this.perpetratorRole,
    required this.perpetratorTier,
    required this.victimTier,
    required this.victimFm,
    required this.isProdrugActivation,
    required this.isMbi,
    required this.polarity,
    required this.severity,
    required this.zhCnSummary,
    required this.zhTwSummary,
    required this.enSummary,
    required this.jaSummary,
    this.sources = const [],
  });

  final String perpetratorId;
  final String perpetratorName;
  final String victimId;
  final String victimName;
  final CypPathway pathway;
  final CypRoleKind perpetratorRole;
  final CypRoleTier perpetratorTier;
  final CypRoleTier victimTier;
  final double victimFm;
  final bool isProdrugActivation;
  final bool isMbi;
  final CypInteractionPolarity polarity;
  final DdiSeverity severity;

  final String zhCnSummary;
  final String zhTwSummary;
  final String enSummary;
  final String jaSummary;
  final List<String> sources;

  bool get isPersistent => isMbi || perpetratorRole == CypRoleKind.inducer;

  String get mechanismKey => polarity == CypInteractionPolarity.efficacyLoss
      ? 'cyp_efficacy_loss'
      : 'cyp_metabolic';
}

const String _kMechanisticCypDefaultProvenance =
    'Mechanistic CYP pathway inference (enzyme-class model; verify pair-specific clinical label)';

DdiSeverity? _ichM12PkSeverity({
  required CypRoleTier perpetrator,
  required CypRoleTier victim,
  required double victimFm,
  required CypInteractionPolarity polarity,
}) {
  // Minor substrate pathway (fm < 0.25) on a non-NTI drug yields < 1.33x AUC
  // shift even under strong inhibition -> at most caution, never unsafe.
  if (victimFm < 0.25 && victim != CypRoleTier.narrowTi) {
    return perpetrator == CypRoleTier.strong ? DdiSeverity.caution : null;
  }

  // Distinguish efficacy loss (induction of clearance or prodrug blockade)
  // from acute exposure-increase toxicity: non-NTI efficacy loss caps at
  // caution while strong NTI efficacy loss (e.g. anticonvulsant failure) is unsafe.
  if (polarity == CypInteractionPolarity.efficacyLoss) {
    return switch ((perpetrator, victim)) {
      (CypRoleTier.strong, CypRoleTier.narrowTi) => DdiSeverity.unsafe,
      (
        CypRoleTier.strong,
        CypRoleTier.sensitive ||
            CypRoleTier.moderateSensitive ||
            CypRoleTier.substrate,
      ) =>
        DdiSeverity.caution,
      (CypRoleTier.moderate, CypRoleTier.narrowTi) => DdiSeverity.caution,
      (
        CypRoleTier.moderate,
        CypRoleTier.sensitive || CypRoleTier.moderateSensitive,
      ) =>
        DdiSeverity.caution,
      _ => null,
    };
  }

  return switch ((perpetrator, victim)) {
    (CypRoleTier.strong, CypRoleTier.narrowTi) => DdiSeverity.danger,
    (
      CypRoleTier.strong,
      CypRoleTier.sensitive ||
          CypRoleTier.moderateSensitive ||
          CypRoleTier.substrate,
    ) =>
      DdiSeverity.unsafe,
    (CypRoleTier.moderate, CypRoleTier.narrowTi) => DdiSeverity.unsafe,
    (
      CypRoleTier.moderate,
      CypRoleTier.sensitive ||
          CypRoleTier.moderateSensitive ||
          CypRoleTier.substrate,
    ) =>
      DdiSeverity.caution,
    (CypRoleTier.weak, CypRoleTier.narrowTi) => DdiSeverity.caution,
    (CypRoleTier.weak, CypRoleTier.sensitive) when victimFm >= 0.50 =>
      DdiSeverity.caution,
    _ => null,
  };
}

const Map<DdiSeverity, int> _kSevRank = {
  DdiSeverity.lowRisk: 0,
  DdiSeverity.synergy: 1,
  DdiSeverity.caution: 2,
  DdiSeverity.unsafe: 3,
  DdiSeverity.danger: 4,
};

({String zhCn, String zhTw, String en, String ja}) _formatCypSummary({
  required String perpName,
  required String vicName,
  required CypRoleSpec perp,
  required CypRoleSpec vic,
  required CypInteractionPolarity polarity,
}) {
  final pw = perp.pathway.id;
  final isStrong = perp.tier == CypRoleTier.strong;
  final isInhib = perp.role == CypRoleKind.inhibitor;
  final strengthEn = isStrong
      ? 'Strong'
      : (perp.tier == CypRoleTier.moderate ? 'Moderate' : 'Weak');
  final strengthZhCn = isStrong
      ? '强效'
      : (perp.tier == CypRoleTier.moderate ? '中效' : '弱效');
  final strengthZhTw = isStrong
      ? '強效'
      : (perp.tier == CypRoleTier.moderate ? '中效' : '弱效');
  final strengthJa = isStrong
      ? '強力'
      : (perp.tier == CypRoleTier.moderate ? '中等度' : '軽度');

  if (vic.prodrugActivation) {
    if (polarity == CypInteractionPolarity.efficacyLoss) {
      return (
        zhCn:
            '$perpName 为 $pw $strengthZhCn抑制剂，会阻断前药 $vicName 的体内生物活化，显著削弱或抵消其活性药效（切勿因疗效不足而自行盲目加量）。',
        zhTw:
            '$perpName 為 $pw $strengthZhTw抑制劑，會阻斷前驅藥 $vicName 的體內生物活化，顯著削弱或抵消其活性藥效（切勿因療效不足而自行盲目加量）。',
        en: '$strengthEn $pw inhibition by $perpName blocks bioactivation of prodrug $vicName, markedly reducing active efficacy (do not escalate dose to compensate).',
        ja: '$perpName による$strengthJaな $pw 阻害によりプロドラッグ $vicName の生体内活性化が妨げられ、薬効が著しく減弱するおそれがあります（自己判断で増量しないでください）。',
      );
    }
    return (
      zhCn:
          '$perpName 为 $pw $strengthZhCn诱导剂，会加速前药 $vicName 向活性代谢物转化，升高活性峰值与不良反应风险。',
      zhTw:
          '$perpName 為 $pw $strengthZhTw誘導劑，會加速前驅藥 $vicName 向活性代謝物轉化，升高活性峰值與不良反應風險。',
      en: '$strengthEn $pw induction by $perpName accelerates bioactivation of $vicName, raising active metabolite exposure.',
      ja: '$perpName による$strengthJaな $pw 誘導により $vicName の活性代謝物への変換が加速し、曝露量が上昇するおそれがあります。',
    );
  }

  if (polarity == CypInteractionPolarity.efficacyLoss) {
    return (
      zhCn:
          '$perpName 为 $pw $strengthZhCn诱导剂，会加速 $vicName 代谢清除、显著降低其血药浓度，可能导致疗效下降或撤药反应。',
      zhTw:
          '$perpName 為 $pw $strengthZhTw誘導劑，會加速 $vicName 代謝清除、顯著降低其血藥濃度，可能導致療效下降或撤藥反應。',
      en: '$perpName induces $pw (${strengthEn.toLowerCase()}), accelerating clearance of $vicName and risking reduced efficacy.',
      ja: '$perpName の$strengthJaな $pw 誘導作用により $vicName の代謝クリアランスが亢進し、血中濃度低下・効果減弱のリスクがあります。',
    );
  }

  final ntiTagZhCn = vic.tier == CypRoleTier.narrowTi ? '（窄治疗窗药物）' : '';
  final ntiTagZhTw = vic.tier == CypRoleTier.narrowTi ? '（窄治療窗藥物）' : '';
  final ntiTagEn = vic.tier == CypRoleTier.narrowTi
      ? ' (narrow-therapeutic-index substrate)'
      : '';
  final ntiTagJa = vic.tier == CypRoleTier.narrowTi ? '（治療域の狭い薬剤）' : '';
  final mbiNoteZhCn = perp.mbi ? '（机理型不可逆抑制，停药后仍持续数日）' : '';
  final mbiNoteZhTw = perp.mbi ? '（機理型不可逆抑制，停藥後仍持續數日）' : '';
  final mbiNoteEn = perp.mbi
      ? ' (mechanism-based inactivation persists for days after stopping)'
      : '';
  final mbiNoteJa = perp.mbi ? '（不可逆的阻害のため中止後も数日間持続）' : '';

  assert(isInhib);
  return (
    zhCn:
        '$perpName 为 $pw $strengthZhCn抑制剂$mbiNoteZhCn，会减慢 $vicName$ntiTagZhCn 的代谢清除，导致血药暴露升高与毒性蓄积风险。',
    zhTw:
        '$perpName 為 $pw $strengthZhTw抑制劑$mbiNoteZhTw，會減慢 $vicName$ntiTagZhTw 的代謝清除，導致血藥暴露升高與毒性蓄積風險。',
    en: '$perpName inhibits $pw (${strengthEn.toLowerCase()})$mbiNoteEn, raising plasma exposure of $vicName$ntiTagEn and toxicity risk.',
    ja: '$perpName による$strengthJaな $pw 阻害$mbiNoteJaにより $vicName$ntiTagJaのクリアランスが低下し、血中濃度上昇・中毒リスクが高まります。',
  );
}

/// Evaluates directional (`A -> B` and `B -> A`) mechanistic enzyme/transporter
/// PK interactions between two [DrugRecord] entries (`spec/30` §30.17).
List<MechanisticCypFinding> evaluateMechanisticCypPair(
  DrugRecord drugA,
  DrugRecord drugB,
) {
  if (drugA.drugId == drugB.drugId ||
      drugA.cypRoles.isEmpty ||
      drugB.cypRoles.isEmpty) {
    return const [];
  }

  final out = <MechanisticCypFinding>[];
  final directions = [(drugA, drugB), (drugB, drugA)];

  for (final (perpDrug, vicDrug) in directions) {
    final perpName = perpDrug.zhName?.isNotEmpty == true
        ? perpDrug.zhName!
        : perpDrug.name;
    final vicName = vicDrug.zhName?.isNotEmpty == true
        ? vicDrug.zhName!
        : vicDrug.name;
    for (final perp in perpDrug.cypRoles) {
      if (perp.role != CypRoleKind.inhibitor &&
          perp.role != CypRoleKind.inducer) {
        continue;
      }
      // CYP2D6 is non-inducible by nuclear receptors; ignore erroneous inducers.
      if (perp.role == CypRoleKind.inducer && !perp.pathway.isInducible) {
        continue;
      }
      for (final vic in vicDrug.cypRoles) {
        if (vic.role != CypRoleKind.substrate || vic.pathway != perp.pathway) {
          continue;
        }
        final isEffLoss = vic.prodrugActivation
            ? perp.role == CypRoleKind.inhibitor
            : perp.role == CypRoleKind.inducer;
        final polarity = isEffLoss
            ? CypInteractionPolarity.efficacyLoss
            : CypInteractionPolarity.exposureIncrease;
        final sev = _ichM12PkSeverity(
          perpetrator: perp.tier,
          victim: vic.tier,
          victimFm: vic.effectiveFm,
          polarity: polarity,
        );
        if (sev == null) continue;
        final copy = _formatCypSummary(
          perpName: perpName,
          vicName: vicName,
          perp: perp,
          vic: vic,
          polarity: polarity,
        );
        final sources = <String>[
          _kMechanisticCypDefaultProvenance,
          if (perp.source != null) perp.source!,
          if (vic.source != null && vic.source != perp.source) vic.source!,
        ];
        out.add(
          MechanisticCypFinding(
            perpetratorId: perpDrug.drugId,
            perpetratorName: perpName,
            victimId: vicDrug.drugId,
            victimName: vicName,
            pathway: perp.pathway,
            perpetratorRole: perp.role,
            perpetratorTier: perp.tier,
            victimTier: vic.tier,
            victimFm: vic.effectiveFm,
            isProdrugActivation: vic.prodrugActivation,
            isMbi: perp.mbi,
            polarity: polarity,
            severity: sev,
            zhCnSummary: copy.zhCn,
            zhTwSummary: copy.zhTw,
            enSummary: copy.en,
            jaSummary: copy.ja,
            sources: List.unmodifiable(sources),
          ),
        );
      }
    }
  }

  out.sort((x, y) => _kSevRank[y.severity]!.compareTo(_kSevRank[x.severity]!));
  return out;
}

/// Converts directional [MechanisticCypFinding] hits across active drugs into
/// standard [ActiveDdiWarning] records so client banners and candidate gates
/// surface CYP metabolic & prodrug-inactivation hazards seamlessly.
List<ActiveDdiWarning> buildActiveMechanisticCypWarnings({
  required List<({DrugRecord drug, double activeUntilH})> activeDrugs,
}) {
  if (activeDrugs.length < 2) return const [];
  final out = <ActiveDdiWarning>[];
  final seenIds = <String>{};

  for (var i = 0; i < activeDrugs.length; i++) {
    for (var j = i + 1; j < activeDrugs.length; j++) {
      final a = activeDrugs[i];
      final b = activeDrugs[j];
      final findings = evaluateMechanisticCypPair(a.drug, b.drug);
      for (final f in findings) {
        final overlapEnd = f.isPersistent
            ? math.max(a.activeUntilH, b.activeUntilH)
            : math.min(a.activeUntilH, b.activeUntilH);
        final warnId =
            'cyp:${f.perpetratorId}->${f.victimId}:${f.pathway.id}:${f.polarity.id}';
        if (!seenIds.add(warnId)) continue;
        out.add(
          ActiveDdiWarning(
            id: warnId,
            drugAId: f.perpetratorId,
            drugBId: f.victimId,
            drugAName: f.perpetratorName,
            drugBName: f.victimName,
            classA: '${f.pathway.id}_${f.perpetratorRole.id}',
            classB: '${f.pathway.id}_substrate',
            severity: f.severity,
            zhCnSummary: f.zhCnSummary,
            zhTwSummary: f.zhTwSummary,
            enSummary: f.enSummary,
            jaSummary: f.jaSummary,
            activeUntilH: overlapEnd,
            sources: f.sources.isNotEmpty
                ? f.sources
                : const [_kMechanisticCypDefaultProvenance],
            reviewedAt: '2027-01-01',
            mechanism: f.mechanismKey,
            participants: [
              ActiveDdiParticipant(
                drugId: f.perpetratorId,
                drugName: f.perpetratorName,
                ddiClass: '${f.pathway.id}_${f.perpetratorRole.id}',
              ),
              ActiveDdiParticipant(
                drugId: f.victimId,
                drugName: f.victimName,
                ddiClass: '${f.pathway.id}_substrate',
              ),
            ],
          ),
        );
      }
    }
  }
  out.sort((x, y) => _kSevRank[y.severity]!.compareTo(_kSevRank[x.severity]!));
  return out;
}

/// Time-resolved hepatic enzyme clearance & prodrug-activation multipliers
/// (`clMult(t)`, `prodrugActMult(t)`) derived from co-administered CYP
/// inhibitors/inducers with explicit enzyme affinity (`c50_nm` / `ki_nm`).
///
/// Follows the Rowland-Matin parallel-pathway model:
/// - Perpetrator enzyme engagement requires explicit `c50_nm` (converted to
///   plasma display units, scaled by `fu_plasma` when supplied so unbound
///   concentration `C_u = C * fu` is compared against unbound `Ki`/`EC50`).
/// - Multiple external perpetrators on one pathway combine via multiplicative
///   residual enzyme activity `1 - prod_{p != v} (1 - inh_p(t))` (inhibitors)
///   and additive fold-induction delta (inducers, `tau_ind = 96 h`).
/// - Parallel hepatic clearance pathways on victim `v` sum cleanly:
///   `clMult(t) = (1 - sum_r fm_r) + sum_r (fm_r * pathMult_r(t))`.
/// - Past `gridH.last`, multipliers decay smoothly back to `1.0` instead of
///   freezing permanently.
class DynamicCypModulationProfile {
  const DynamicCypModulationProfile({
    required this.gridH,
    required this.clMultByGroupId,
    required this.prodrugActMultByGroupId,
  });

  final List<double> gridH;
  final Map<String, Float64List> clMultByGroupId;
  final Map<String, Float64List> prodrugActMultByGroupId;

  bool get hasAnyModulation =>
      clMultByGroupId.isNotEmpty || prodrugActMultByGroupId.isNotEmpty;

  double clMultAt(String groupId, double timeH) =>
      _interp(gridH, clMultByGroupId[groupId], timeH);

  double prodrugActMultAt(String groupId, double timeH) =>
      _interp(gridH, prodrugActMultByGroupId[groupId], timeH);

  static double _interp(List<double> xs, Float64List? ys, double t) {
    if (ys == null || xs.isEmpty || ys.length != xs.length) return 1.0;
    if (t <= xs.first) return ys.first;
    if (t >= xs.last) {
      // Decay smoothly back toward unmodulated baseline (1.0) past grid end
      // so long-half-life victims are never frozen at peak inhibition/induction.
      final dt = t - xs.last;
      return 1.0 + (ys.last - 1.0) * math.exp(-dt / 72.0);
    }
    var lo = 0;
    var hi = xs.length - 1;
    while (lo + 1 < hi) {
      final mid = (lo + hi) >> 1;
      if (xs[mid] <= t) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final span = xs[hi] - xs[lo];
    if (span <= 1e-9) return ys[lo];
    final frac = ((t - xs[lo]) / span).clamp(0.0, 1.0);
    return ys[lo] + (ys[hi] - ys[lo]) * frac;
  }
}

/// Computes [DynamicCypModulationProfile] from unmodulated baseline PK curves
/// [baselineSims] and active [drugsById].
///
/// Quantitative PK curve modulation requires explicit enzyme affinity
/// (`c50_nm` / `ki_nm`) and valid `molecular_weight` on the perpetrator role
/// so subjective CNS `EC50` is never mistaken for hepatic enzyme `Ki`. Roles
/// without `c50_nm` still emit full qualitative warnings via
/// [evaluateMechanisticCypPair].
DynamicCypModulationProfile? computeDynamicCypModulation({
  required List<SimulationOutput> baselineSims,
  required Map<String, DrugRecord> drugsById,
  required double weightKg,
}) {
  if (baselineSims.length < 2) return null;

  final perpetrators =
      <
        ({
          String groupId,
          DrugRecord drug,
          SimulationOutput sim,
          List<CypRoleSpec> roles,
        })
      >[];
  final victims =
      <
        ({
          String groupId,
          DrugRecord drug,
          SimulationOutput sim,
          List<CypRoleSpec> roles,
        })
      >[];

  final activePathways = <CypPathway>{};

  for (final sim in baselineSims) {
    DrugRecord? matched;
    for (final dr in drugsById.values) {
      final gid = dr.groupId.isNotEmpty ? dr.groupId : dr.drugId;
      if (gid == sim.groupId && dr.cypRoles.isNotEmpty) {
        matched = dr;
        break;
      }
    }
    if (matched == null) continue;
    final pRoles = matched.cypRoles.where((r) {
      if (r.role != CypRoleKind.inhibitor && r.role != CypRoleKind.inducer) {
        return false;
      }
      if (!r.pathway.isHepaticClearanceEnzyme) return false;
      if (r.role == CypRoleKind.inducer && !r.pathway.isInducible) return false;
      // Require explicit enzyme affinity (`c50_nm` / `ki_nm`) + MW for
      // quantitative PK curve modulation.
      return r.c50Nm != null &&
          r.c50Nm! > 0 &&
          matched!.molecularWeight > 0;
    }).toList();
    final vRoles = matched.cypRoles
        .where(
          (r) =>
              r.role == CypRoleKind.substrate &&
              r.pathway.isHepaticClearanceEnzyme,
        )
        .toList();
    if (pRoles.isNotEmpty) {
      for (final r in pRoles) {
        activePathways.add(r.pathway);
      }
      perpetrators.add((
        groupId: sim.groupId,
        drug: matched,
        sim: sim,
        roles: pRoles,
      ));
    }
    if (vRoles.isNotEmpty) {
      victims.add((
        groupId: sim.groupId,
        drug: matched,
        sim: sim,
        roles: vRoles,
      ));
    }
  }

  if (perpetrators.isEmpty || victims.isEmpty) return null;

  final relevantVictims = victims
      .where(
        (v) => v.roles.any(
          (r) =>
              activePathways.contains(r.pathway) &&
              perpetrators.any(
                (p) =>
                    p.groupId != v.groupId &&
                    p.roles.any((pr) => pr.pathway == r.pathway),
              ),
        ),
      )
      .toList();
  if (relevantVictims.isEmpty) return null;

  var minT = double.infinity;
  var maxT = double.negativeInfinity;
  for (final s in baselineSims) {
    if (s.timeH.isNotEmpty) {
      if (s.timeH.first < minT) minT = s.timeH.first;
      if (s.timeH.last > maxT) maxT = s.timeH.last;
    }
  }
  if (!minT.isFinite || !maxT.isFinite || maxT <= minT) return null;

  final span = maxT - minT;
  final stepH = math.max(0.25, span / 720.0);
  final grid = <double>[];
  for (var t = minT; t < maxT; t += stepH) {
    grid.add(t);
  }
  grid.add(maxT);
  final n = grid.length;

  // Store each perpetrator's modulation trace separately by `(groupId, pathway)`
  // so victims NEVER receive self-inhibition/self-induction leakage from their
  // own group and multiple external perpetrators combine multiplicatively.
  final inhibCurves =
      <CypPathway, List<({String groupId, Float64List values})>>{};
  final inducCurves =
      <CypPathway, List<({String groupId, Float64List values})>>{};

  for (final p in perpetrators) {
    for (final role in p.roles) {
      // 1 nM = 1e-6 mmol/L.
      final c50 = tryConvertConcentration(
        role.c50Nm! * 1e-6,
        'mmol/L',
        p.sim.displayUnit,
        p.drug.molecularWeight,
      );
      if (c50 == null || !c50.isFinite || c50 <= 1e-9) continue;
      final fu = role.fuPlasma ?? 1.0;

      if (role.role == CypRoleKind.inhibitor) {
        final arr = Float64List(n);
        var mbiState = 0.0;
        const tauMbiDecayH = 36.0;
        for (var i = 0; i < n; i++) {
          final t = grid[i];
          final cUnbound =
              _interpList(p.sim.timeH, p.sim.concentrations, t) * fu;
          final occ =
              cUnbound > 0 ? (cUnbound / (cUnbound + c50)).clamp(0.0, 1.0) : 0.0;
          var val = role.tier.inhibitionMax * occ;
          if (role.mbi && i > 0) {
            final dt = grid[i] - grid[i - 1];
            mbiState = math.max(val, mbiState * math.exp(-dt / tauMbiDecayH));
            val = mbiState;
          } else {
            mbiState = val;
          }
          arr[i] = val.clamp(0.0, 0.98);
        }
        inhibCurves
            .putIfAbsent(role.pathway, () => [])
            .add((groupId: p.groupId, values: arr));
      } else if (role.role == CypRoleKind.inducer) {
        final arr = Float64List(n);
        // Transcriptional nuclear-receptor enzyme induction & de-induction
        // operate on a ~96 h (~4-day time constant, ~95% at 12 days) clock.
        var indState = 0.0;
        const tauIndH = 96.0;
        for (var i = 0; i < n; i++) {
          final t = grid[i];
          final cUnbound =
              _interpList(p.sim.timeH, p.sim.concentrations, t) * fu;
          final occ =
              cUnbound > 0 ? (cUnbound / (cUnbound + c50)).clamp(0.0, 1.0) : 0.0;
          final target = role.tier.inductionMax * occ;
          if (i == 0) {
            indState = target;
          } else {
            final dt = grid[i] - grid[i - 1];
            indState = target + (indState - target) * math.exp(-dt / tauIndH);
          }
          arr[i] = indState;
        }
        inducCurves
            .putIfAbsent(role.pathway, () => [])
            .add((groupId: p.groupId, values: arr));
      }
    }
  }

  final clMap = <String, Float64List>{};
  final actMap = <String, Float64List>{};

  for (final v in relevantVictims) {
    final clArr = Float64List(n)..fillRange(0, n, 1.0);
    final actArr = Float64List(n)..fillRange(0, n, 1.0);
    var anyClDeviation = false;
    var anyActDeviation = false;

    final clearanceRoles = <CypRoleSpec>[];
    final prodrugRoles = <CypRoleSpec>[];
    for (final r in v.roles) {
      if (r.prodrugActivation) {
        prodrugRoles.add(r);
      } else {
        clearanceRoles.add(r);
      }
    }

    // Normalize parallel clearance fm_r if sum > 1.0 so Rowland-Matin sum
    // remains physically bounded.
    var totalClearFm = 0.0;
    for (final r in clearanceRoles) {
      totalClearFm += r.effectiveFm.clamp(0.0, 1.0);
    }
    final fmNormScale = totalClearFm > 1.0 ? (1.0 / totalClearFm) : 1.0;
    final residualNonCypFm = math.max(0.0, 1.0 - totalClearFm * fmNormScale);

    // Helper: combine all EXTERNAL perpetrators (`p.groupId != v.groupId`) on `pw`.
    ({double inh, double ind}) externalEffect(CypPathway pw, int i) {
      var remActivity = 1.0;
      final inhs = inhibCurves[pw];
      if (inhs != null) {
        for (final c in inhs) {
          if (c.groupId == v.groupId) continue;
          remActivity *= (1.0 - c.values[i]).clamp(0.02, 1.0);
        }
      }
      final combinedInh = (1.0 - remActivity).clamp(0.0, 0.98);

      var combinedInd = 0.0;
      final inds = inducCurves[pw];
      if (inds != null) {
        for (final c in inds) {
          if (c.groupId == v.groupId) continue;
          combinedInd += c.values[i];
        }
      }
      return (inh: combinedInh, ind: combinedInd.clamp(0.0, 8.0));
    }

    if (clearanceRoles.isNotEmpty) {
      for (var i = 0; i < n; i++) {
        var sumCl = residualNonCypFm;
        for (final r in clearanceRoles) {
          final fm = r.effectiveFm.clamp(0.0, 1.0) * fmNormScale;
          final eff = externalEffect(r.pathway, i);
          final pathMult = math.max(0.02, (1.0 - eff.inh) * (1.0 + eff.ind));
          sumCl += fm * pathMult;
        }
        final clMult = math.max(0.05, sumCl);
        clArr[i] = clMult;
        if ((clMult - 1.0).abs() > 1e-3) anyClDeviation = true;
      }
    }

    if (prodrugRoles.isNotEmpty) {
      var totalProdFm = 0.0;
      for (final r in prodrugRoles) {
        totalProdFm += r.effectiveFm.clamp(0.0, 1.0);
      }
      final prodScale = totalProdFm > 1.0 ? (1.0 / totalProdFm) : 1.0;
      final residualProdFm = math.max(0.0, 1.0 - totalProdFm * prodScale);
      for (var i = 0; i < n; i++) {
        var sumAct = residualProdFm;
        for (final r in prodrugRoles) {
          final fm = r.effectiveFm.clamp(0.0, 1.0) * prodScale;
          final eff = externalEffect(r.pathway, i);
          final pathMult = math.max(0.02, (1.0 - eff.inh) * (1.0 + 0.5 * eff.ind));
          sumAct += fm * pathMult;
        }
        final actMult = math.max(0.05, sumAct);
        actArr[i] = actMult;
        if ((actMult - 1.0).abs() > 1e-3) anyActDeviation = true;
      }
    }

    if (anyClDeviation) {
      clMap[v.groupId] = clArr;
    }
    if (anyActDeviation) {
      actMap[v.groupId] = actArr;
    }
  }

  if (clMap.isEmpty && actMap.isEmpty) return null;
  return DynamicCypModulationProfile(
    gridH: grid,
    clMultByGroupId: clMap,
    prodrugActMultByGroupId: actMap,
  );
}

double _interpList(List<double> xs, List<double> ys, double t) {
  final n = math.min(xs.length, ys.length);
  if (n == 0 || t < xs.first || t > xs[n - 1]) return 0.0;
  if (n == 1) return ys.first;
  var lo = 0;
  var hi = n - 1;
  while (lo + 1 < hi) {
    final mid = (lo + hi) >> 1;
    if (xs[mid] <= t) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  final span = xs[hi] - xs[lo];
  if (span <= 1e-9) return ys[lo];
  final frac = ((t - xs[lo]) / span).clamp(0.0, 1.0);
  return ys[lo] + (ys[hi] - ys[lo]) * frac;
}

/// Mechanism family contributing to additive CNS / pre-Bötzinger respiratory
/// depression (`CombinedDepression.swift` adaptation under GPL-3.0).
enum DepressantMechanismFamily {
  /// Brainstem mu-opioid respiratory drive suppression (anchor weight `1.0`).
  muOpioid('mu_opioid', 1.0),

  /// GABA-A PAM / GABA-B / barbiturate / ethanol / GHB (`0.80`).
  gabaergic('gabaergic', 0.80),

  /// Alpha-2-delta gabapentinoids (`0.50`).
  gabapentinoid('gabapentinoid', 0.50),

  /// NMDA dissociatives (`0.35`).
  dissociative('dissociative', 0.35),

  /// Sedating antihistamines, antipsychotics, sedating antidepressants,
  /// central muscle relaxants, orexin antagonists, alpha-2 agonists (`0.30`).
  sedatingOther('sedating_other', 0.30);

  const DepressantMechanismFamily(this.id, this.weight);
  final String id;
  final double weight;
}

/// Resolves [DepressantMechanismFamily] for [drug], or `null` if non-depressant.
DepressantMechanismFamily? classifyDepressantMechanism(DrugRecord drug) {
  final cls = classifyDrugDdiGroup(drug);
  return switch (cls) {
    'opioid' || 'tramadol' || 'serotonergic_opioid' =>
      DepressantMechanismFamily.muOpioid,
    'benzodiazepine' ||
    'z_drug' ||
    'alcohol' ||
    'alcohol_ghb' ||
    'gaba_b_agonist' ||
    'neurosteroid_gaba' ||
    'general_anesthetic' =>
      DepressantMechanismFamily.gabaergic,
    'gabapentinoid' => DepressantMechanismFamily.gabapentinoid,
    'dissociative' || 'dxm' => DepressantMechanismFamily.dissociative,
    'sedating_antihistamine' ||
    'antipsychotic' ||
    'sedating_antidepressant' ||
    'muscle_relaxant' ||
    'orexin_antagonist' ||
    'kava' ||
    'hypotensive_agent' =>
      DepressantMechanismFamily.sedatingOther,
    _ => null,
  };
}

/// Time-resolved combined CNS / respiratory depression load readout across
/// concurrent depressants (`spec/10` §10.11).
class CombinedDepressionTimeline {
  const CombinedDepressionTimeline({
    required this.timeH,
    required this.linearLoad,
    required this.synergisticDangerIndex,
    required this.peakLinearLoad,
    required this.peakSynergisticIndex,
    required this.peakTimeH,
    required this.severityBand,
    required this.contributorNames,
    required this.pkModeledCount,
  });

  static const double cautionThreshold = 0.45;
  static const double unsafeThreshold = 0.85;
  static const double dangerThreshold = 1.15;

  static const double synCautionThreshold = 0.85;
  static const double synUnsafeThreshold = 1.00;
  static const double synDangerThreshold = 1.45;

  final List<double> timeH;

  /// Linear weighted load `L(t) = sum_i w_i * e_i(t)`.
  final List<double> linearLoad;

  /// Supra-additive pre-Bötzinger respiratory hazard index (`0..3` scale,
  /// capturing `2.4 * opioid * gabaTotal + 1.5 * alcohol * gaba` synergy while
  /// keeping common therapeutic monotherapy below unsafe/danger).
  final List<double> synergisticDangerIndex;

  final double peakLinearLoad;
  final double peakSynergisticIndex;
  final double peakTimeH;
  final DdiSeverity? severityBand;
  final List<String> contributorNames;
  final int pkModeledCount;

  bool get hasMeaningfulLoad => severityBand != null;
  bool get depressantSafetyFlag =>
      peakLinearLoad >= dangerThreshold ||
      peakSynergisticIndex >= synDangerThreshold;
}

/// Computes the time-resolved [CombinedDepressionTimeline] from active [doses],
/// precomputed [pkResults], and [effectSeries].
CombinedDepressionTimeline? evaluateCombinedCnsDepression({
  required List<DoseRecord> doses,
  required DrugRecord? Function(String drugId) resolveDrug,
  List<SimulationOutput>? pkResults,
  List<EffectSeries>? effectSeries,
  double weightKg = 60.0,
  double stepH = 0.25,
}) {
  if (doses.isEmpty || stepH <= 0) return null;

  final byDrug = <String, ({DrugRecord drug, DepressantMechanismFamily fam, List<DoseRecord> doses})>{};
  var minDoseT = double.infinity;
  var maxDoseT = double.negativeInfinity;

  for (final d in doses) {
    if (d.doseAmount <= 0 || d.route.toLowerCase() == 'patchremove') continue;
    final drug = resolveDrug(d.drugId);
    if (drug == null) continue;
    final fam = classifyDepressantMechanism(drug);
    if (fam == null) continue;
    byDrug
        .putIfAbsent(drug.drugId, () => (drug: drug, fam: fam, doses: []))
        .doses
        .add(d);
    if (d.timestamp < minDoseT) minDoseT = d.timestamp;
    if (d.timestamp > maxDoseT) maxDoseT = d.timestamp;
  }

  if (byDrug.isEmpty || !minDoseT.isFinite) return null;

  // Anchor the evaluation window to the most recent dose (`maxDoseT`) rather
  // than `minDoseT + 72h`, so multi-day histories never clip today's overdose.
  final gridEnd = maxDoseT + 36.0;
  final gridStart = math.max(minDoseT, maxDoseT - 48.0);
  final grid = <double>[];
  for (var t = gridStart; t < gridEnd; t += stepH) {
    grid.add(t);
  }
  grid.add(gridEnd);
  final n = grid.length;

  final linearLoad = List<double>.filled(n, 0.0);
  final synIndex = List<double>.filled(n, 0.0);
  final opTerm = List<double>.filled(n, 0.0);
  final alcTerm = List<double>.filled(n, 0.0);
  final gabaTerm = List<double>.filled(n, 0.0);
  final otherTerm = List<double>.filled(n, 0.0);

  final names = <String>[];
  var pkModeled = 0;

  for (final entry in byDrug.values) {
    final drug = entry.drug;
    final label = drug.zhName?.isNotEmpty == true ? drug.zhName! : drug.name;
    names.add(label);

    SimulationOutput? pk;
    if (pkResults != null) {
      final gid = drug.groupId.isNotEmpty ? drug.groupId : drug.drugId;
      for (final s in pkResults) {
        if (s.groupId == gid || s.drugName == drug.name) {
          pk = s;
          break;
        }
      }
    }
    EffectSeries? eff;
    if (effectSeries != null) {
      for (final e in effectSeries) {
        if (e.drugId == drug.drugId) {
          eff = e;
          break;
        }
      }
    }

    final isAlcoholOrGhb =
        drug.modelType == ModelType.widmarkBac ||
        drug.ddiClass == 'alcohol' ||
        drug.ddiClass == 'alcohol_ghb';

    double? ec50;
    if (pk != null) {
      ec50 = estimateSubstanceEc50(drug: drug, pk: pk, weightKg: weightKg);
      if (ec50 > 1e-9) pkModeled++;
    }

    final tiers = getDosageTiers(drug);
    final commonRefDose = (tiers != null && tiers.common > 0)
        ? tiers.common
        : (drug.parameters['common_dose_mg'] ?? 0.0);

    for (var i = 0; i < n; i++) {
      final t = grid[i];
      double engagement = 0.0;
      if (pk != null && ec50 != null && ec50 > 1e-9) {
        final c = _interpList(pk.timeH, pk.effectiveConcentrations, t);
        if (c > 0) {
          engagement = (c / (c + ec50)).clamp(0.0, 1.0);
        }
      } else if (eff != null && eff.timeH.isNotEmpty) {
        engagement = _interpList(eff.timeH, eff.intensity, t).clamp(0.0, 1.0);
      } else {
        // Dose-scaled Hill fallback when neither PK nor EffectSeries is present:
        // a 1x common dose yields peak ~0.50, and a 0.1x threshold dose yields ~0.09.
        final hl = (drug.parameters['half_life'] ?? 6.0).clamp(1.0, 48.0);
        var relSum = 0.0;
        for (final d in entry.doses) {
          final dt = t - d.timestamp;
          if (dt >= 0 && dt <= hl * 6.0) {
            final decay = math.exp(-math.ln2 * dt / hl);
            final doseScale = commonRefDose > 0
                ? (d.doseAmount / commonRefDose)
                : 1.0;
            relSum += doseScale * decay;
          }
        }
        if (relSum > 0) {
          engagement = (relSum / (relSum + 1.0)).clamp(0.0, 1.0);
        }
      }

      if (engagement <= 1e-6) continue;
      final wLoad = entry.fam.weight * engagement;
      linearLoad[i] += wLoad;

      switch (entry.fam) {
        case DepressantMechanismFamily.muOpioid:
          opTerm[i] += engagement;
        case DepressantMechanismFamily.gabaergic:
          if (isAlcoholOrGhb) {
            alcTerm[i] += engagement;
          } else {
            gabaTerm[i] += engagement;
          }
        case DepressantMechanismFamily.gabapentinoid ||
            DepressantMechanismFamily.dissociative ||
            DepressantMechanismFamily.sedatingOther:
          otherTerm[i] += wLoad;
      }
    }
  }

  var peakLin = 0.0;
  var peakSyn = 0.0;
  var peakIdx = 0;
  for (var i = 0; i < n; i++) {
    final op = opTerm[i];
    final alc = alcTerm[i];
    final gaba = gabaTerm[i];
    final gabaTot = gaba + alc;
    final respRaw =
        0.45 * op +
        0.30 * alc +
        0.15 * gaba +
        0.20 * otherTerm[i] +
        2.4 * op * gabaTot +
        1.5 * alc * gaba;
    final dangerResp = respRaw > 0 ? 3.0 * (respRaw / (respRaw + 0.8)) : 0.0;
    synIndex[i] = dangerResp;
    if (linearLoad[i] > peakLin) {
      peakLin = linearLoad[i];
      peakIdx = i;
    }
    if (dangerResp > peakSyn) {
      peakSyn = dangerResp;
    }
  }

  DdiSeverity? band;
  if (peakLin >= CombinedDepressionTimeline.dangerThreshold ||
      peakSyn >= CombinedDepressionTimeline.synDangerThreshold) {
    band = DdiSeverity.danger;
  } else if (peakLin >= CombinedDepressionTimeline.unsafeThreshold ||
      peakSyn >= CombinedDepressionTimeline.synUnsafeThreshold) {
    band = DdiSeverity.unsafe;
  } else if (peakLin >= CombinedDepressionTimeline.cautionThreshold ||
      peakSyn >= CombinedDepressionTimeline.synCautionThreshold) {
    band = DdiSeverity.caution;
  }

  return CombinedDepressionTimeline(
    timeH: grid,
    linearLoad: linearLoad,
    synergisticDangerIndex: synIndex,
    peakLinearLoad: peakLin,
    peakSynergisticIndex: peakSyn,
    peakTimeH: grid[peakIdx],
    severityBand: band,
    contributorNames: List.unmodifiable(names),
    pkModeledCount: pkModeled,
  );
}
