/// Schema and typed models for P0–P2 multi-timescale pharmacology extensions
/// (`spec/20` §20.5, `spec/30` §30.15–§30.18).
///
/// Adapted and extended in pure Dart under GPL-3.0 (see `THIRD_PARTY_LICENSES.md`).
library;

/// Oral pre-dose meal state shifting intestinal absorption onset (§20.5, §30.15).
enum MealState {
  fasted('fasted', 0.0),
  light('light', 0.4),
  full('full', 0.9);

  const MealState(this.id, this.baseDelayH);

  final String id;

  /// Reference gastric-emptying lag shift in hours before scaling by
  /// `DrugRecord.mealLagScale`.
  final double baseDelayH;

  static MealState? tryFromId(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    return switch (raw.trim().toLowerCase()) {
      'fasted' || 'empty' || 'none' => MealState.fasted,
      'light' || 'snack' => MealState.light,
      'full' || 'fed' || 'heavy' => MealState.full,
      _ => null,
    };
  }
}

/// Kind of release input inside a multi-phase [ReleaseProfile] (§30.15).
enum ReleasePhaseKind {
  firstOrder('first_order'),
  firstOrderHalfLife('first_order_half_life'),
  zeroOrder('zero_order');

  const ReleasePhaseKind(this.id);
  final String id;

  static ReleasePhaseKind? tryFromId(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    return switch (raw.trim().toLowerCase().replaceAll('-', '_')) {
      'first_order' || 'firstorder' || 'immediate' =>
        ReleasePhaseKind.firstOrder,
      'first_order_half_life' || 'firstorderhalflife' =>
        ReleasePhaseKind.firstOrderHalfLife,
      'zero_order' || 'zeroorder' => ReleasePhaseKind.zeroOrder,
      _ => null,
    };
  }
}

void _rejectUnknownKeys(
  Map raw,
  Set<String> allowed,
  String context,
  bool strict,
) {
  if (!strict) return;
  for (final k in raw.keys) {
    final ks = k.toString();
    if (!allowed.contains(ks)) {
      throw FormatException('$context contains unknown key "$ks"');
    }
  }
}

const Set<String> _kReleasePhaseKeys = {
  'fraction',
  'lag_h',
  'kind',
  'tmax_h',
  'ka',
  'half_life_h',
  'duration_h',
  'ascending',
};

const Set<String> _kReleaseProfileKeys = {
  'phases',
  'relative_bioavailability',
};

const Set<String> _kSaturableKineticsKeys = {
  'mode',
  'km_mg_l',
  'vmax_mg_h_kg',
  'parent_renal_ke',
};

const Set<String> _kCypRoleKeys = {
  'pathway',
  'role',
  'tier',
  'fm',
  'prodrug_activation',
  'mbi',
  'c50_nm',
  'ki_nm',
  'fu_plasma',
  'source',
};

const Set<String> _kToleranceModelKeys = {
  'receptor_class',
  'acute_max',
  'tau_acute_h',
  'adaptive_max',
  'tau_adaptive_d',
  'deep_max',
  'tau_deep_d',
  'synthesis_max',
  'tau_synthesis_d',
  'heavy_ceiling_mg',
  'intrinsic_efficacy',
  'suppresses_serotonin_synthesis',
  'modulates',
};

const Set<String> _kToleranceModulationEdgeKeys = {
  'target_class',
  'mu_factor',
};

const Set<String> _kIivKeys = {
  'omega_cl',
  'omega_lag',
  'omega_ec50',
};

const Set<String> _kSleepPharmacologyKeys = {
  'wake_drive',
  'sedation_drive',
  'adenosine_blockade',
  'melatonin_drive',
  'hr_bpm_at_ec50',
  'iiv',
};

/// One release phase of an extended-release or biphasic oral formulation (§30.15).
class ReleasePhaseSpec {
  const ReleasePhaseSpec({
    required this.fraction,
    this.lagH = 0.0,
    required this.kind,
    this.tmaxH,
    this.ka,
    this.halfLifeH,
    this.durationH,
    this.ascending = false,
  });

  final double fraction;
  final double lagH;
  final ReleasePhaseKind kind;

  /// Optional standalone plasma Tmax (hours) for [ReleasePhaseKind.firstOrder].
  final double? tmaxH;

  /// Optional explicit first-order absorption rate (h^-1) for [ReleasePhaseKind.firstOrder].
  final double? ka;

  /// Required absorption half-life (hours) for [ReleasePhaseKind.firstOrderHalfLife].
  final double? halfLifeH;

  /// Required release window (hours) for [ReleasePhaseKind.zeroOrder].
  final double? durationH;

  /// True for osmotic ascending zero-order cores (e.g. OROS Concerta).
  final bool ascending;

  static ReleasePhaseSpec? parse(
    dynamic raw, {
    required String drugId,
    required int index,
    required bool strict,
  }) {
    if (raw is! Map) {
      if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") release_profile.phases[$index] must be an object',
        );
      }
      return null;
    }
    _rejectUnknownKeys(
      raw,
      _kReleasePhaseKeys,
      'DrugRecord("$drugId") release_profile.phases[$index]',
      strict,
    );

    double? posNum(String key, {bool allowZero = false, bool required = false}) {
      if (!raw.containsKey(key) || raw[key] == null) {
        if (required && strict) {
          throw FormatException(
            'DrugRecord("$drugId") release_profile.phases[$index] missing "$key"',
          );
        }
        return null;
      }
      final v = raw[key];
      if (v is! num || !v.toDouble().isFinite) {
        if (strict) {
          throw FormatException(
            'DrugRecord("$drugId") release_profile.phases[$index].$key must be a finite number',
          );
        }
        return double.nan;
      }
      final d = v.toDouble();
      if (allowZero ? d < 0 : d <= 0) {
        if (strict) {
          throw FormatException(
            'DrugRecord("$drugId") release_profile.phases[$index].$key out of range: $d',
          );
        }
        return double.nan;
      }
      return d;
    }

    final frac = posNum('fraction', required: true);
    if (frac == null || frac.isNaN) return null;
    final lag = posNum('lag_h', allowZero: true) ?? 0.0;
    if (lag.isNaN) return null;

    final rawKind = raw['kind']?.toString();
    final kind = ReleasePhaseKind.tryFromId(rawKind);
    if (kind == null) {
      if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") release_profile.phases[$index] has unknown kind: "$rawKind"',
        );
      }
      return null;
    }

    final tmaxH = posNum('tmax_h');
    final ka = posNum('ka');
    final halfLifeH = posNum(
      'half_life_h',
      required: kind == ReleasePhaseKind.firstOrderHalfLife,
    );
    final durationH = posNum(
      'duration_h',
      required: kind == ReleasePhaseKind.zeroOrder,
    );
    if ((tmaxH != null && tmaxH.isNaN) ||
        (ka != null && ka.isNaN) ||
        (halfLifeH != null && halfLifeH.isNaN) ||
        (durationH != null && durationH.isNaN)) {
      return null;
    }
    if (kind == ReleasePhaseKind.firstOrderHalfLife && halfLifeH == null) {
      return null;
    }
    if (kind == ReleasePhaseKind.zeroOrder && durationH == null) {
      return null;
    }

    var ascending = false;
    if (raw.containsKey('ascending') && raw['ascending'] != null) {
      if (raw['ascending'] is bool) {
        ascending = raw['ascending'] as bool;
      } else if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") release_profile.phases[$index].ascending must be a bool',
        );
      }
    }

    return ReleasePhaseSpec(
      fraction: frac,
      lagH: lag,
      kind: kind,
      tmaxH: tmaxH,
      ka: ka,
      halfLifeH: halfLifeH,
      durationH: durationH,
      ascending: ascending,
    );
  }

  Map<String, dynamic> toJson() => {
    'fraction': fraction,
    if (lagH > 0) 'lag_h': lagH,
    'kind': kind.id,
    if (tmaxH != null) 'tmax_h': tmaxH,
    if (ka != null) 'ka': ka,
    if (halfLifeH != null) 'half_life_h': halfLifeH,
    if (durationH != null) 'duration_h': durationH,
    if (ascending) 'ascending': true,
  };
}

/// Multi-phase formulation release schedule (§30.15).
class ReleaseProfile {
  const ReleaseProfile({
    required this.phases,
    this.relativeBioavailability = 1.0,
  });

  final List<ReleasePhaseSpec> phases;
  final double relativeBioavailability;

  static ReleaseProfile? parse(
    dynamic raw, {
    required String drugId,
    required bool strict,
  }) {
    if (raw == null) return null;
    if (raw is! Map) {
      if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") "release_profile" must be an object',
        );
      }
      return null;
    }
    _rejectUnknownKeys(
      raw,
      _kReleaseProfileKeys,
      'DrugRecord("$drugId") release_profile',
      strict,
    );
    final rawPhases = raw['phases'];
    if (rawPhases is! List || rawPhases.isEmpty) {
      if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") "release_profile.phases" must be a non-empty list',
        );
      }
      return null;
    }
    final parsed = <ReleasePhaseSpec>[];
    for (var i = 0; i < rawPhases.length; i++) {
      final p = ReleasePhaseSpec.parse(
        rawPhases[i],
        drugId: drugId,
        index: i,
        strict: strict,
      );
      if (p != null) parsed.add(p);
    }
    if (parsed.isEmpty) {
      if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") "release_profile" contains zero valid phases',
        );
      }
      return null;
    }
    final sum = parsed.fold<double>(0.0, (acc, p) => acc + p.fraction);
    if (strict && (sum - 1.0).abs() > 0.02) {
      throw FormatException(
        'DrugRecord("$drugId") release_profile.phases fraction sum must be 1.0 (+/-0.02), got $sum',
      );
    }
    final normalized = sum > 0
        ? [
            for (final p in parsed)
              ReleasePhaseSpec(
                fraction: p.fraction / sum,
                lagH: p.lagH,
                kind: p.kind,
                tmaxH: p.tmaxH,
                ka: p.ka,
                halfLifeH: p.halfLifeH,
                durationH: p.durationH,
                ascending: p.ascending,
              ),
          ]
        : parsed;

    var relF = 1.0;
    if (raw.containsKey('relative_bioavailability') &&
        raw['relative_bioavailability'] != null) {
      final rf = raw['relative_bioavailability'];
      if (rf is num &&
          rf.toDouble().isFinite &&
          rf.toDouble() > 0 &&
          rf.toDouble() <= 2.0) {
        relF = rf.toDouble();
      } else if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") release_profile.relative_bioavailability must be in (0, 2]',
        );
      }
    }

    return ReleaseProfile(
      phases: List.unmodifiable(normalized),
      relativeBioavailability: relF,
    );
  }

  Map<String, dynamic> toJson() => {
    'phases': [for (final p in phases) p.toJson()],
    if ((relativeBioavailability - 1.0).abs() > 1e-9)
      'relative_bioavailability': relativeBioavailability,
  };
}

/// Mode of capacity-limited Michaelis-Menten kinetics (§30.16).
enum SaturableMode {
  /// Capacity-limited central clearance (`Vmax * C / (Km + C)`): supralinear
  /// plasma accumulation at high doses (ethanol, phenytoin, GHB).
  elimination('elimination'),

  /// Capacity-limited prodrug bioactivation (`Vmax * C_p / (Km + C_p)`): peak
  /// active exposure ceilings out while tail duration lengthens (codeine,
  /// lisdexamfetamine).
  activation('activation');

  const SaturableMode(this.id);
  final String id;

  static SaturableMode? tryFromId(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    return switch (raw.trim().toLowerCase()) {
      'elimination' || 'clearance' => SaturableMode.elimination,
      'activation' || 'prodrug_activation' || 'bioactivation' =>
        SaturableMode.activation,
      _ => null,
    };
  }
}

/// General Michaelis-Menten saturable elimination or prodrug activation
/// specification (§30.16).
class SaturableKineticsSpec {
  const SaturableKineticsSpec({
    required this.mode,
    required this.kmMgL,
    required this.vmaxMgHKg,
    this.parentRenalKe = 0.0,
  });

  final SaturableMode mode;
  final double kmMgL;
  final double vmaxMgHKg;
  final double parentRenalKe;

  SaturableKineticsSpec copyWith({double? vmaxMgHKg, double? parentRenalKe}) =>
      SaturableKineticsSpec(
        mode: mode,
        kmMgL: kmMgL,
        vmaxMgHKg: vmaxMgHKg ?? this.vmaxMgHKg,
        parentRenalKe: parentRenalKe ?? this.parentRenalKe,
      );

  static SaturableKineticsSpec? parse(
    dynamic raw, {
    required String drugId,
    required bool strict,
  }) {
    if (raw == null) return null;
    if (raw is! Map) {
      if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") "saturable_kinetics" must be an object',
        );
      }
      return null;
    }
    _rejectUnknownKeys(
      raw,
      _kSaturableKineticsKeys,
      'DrugRecord("$drugId") saturable_kinetics',
      strict,
    );
    final mode = SaturableMode.tryFromId(raw['mode']?.toString());
    if (mode == null) {
      if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") saturable_kinetics has invalid mode: "${raw['mode']}"',
        );
      }
      return null;
    }
    final km = raw['km_mg_l'];
    if (km is! num || !km.toDouble().isFinite || km.toDouble() <= 0) {
      if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") saturable_kinetics.km_mg_l must be > 0',
        );
      }
      return null;
    }
    final vmax = raw['vmax_mg_h_kg'];
    if (vmax is! num || !vmax.toDouble().isFinite || vmax.toDouble() <= 0) {
      if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") saturable_kinetics.vmax_mg_h_kg must be > 0',
        );
      }
      return null;
    }
    var renalKe = 0.0;
    if (raw.containsKey('parent_renal_ke') && raw['parent_renal_ke'] != null) {
      final r = raw['parent_renal_ke'];
      if (r is num && r.toDouble().isFinite && r.toDouble() >= 0) {
        renalKe = r.toDouble();
      } else if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") saturable_kinetics.parent_renal_ke must be >= 0',
        );
      }
    }
    return SaturableKineticsSpec(
      mode: mode,
      kmMgL: km.toDouble(),
      vmaxMgHKg: vmax.toDouble(),
      parentRenalKe: renalKe,
    );
  }

  Map<String, dynamic> toJson() => {
    'mode': mode.id,
    'km_mg_l': kmMgL,
    'vmax_mg_h_kg': vmaxMgHKg,
    if (parentRenalKe > 0) 'parent_renal_ke': parentRenalKe,
  };
}

/// Canonical metabolic enzymes & drug transporters for mechanistic PK-DDI (§30.17).
enum CypPathway {
  cyp3a4('CYP3A4'),
  cyp2d6('CYP2D6'),
  cyp2c19('CYP2C19'),
  cyp2c9('CYP2C9'),
  cyp1a2('CYP1A2'),
  cyp2b6('CYP2B6'),
  cyp2e1('CYP2E1'),
  ugt1a4('UGT1A4'),
  ugt2b7('UGT2B7'),
  pGp('P_GP'),
  bcrp('BCRP'),
  maoA('MAO_A'),
  maoB('MAO_B'),
  ces1('CES1'),
  aldh2('ALDH2');

  const CypPathway(this.id);
  final String id;

  /// Whether this pathway represents a hepatic metabolic enzyme that scales
  /// systemic clearance directly via Rowland-Matin `clMult(t)`. Transporters
  /// (`P_GP`, `BCRP`) and synaptic monoamine oxidases (`MAO_A`, `MAO_B`)
  /// still emit mechanistic DDI warnings but do not distort hepatic `ke`.
  bool get isHepaticClearanceEnzyme => switch (this) {
    CypPathway.pGp ||
    CypPathway.bcrp ||
    CypPathway.maoA ||
    CypPathway.maoB => false,
    _ => true,
  };

  /// Whether classical transcriptional nuclear-receptor induction applies to
  /// this pathway (`CYP2D6` is non-inducible by PXR/CAR/AhR).
  bool get isInducible => this != CypPathway.cyp2d6;

  static CypPathway? tryFromId(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final norm = raw
        .trim()
        .toUpperCase()
        .replaceAll('-', '_')
        .replaceAll(' ', '_');
    return switch (norm) {
      'CYP3A4' || 'CYP3A' || 'CYP3A4/5' => CypPathway.cyp3a4,
      'CYP2D6' => CypPathway.cyp2d6,
      'CYP2C19' => CypPathway.cyp2c19,
      'CYP2C9' => CypPathway.cyp2c9,
      'CYP1A2' => CypPathway.cyp1a2,
      'CYP2B6' => CypPathway.cyp2b6,
      'CYP2E1' => CypPathway.cyp2e1,
      'UGT1A4' => CypPathway.ugt1a4,
      'UGT2B7' => CypPathway.ugt2b7,
      'P_GP' || 'PGP' || 'ABCB1' => CypPathway.pGp,
      'BCRP' || 'ABCG2' => CypPathway.bcrp,
      'MAO_A' || 'MAOA' => CypPathway.maoA,
      'MAO_B' || 'MAOB' => CypPathway.maoB,
      'CES1' => CypPathway.ces1,
      'ALDH2' || 'ALDH' => CypPathway.aldh2,
      _ => null,
    };
  }
}

enum CypRoleKind {
  substrate('substrate'),
  inhibitor('inhibitor'),
  inducer('inducer');

  const CypRoleKind(this.id);
  final String id;

  static CypRoleKind? tryFromId(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    return switch (raw.trim().toLowerCase()) {
      'substrate' => CypRoleKind.substrate,
      'inhibitor' => CypRoleKind.inhibitor,
      'inducer' => CypRoleKind.inducer,
      _ => null,
    };
  }
}

/// ICH M12 clinical perpetrator/victim tier (§30.17).
enum CypRoleTier {
  weak('weak'),
  moderate('moderate'),
  strong('strong'),
  substrate('substrate'),
  moderateSensitive('moderate_sensitive'),
  sensitive('sensitive'),
  narrowTi('narrow_ti');

  const CypRoleTier(this.id);
  final String id;

  /// Fractional enzyme inhibition at saturating perpetrator exposure, calibrated
  /// to FDA / ICH M12 Rowland-Matin AUC ratios on a sensitive probe (`fm = 0.85`):
  /// - `strong` (`0.95`): `AUC × 5.20` (`>= 5×`)
  /// - `moderate` (`0.72`): `AUC × 2.58` (`2–5×`)
  /// - `weak` (`0.40`): `AUC × 1.52` (`1.25–2×`)
  double get inhibitionMax => switch (this) {
    CypRoleTier.strong => 0.95,
    CypRoleTier.moderate => 0.72,
    CypRoleTier.weak => 0.40,
    _ => 0.0,
  };

  /// Fractional enzyme induction boost at saturating perpetrator exposure,
  /// calibrated to FDA / ICH M12 AUC reductions on a sensitive probe (`fm = 0.85`):
  /// - `strong` (`5.0`): `AUC ↓ 81%` (`>= 80%`)
  /// - `moderate` (`2.0`): `AUC ↓ 63%` (`50–80%`)
  /// - `weak` (`0.60`): `AUC ↓ 34%` (`20–50%`)
  double get inductionMax => switch (this) {
    CypRoleTier.strong => 5.0,
    CypRoleTier.moderate => 2.0,
    CypRoleTier.weak => 0.60,
    _ => 0.0,
  };

  /// Fallback fraction metabolized `f_m` for non-strict parsing when omitted on
  /// a substrate (`strict: true` requires explicit `fm`). Note `narrowTi`
  /// reflects clinical therapeutic index rather than implying `fm = 0.85`.
  double get defaultFm => switch (this) {
    CypRoleTier.sensitive => 0.85,
    CypRoleTier.moderateSensitive => 0.60,
    CypRoleTier.narrowTi => 0.50,
    CypRoleTier.substrate => 0.35,
    _ => 0.35,
  };

  static CypRoleTier? tryFromId(
    String? raw, {
    required CypRoleKind role,
    bool allowImplicitDefault = true,
  }) {
    if (raw == null || raw.trim().isEmpty) {
      if (!allowImplicitDefault) return null;
      return role == CypRoleKind.substrate
          ? CypRoleTier.substrate
          : CypRoleTier.moderate;
    }
    final norm = raw.trim().toLowerCase().replaceAll('-', '_');
    if (role == CypRoleKind.substrate) {
      return switch (norm) {
        'substrate' || 'minor' => CypRoleTier.substrate,
        'moderate_sensitive' || 'moderatesensitive' || 'moderate' =>
          CypRoleTier.moderateSensitive,
        'sensitive' || 'major' => CypRoleTier.sensitive,
        'narrow_ti' || 'narrowti' || 'nti' => CypRoleTier.narrowTi,
        _ => null,
      };
    }
    return switch (norm) {
      'weak' => CypRoleTier.weak,
      'moderate' => CypRoleTier.moderate,
      'strong' => CypRoleTier.strong,
      _ => null,
    };
  }
}

/// One enzyme or transporter role entry on a [DrugRecord] (§30.17).
class CypRoleSpec {
  const CypRoleSpec({
    required this.pathway,
    required this.role,
    required this.tier,
    this.fm,
    this.prodrugActivation = false,
    this.mbi = false,
    this.c50Nm,
    this.fuPlasma,
    this.source,
  });

  final CypPathway pathway;
  final CypRoleKind role;
  final CypRoleTier tier;
  final double? fm;
  final bool prodrugActivation;
  final bool mbi;

  /// Explicit perpetrator unbound/total inhibition `Ki` or induction `EC50` in
  /// nanomolar (`nM`). Required to activate quantitative PK curve modulation;
  /// when omitted, the role still triggers qualitative mechanistic DDI warnings.
  final double? c50Nm;

  /// Optional perpetrator unbound plasma fraction `f_u,p` in `(0, 1]`. When
  /// provided alongside [c50Nm], enzyme engagement compares unbound plasma
  /// concentration `C_u = C_total * fuPlasma` against unbound `Ki`/`EC50`.
  final double? fuPlasma;

  /// Optional provenance citation for this role entry (e.g. FDA label / Flockhart).
  final String? source;

  double get effectiveFm =>
      role == CypRoleKind.substrate ? (fm ?? tier.defaultFm) : 0.0;

  static List<CypRoleSpec> parseList(
    dynamic raw, {
    required String drugId,
    required bool strict,
  }) {
    if (raw == null) return const [];
    if (raw is! List) {
      if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") "cyp_roles" must be a JSON array',
        );
      }
      return const [];
    }
    final out = <CypRoleSpec>[];
    var clearanceFmSum = 0.0;
    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      if (item is! Map) {
        if (strict) {
          throw FormatException(
            'DrugRecord("$drugId") cyp_roles[$i] must be an object',
          );
        }
        continue;
      }
      _rejectUnknownKeys(
        item,
        _kCypRoleKeys,
        'DrugRecord("$drugId") cyp_roles[$i]',
        strict,
      );
      final pathway = CypPathway.tryFromId(item['pathway']?.toString());
      final role = CypRoleKind.tryFromId(item['role']?.toString());
      if (pathway == null || role == null) {
        if (strict) {
          throw FormatException(
            'DrugRecord("$drugId") cyp_roles[$i] has invalid pathway="${item['pathway']}" or role="${item['role']}"',
          );
        }
        continue;
      }
      final tier = CypRoleTier.tryFromId(
        item['tier']?.toString(),
        role: role,
        allowImplicitDefault: !strict,
      );
      if (tier == null) {
        if (strict) {
          throw FormatException(
            'DrugRecord("$drugId") cyp_roles[$i] missing or invalid tier="${item['tier']}" for role="${role.id}"',
          );
        }
        continue;
      }

      double? fm;
      if (item.containsKey('fm') && item['fm'] != null) {
        final v = item['fm'];
        if (v is num &&
            v.toDouble().isFinite &&
            v.toDouble() > 0 &&
            v.toDouble() <= 1.0) {
          fm = v.toDouble();
        } else if (strict) {
          throw FormatException(
            'DrugRecord("$drugId") cyp_roles[$i].fm must be in (0, 1]',
          );
        }
      } else if (strict && role == CypRoleKind.substrate) {
        throw FormatException(
          'DrugRecord("$drugId") cyp_roles[$i] substrate role must declare explicit "fm"',
        );
      }

      var prodrugAct = false;
      if (item.containsKey('prodrug_activation') &&
          item['prodrug_activation'] != null) {
        if (item['prodrug_activation'] is bool) {
          prodrugAct = item['prodrug_activation'] as bool;
        } else if (strict) {
          throw FormatException(
            'DrugRecord("$drugId") cyp_roles[$i].prodrug_activation must be a bool',
          );
        }
      }

      var mbi = false;
      if (item.containsKey('mbi') && item['mbi'] != null) {
        if (item['mbi'] is bool) {
          mbi = item['mbi'] as bool;
        } else if (strict) {
          throw FormatException(
            'DrugRecord("$drugId") cyp_roles[$i].mbi must be a bool',
          );
        }
      }

      double? c50Nm;
      final rawC50Key =
          item.containsKey('c50_nm') && item['c50_nm'] != null
              ? 'c50_nm'
              : (item.containsKey('ki_nm') && item['ki_nm'] != null
                    ? 'ki_nm'
                    : null);
      if (rawC50Key != null) {
        final v = item[rawC50Key];
        if (v is num && v.toDouble().isFinite && v.toDouble() > 0) {
          c50Nm = v.toDouble();
        } else if (strict) {
          throw FormatException(
            'DrugRecord("$drugId") cyp_roles[$i].$rawC50Key must be > 0',
          );
        }
      }

      double? fuPlasma;
      if (item.containsKey('fu_plasma') && item['fu_plasma'] != null) {
        final v = item['fu_plasma'];
        if (v is num &&
            v.toDouble().isFinite &&
            v.toDouble() > 0 &&
            v.toDouble() <= 1.0) {
          fuPlasma = v.toDouble();
        } else if (strict) {
          throw FormatException(
            'DrugRecord("$drugId") cyp_roles[$i].fu_plasma must be in (0, 1]',
          );
        }
      }

      String? source;
      if (item.containsKey('source') && item['source'] != null) {
        if (item['source'] is String &&
            (item['source'] as String).trim().isNotEmpty) {
          source = (item['source'] as String).trim();
        } else if (strict) {
          throw FormatException(
            'DrugRecord("$drugId") cyp_roles[$i].source must be a non-empty string',
          );
        }
      }

      if (role == CypRoleKind.substrate && !prodrugAct && fm != null) {
        clearanceFmSum += fm;
      }
      out.add(
        CypRoleSpec(
          pathway: pathway,
          role: role,
          tier: tier,
          fm: fm,
          prodrugActivation: prodrugAct,
          mbi: mbi,
          c50Nm: c50Nm,
          fuPlasma: fuPlasma,
          source: source,
        ),
      );
    }

    if (strict && clearanceFmSum > 1.0001) {
      throw FormatException(
        'DrugRecord("$drugId") cyp_roles non-prodrug substrate fm sum exceeds 1.0 ($clearanceFmSum)',
      );
    }
    return List.unmodifiable(out);
  }

  Map<String, dynamic> toJson() => {
    'pathway': pathway.id,
    'role': role.id,
    'tier': tier.id,
    if (fm != null) 'fm': fm,
    if (prodrugActivation) 'prodrug_activation': true,
    if (mbi) 'mbi': true,
    if (c50Nm != null) 'c50_nm': c50Nm,
    if (fuPlasma != null) 'fu_plasma': fuPlasma,
    if (source != null) 'source': source,
  };
}

/// Receptor/mechanism family governing 3-timescale log-shift tolerance (§30.18).
enum ToleranceReceptorClass {
  psychedelic5ht2a('psychedelic_5ht2a'),
  muOpioid('mu_opioid'),
  catecholamineStimulant('catecholamine_stimulant'),
  serotonergicReleaser('serotonergic_releaser'),
  gaba('gaba'),
  nmdaAntagonist('nmda_antagonist'),
  cannabinoidCb1('cannabinoid_cb1'),
  adenosine('adenosine'),
  nicotinic('nicotinic'),
  alpha2Agonist('alpha2_agonist'),
  betaBlocker('beta_blocker'),
  alpha2Delta('alpha2_delta'),
  unknown('unknown');

  const ToleranceReceptorClass(this.id);
  final String id;

  static ToleranceReceptorClass? tryFromId(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    return switch (raw.trim().toLowerCase().replaceAll('-', '_')) {
      'psychedelic_5ht2a' || 'psychedelic5ht2a' || '5ht2a' =>
        ToleranceReceptorClass.psychedelic5ht2a,
      'mu_opioid' || 'muopioid' || 'opioid' => ToleranceReceptorClass.muOpioid,
      'catecholamine_stimulant' || 'catecholaminestimulant' || 'stimulant' =>
        ToleranceReceptorClass.catecholamineStimulant,
      'serotonergic_releaser' || 'serotonergicreleaser' || 'empathogen' =>
        ToleranceReceptorClass.serotonergicReleaser,
      'gaba' || 'gaba_a' || 'benzodiazepine' => ToleranceReceptorClass.gaba,
      'nmda_antagonist' || 'nmdaantagonist' || 'nmda' || 'dissociative' =>
        ToleranceReceptorClass.nmdaAntagonist,
      'cannabinoid_cb1' || 'cannabinoidcb1' || 'cb1' =>
        ToleranceReceptorClass.cannabinoidCb1,
      'adenosine' || 'xanthine' => ToleranceReceptorClass.adenosine,
      'nicotinic' || 'nachr' => ToleranceReceptorClass.nicotinic,
      'alpha2_agonist' || 'alpha2agonist' =>
        ToleranceReceptorClass.alpha2Agonist,
      'beta_blocker' || 'betablocker' => ToleranceReceptorClass.betaBlocker,
      'alpha2_delta' || 'alpha2delta' || 'gabapentinoid' =>
        ToleranceReceptorClass.alpha2Delta,
      'unknown' => ToleranceReceptorClass.unknown,
      _ => null,
    };
  }
}

/// Curated cross-mechanism tolerance modulation edge: while the modulator is
/// active, scales adaptive tolerance accrual at [targetClass] by [muFactor]
/// (`< 1` attenuates tolerance buildup, e.g. NMDA antagonists on mu-opioids).
class ToleranceModulationEdge {
  const ToleranceModulationEdge({
    required this.targetClass,
    required this.muFactor,
  });

  final ToleranceReceptorClass targetClass;
  final double muFactor;

  Map<String, dynamic> toJson() => {
    'target_class': targetClass.id,
    'mu_factor': muFactor,
  };
}

/// Optional per-drug overrides for the 3-timescale log-shift tolerance engine
/// (§30.18).
class ToleranceModelSpec {
  const ToleranceModelSpec({
    this.receptorClass,
    this.acuteMax,
    this.tauAcuteH,
    this.adaptiveMax,
    this.tauAdaptiveD,
    this.deepMax,
    this.tauDeepD,
    this.synthesisMax,
    this.tauSynthesisD,
    this.heavyCeilingMg,
    this.intrinsicEfficacy = 1.0,
    this.suppressesSerotoninSynthesis = false,
    this.modulates = const [],
  });

  final ToleranceReceptorClass? receptorClass;
  final double? acuteMax;
  final double? tauAcuteH;
  final double? adaptiveMax;
  final double? tauAdaptiveD;
  final double? deepMax;
  final double? tauDeepD;
  final double? synthesisMax;
  final double? tauSynthesisD;
  final double? heavyCeilingMg;
  final double intrinsicEfficacy;
  final bool suppressesSerotoninSynthesis;
  final List<ToleranceModulationEdge> modulates;

  static ToleranceModelSpec? parse(
    dynamic raw, {
    required String drugId,
    required bool strict,
  }) {
    if (raw == null) return null;
    if (raw is! Map) {
      if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") "tolerance_model" must be an object',
        );
      }
      return null;
    }
    _rejectUnknownKeys(
      raw,
      _kToleranceModelKeys,
      'DrugRecord("$drugId") tolerance_model',
      strict,
    );

    ToleranceReceptorClass? receptorClass;
    if (raw.containsKey('receptor_class') && raw['receptor_class'] != null) {
      receptorClass = ToleranceReceptorClass.tryFromId(
        raw['receptor_class'].toString(),
      );
      if (receptorClass == null && strict) {
        throw FormatException(
          'DrugRecord("$drugId") tolerance_model has unknown receptor_class: "${raw['receptor_class']}"',
        );
      }
    }

    double? optNum(String key, {required bool allowZero, double? maxVal}) {
      if (!raw.containsKey(key) || raw[key] == null) return null;
      final v = raw[key];
      if (v is! num || !v.toDouble().isFinite) {
        if (strict) {
          throw FormatException(
            'DrugRecord("$drugId") tolerance_model.$key must be a finite number',
          );
        }
        return null;
      }
      final d = v.toDouble();
      if ((allowZero ? d < 0 : d <= 0) || (maxVal != null && d > maxVal)) {
        if (strict) {
          throw FormatException(
            'DrugRecord("$drugId") tolerance_model.$key out of range: $d',
          );
        }
        return null;
      }
      return d;
    }

    // Inclusive `[0.0, 1.0]` so pure competitive antagonists (e.g. naloxone,
    // `intrinsic_efficacy: 0.0`) are valid and drive zero agonist tolerance.
    final efficacy =
        optNum('intrinsic_efficacy', allowZero: true, maxVal: 1.0) ?? 1.0;

    var suppresses = false;
    if (raw.containsKey('suppresses_serotonin_synthesis') &&
        raw['suppresses_serotonin_synthesis'] != null) {
      if (raw['suppresses_serotonin_synthesis'] is bool) {
        suppresses = raw['suppresses_serotonin_synthesis'] as bool;
      } else if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") tolerance_model.suppresses_serotonin_synthesis must be a bool',
        );
      }
    }

    final edges = <ToleranceModulationEdge>[];
    if (raw.containsKey('modulates') && raw['modulates'] != null) {
      final rawMod = raw['modulates'];
      if (rawMod is! List) {
        if (strict) {
          throw FormatException(
            'DrugRecord("$drugId") tolerance_model.modulates must be a list',
          );
        }
      } else {
        for (var i = 0; i < rawMod.length; i++) {
          final e = rawMod[i];
          if (e is! Map) {
            if (strict) {
              throw FormatException(
                'DrugRecord("$drugId") tolerance_model.modulates[$i] must be an object',
              );
            }
            continue;
          }
          _rejectUnknownKeys(
            e,
            _kToleranceModulationEdgeKeys,
            'DrugRecord("$drugId") tolerance_model.modulates[$i]',
            strict,
          );
          final tc = ToleranceReceptorClass.tryFromId(
            e['target_class']?.toString(),
          );
          final mu = e['mu_factor'];
          if (tc == null ||
              mu is! num ||
              !mu.toDouble().isFinite ||
              mu.toDouble() < 0 ||
              mu.toDouble() > 2.0) {
            if (strict) {
              throw FormatException(
                'DrugRecord("$drugId") tolerance_model.modulates[$i] invalid target_class or mu_factor',
              );
            }
            continue;
          }
          edges.add(
            ToleranceModulationEdge(targetClass: tc, muFactor: mu.toDouble()),
          );
        }
      }
    }

    return ToleranceModelSpec(
      receptorClass: receptorClass,
      acuteMax: optNum('acute_max', allowZero: true),
      tauAcuteH: optNum('tau_acute_h', allowZero: false),
      adaptiveMax: optNum('adaptive_max', allowZero: true),
      tauAdaptiveD: optNum('tau_adaptive_d', allowZero: false),
      deepMax: optNum('deep_max', allowZero: true),
      tauDeepD: optNum('tau_deep_d', allowZero: false),
      synthesisMax: optNum('synthesis_max', allowZero: true),
      tauSynthesisD: optNum('tau_synthesis_d', allowZero: false),
      heavyCeilingMg: optNum('heavy_ceiling_mg', allowZero: false),
      intrinsicEfficacy: efficacy,
      suppressesSerotoninSynthesis: suppresses,
      modulates: List.unmodifiable(edges),
    );
  }

  Map<String, dynamic> toJson() => {
    if (receptorClass != null) 'receptor_class': receptorClass!.id,
    if (acuteMax != null) 'acute_max': acuteMax,
    if (tauAcuteH != null) 'tau_acute_h': tauAcuteH,
    if (adaptiveMax != null) 'adaptive_max': adaptiveMax,
    if (tauAdaptiveD != null) 'tau_adaptive_d': tauAdaptiveD,
    if (deepMax != null) 'deep_max': deepMax,
    if (tauDeepD != null) 'tau_deep_d': tauDeepD,
    if (synthesisMax != null) 'synthesis_max': synthesisMax,
    if (tauSynthesisD != null) 'tau_synthesis_d': tauSynthesisD,
    if (heavyCeilingMg != null) 'heavy_ceiling_mg': heavyCeilingMg,
    if ((intrinsicEfficacy - 1.0).abs() > 1e-9)
      'intrinsic_efficacy': intrinsicEfficacy,
    if (suppressesSerotoninSynthesis) 'suppresses_serotonin_synthesis': true,
    if (modulates.isNotEmpty)
      'modulates': [for (final e in modulates) e.toJson()],
  };
}

/// Population inter-individual variability (IIV) log-space standard deviations
/// (`omega_CL`, `omega_lag`, `omega_EC50`) for quadrature bands & behavioral MAP
/// (§30.18).
class InterIndividualVariabilitySpec {
  const InterIndividualVariabilitySpec({
    this.omegaCl = 0.30,
    this.omegaLag = 0.25,
    this.omegaEc50 = 0.28,
  });

  static const InterIndividualVariabilitySpec standard =
      InterIndividualVariabilitySpec();

  final double omegaCl;
  final double omegaLag;
  final double omegaEc50;

  static InterIndividualVariabilitySpec? parse(
    dynamic raw, {
    required String drugId,
    required bool strict,
  }) {
    if (raw == null) return null;
    if (raw is! Map) {
      if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") sleep_pharmacology.iiv must be an object',
        );
      }
      return null;
    }
    _rejectUnknownKeys(
      raw,
      _kIivKeys,
      'DrugRecord("$drugId") sleep_pharmacology.iiv',
      strict,
    );
    double readOmega(String key, double fallback) {
      if (!raw.containsKey(key) || raw[key] == null) return fallback;
      final v = raw[key];
      if (v is num &&
          v.toDouble().isFinite &&
          v.toDouble() > 0 &&
          v.toDouble() <= 1.5) {
        return v.toDouble();
      }
      if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") sleep_pharmacology.iiv.$key must be in (0, 1.5]',
        );
      }
      return fallback;
    }

    return InterIndividualVariabilitySpec(
      omegaCl: readOmega('omega_cl', 0.30),
      omegaLag: readOmega('omega_lag', 0.25),
      omegaEc50: readOmega('omega_ec50', 0.28),
    );
  }

  Map<String, dynamic> toJson() => {
    'omega_cl': omegaCl,
    'omega_lag': omegaLag,
    'omega_ec50': omegaEc50,
  };
}

/// Optional sleep-horizon, wearable heart-rate coupling, and IIV specification
/// (§30.18).
///
/// Numeric override fields are nullable so partial JSON declarations (e.g.
/// providing only `iiv` or `hr_bpm_at_ec50`) merge field-by-field onto
/// mechanism defaults in `resolveEffectiveSleepPharmacology` instead of zeroing
/// omitted channels.
class SleepPharmacologySpec {
  const SleepPharmacologySpec({
    this.wakeDrive,
    this.sedationDrive,
    this.adenosineBlockade,
    this.melatoninDrive,
    this.hrBpmAtEc50,
    this.iiv,
  });

  final double? wakeDrive;
  final double? sedationDrive;
  final double? adenosineBlockade;
  final double? melatoninDrive;

  /// Expected autonomic delta heart-rate shift (bpm) at `C = EC50` (`> 0` for
  /// sympathomimetic stimulants or anticholinergic tachycardia, `< 0` for
  /// vagal/sympatholytic agents).
  final double? hrBpmAtEc50;
  final InterIndividualVariabilitySpec? iiv;

  double get effectiveWakeDrive => wakeDrive ?? 0.0;
  double get effectiveSedationDrive => sedationDrive ?? 0.0;
  double get effectiveAdenosineBlockade => adenosineBlockade ?? 0.0;
  double get effectiveMelatoninDrive => melatoninDrive ?? 0.0;
  double get effectiveHrBpmAtEc50 => hrBpmAtEc50 ?? 0.0;

  static SleepPharmacologySpec? parse(
    dynamic raw, {
    required String drugId,
    required bool strict,
  }) {
    if (raw == null) return null;
    if (raw is! Map) {
      if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") "sleep_pharmacology" must be an object',
        );
      }
      return null;
    }
    _rejectUnknownKeys(
      raw,
      _kSleepPharmacologyKeys,
      'DrugRecord("$drugId") sleep_pharmacology',
      strict,
    );
    double? optNonNeg(String key, {double? maxVal}) {
      if (!raw.containsKey(key) || raw[key] == null) return null;
      final v = raw[key];
      if (v is num &&
          v.toDouble().isFinite &&
          v.toDouble() >= 0 &&
          (maxVal == null || v.toDouble() <= maxVal)) {
        return v.toDouble();
      }
      if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") sleep_pharmacology.$key out of range',
        );
      }
      return null;
    }

    double? hrBpm;
    if (raw.containsKey('hr_bpm_at_ec50') && raw['hr_bpm_at_ec50'] != null) {
      final v = raw['hr_bpm_at_ec50'];
      if (v is num && v.toDouble().isFinite && v.toDouble().abs() <= 80.0) {
        hrBpm = v.toDouble();
      } else if (strict) {
        throw FormatException(
          'DrugRecord("$drugId") sleep_pharmacology.hr_bpm_at_ec50 must be in [-80, 80]',
        );
      }
    }

    final iiv = InterIndividualVariabilitySpec.parse(
      raw['iiv'],
      drugId: drugId,
      strict: strict,
    );

    return SleepPharmacologySpec(
      wakeDrive: optNonNeg('wake_drive'),
      sedationDrive: optNonNeg('sedation_drive'),
      adenosineBlockade: optNonNeg('adenosine_blockade', maxVal: 1.0),
      melatoninDrive: optNonNeg('melatonin_drive'),
      hrBpmAtEc50: hrBpm,
      iiv: iiv,
    );
  }

  Map<String, dynamic> toJson() => {
    if (wakeDrive != null) 'wake_drive': wakeDrive,
    if (sedationDrive != null) 'sedation_drive': sedationDrive,
    if (adenosineBlockade != null) 'adenosine_blockade': adenosineBlockade,
    if (melatoninDrive != null) 'melatonin_drive': melatoninDrive,
    if (hrBpmAtEc50 != null) 'hr_bpm_at_ec50': hrBpmAtEc50,
    if (iiv != null) 'iiv': iiv!.toJson(),
  };
}
