import '../types.dart';
import '../units.dart';

/// Receptor / transporter target group used for target-based Effect Chart curve
/// merging (while keeping individual molecule KPI cards separate).
enum PdTargetGroup {
  sert('sert'),
  net('net'),
  d2('d2'),
  moodStabilizer('mood_stabilizer'),
  gabaBzd('gaba_bzd'),
  nmda('nmda'),
  ht2a('ht2a'),
  opioid('opioid'),
  stimulant('stimulant'),
  individual('individual');

  const PdTargetGroup(this.id);
  final String id;
}

/// Whether curves belonging to [group] should merge competitively onto a single
/// target-level curve on the Effect Chart when 2+ distinct molecules are active.
bool isMergeableTargetGroup(PdTargetGroup group) => switch (group) {
  PdTargetGroup.sert ||
  PdTargetGroup.net ||
  PdTargetGroup.d2 ||
  PdTargetGroup.gabaBzd ||
  PdTargetGroup.nmda ||
  PdTargetGroup.ht2a ||
  PdTargetGroup.opioid ||
  PdTargetGroup.stimulant => true,
  PdTargetGroup.moodStabilizer || PdTargetGroup.individual => false,
};

/// Human-readable target label for merged curves (consistent across locales).
String targetGroupDisplayName(PdTargetGroup group, {bool isZh = false}) =>
    switch (group) {
      PdTargetGroup.sert => '5-HT / SERT',
      PdTargetGroup.net => 'NE / NET',
      PdTargetGroup.d2 => isZh ? 'D2 受体' : 'D2 Receptor',
      PdTargetGroup.moodStabilizer => isZh ? '心境稳定' : 'Mood Stabilizer',
      PdTargetGroup.gabaBzd => 'GABA / BZD',
      PdTargetGroup.nmda => isZh ? 'NMDA / 解离' : 'NMDA',
      PdTargetGroup.ht2a => '5-HT2A',
      PdTargetGroup.opioid => isZh ? 'μ-阿片受体' : 'μ-Opioid',
      PdTargetGroup.stimulant => 'DAT / NET',
      PdTargetGroup.individual => '',
    };

/// PET-calibrated receptor/transporter occupancy parameters for
/// [PdMode.occupancy] medications (`Occ(t) = C(t) / (C(t) + IC50)`).
///
/// For dual-action SNRIs and TCAs, [secondaryIc50] captures secondary
/// transporter occupancy (e.g. NET for SNRIs, or SERT for NET-primary TCAs
/// such as nortriptyline).
class TargetOccupancyProfile {
  const TargetOccupancyProfile({
    required this.targetGroup,
    required this.primaryIc50,
    this.secondaryIc50,
    this.unit = 'ng/mL',
    this.windowLow = kSertTherapeuticLow,
    this.windowHigh = kSertTherapeuticHigh,
    this.secondaryThreshold = kNetActivationThreshold,
    this.isPartialAgonist = false,
  });

  final PdTargetGroup targetGroup;

  /// Primary target plasma `IC50` in [unit] (e.g. SERT `IC50`, NET `IC50`, or D2 `IC50`).
  final double primaryIc50;

  /// Optional secondary target plasma `IC50` in [unit] (e.g. NET for SNRIs, SERT for nortriptyline).
  final double? secondaryIc50;

  /// Native plasma concentration unit for [primaryIc50] and [secondaryIc50].
  final String unit;

  /// Lower edge of the clinical occupancy therapeutic window.
  final double windowLow;

  /// Upper edge of the clinical occupancy therapeutic window.
  final double windowHigh;

  /// Secondary occupancy threshold (`0.25`) above which card pills activate.
  final double secondaryThreshold;

  /// True for D2 partial agonists (aripiprazole, brexpiprazole) whose clinical
  /// PET occupancy window is `80%–95%` without full-antagonist EPS risk.
  final bool isPartialAgonist;
}

/// Clinical steady-state plasma therapeutic window (AGNP TDM consensus
/// guidelines) used as a clinical reference and linear plasma normalization
/// scale for narrow-therapeutic-window mood stabilizers and non-SERT agents.
class TherapeuticRange {
  const TherapeuticRange({
    required this.lowMax,
    required this.midMin,
    required this.midMax,
    required this.highMax,
    required this.unit,
  });

  final double lowMax;
  final double midMin;
  final double midMax;
  final double highMax;
  final String unit;
}

enum TherapeuticZoneStatus { below, inRange, above }

/// Clinical PET SERT occupancy therapeutic window: `70% – 85%` (Meyer et al.).
const double kSertTherapeuticLow = 0.70;
const double kSertTherapeuticHigh = 0.85;

/// Clinical PET NET occupancy therapeutic window for NET-primary TCAs: `50% – 80%`.
const double kNetTherapeuticLow = 0.50;
const double kNetTherapeuticHigh = 0.80;

/// Clinical PET D2 occupancy therapeutic window for D2 antagonist antipsychotics: `60% – 80%`.
const double kD2TherapeuticLow = 0.60;
const double kD2TherapeuticHigh = 0.80;

/// Clinical PET D2 occupancy therapeutic window for D2 partial agonists
/// (aripiprazole, brexpiprazole): `80% – 95%`.
const double kD2PartialAgonistTherapeuticLow = 0.80;
const double kD2PartialAgonistTherapeuticHigh = 0.95;

/// Clinical PET D2 occupancy therapeutic window for clozapine: `30% – 65%`.
const double kClozapineD2TherapeuticLow = 0.30;
const double kClozapineD2TherapeuticHigh = 0.65;

/// Default occupancy therapeutic window aliases.
const double kMaintenanceTherapeuticLow = kSertTherapeuticLow;
const double kMaintenanceTherapeuticHigh = kSertTherapeuticHigh;

/// High-sedation / overdose caution line (`85%`) for `GABA / BZD` curves.
const double kBzdCautionLevel = 0.85;

/// Threshold (`25%`) for lighting up the secondary occupancy pill on molecule cards.
const double kNetActivationThreshold = 0.25;

/// Evaluates where a normalized occupancy (`0.0 .. 1.0`) sits relative to its
/// clinical therapeutic window `[low, high]`.
TherapeuticZoneStatus evaluateMaintenanceEffectZone(
  double intensity, {
  double low = kSertTherapeuticLow,
  double high = kSertTherapeuticHigh,
}) {
  if (intensity < low) return TherapeuticZoneStatus.below;
  if (intensity > high) return TherapeuticZoneStatus.above;
  return TherapeuticZoneStatus.inRange;
}

const Set<String> _kExplicitAcuteIds = {
  'journal_quetiapine', // Frequently used acutely as sedative/hypnotic in Journal
  'journal_tianeptine', // Rapid-onset atypical mu-opioid acute agent
  'journal_trazodone', // Acute sedative/hypnotic sleep use
};

const Set<String> _kExplicitOccupancyIds = {
  'journal_citalopram',
  'journal_escitalopram',
  'journal_sertraline',
  'journal_fluoxetine',
  'journal_paroxetine',
  'journal_fluvoxamine',
  'journal_venlafaxine',
  'journal_desvenlafaxine',
  'journal_duloxetine',
  'journal_milnacipran',
  'journal_levomilnacipran',
  'journal_vortioxetine',
  'journal_vilazodone',
  'journal_mirtazapine',
  'journal_bupropion',
  'journal_agomelatine',
  'journal_moclobemide',
  'journal_buspirone',
  'journal_amitriptyline',
  'journal_clomipramine',
  'journal_imipramine',
  'journal_nortriptyline',
  'journal_trimipramine',
  'journal_desipramine',
  'journal_doxepin',
  'journal_lithium',
  'journal_lithium_carbonate',
  'journal_lamotrigine',
  'journal_valproic_acid',
  'journal_valpromide',
  'journal_carbamazepin',
  'journal_carbamazepine',
  'journal_oxcarbazepine',
  'journal_topiramate',
  'journal_aripiprazole',
  'journal_olanzapine',
  'journal_risperidone',
  'journal_haloperidol',
  'journal_clozapine',
  'journal_amisulpride',
  'journal_brexpiprazole',
  'journal_lurasidone',
  'journal_ziprasidone',
  'journal_paliperidone_palmitate',
};

const List<String> _kOccupancyNameTokens = [
  'citalopram',
  'escitalopram',
  'sertraline',
  'fluoxetine',
  'paroxetine',
  'fluvoxamine',
  'venlafaxine',
  'desvenlafaxine',
  'duloxetine',
  'milnacipran',
  'vortioxetine',
  'vilazodone',
  'mirtazapine',
  'bupropion',
  'agomelatine',
  'moclobemide',
  'buspirone',
  'amitriptyline',
  'clomipramine',
  'imipramine',
  'nortriptyline',
  'trimipramine',
  'desipramine',
  'lithium',
  'lamotrigine',
  'valpro',
  'carbamazepine',
  'oxcarbazepine',
  'topiramate',
  'aripiprazole',
  'olanzapine',
  'risperidone',
  'haloperidol',
  'clozapine',
  'amisulpride',
  'brexpiprazole',
  'lurasidone',
  'paliperidone',
];

const Set<String> _kSertDrugIds = {
  'journal_citalopram',
  'journal_escitalopram',
  'journal_sertraline',
  'journal_fluoxetine',
  'journal_paroxetine',
  'journal_fluvoxamine',
  'journal_venlafaxine',
  'journal_desvenlafaxine',
  'journal_duloxetine',
  'journal_milnacipran',
  'journal_levomilnacipran',
  'journal_vortioxetine',
  'journal_vilazodone',
  'journal_clomipramine',
  'journal_amitriptyline',
  'journal_imipramine',
  'journal_trimipramine',
};

const Set<String> _kNetPrimaryDrugIds = {
  'journal_nortriptyline',
  'journal_desipramine',
};

const Set<String> _kNonSertAtypicalAntidepressantIds = {
  'journal_mirtazapine',
  'journal_bupropion',
  'journal_agomelatine',
  'journal_buspirone',
};

const Set<String> _kMoodStabilizerIds = {
  'journal_lithium',
  'journal_lithium_carbonate',
  'journal_lamotrigine',
  'journal_valproic_acid',
  'journal_valpromide',
  'journal_carbamazepin',
  'journal_carbamazepine',
  'journal_oxcarbazepine',
  'journal_topiramate',
};

const Set<String> _kBzdDrugIds = {
  'journal_alprazolam',
  'journal_clonazepam',
  'journal_diazepam',
  'journal_lorazepam',
  'journal_zolpidem',
  'journal_zopiclone',
  'journal_eszopiclone',
  'journal_etizolam',
  'journal_bromazepam',
  'journal_temazepam',
  'journal_nitrazepam',
  'journal_oxazepam',
  'journal_midazolam',
  'journal_triazolam',
  'journal_estazolam',
  'journal_flunitrazepam',
};

/// Resolves the canonical 3-mode PD behavior of [drug]:
/// - [PdMode.pkOnly]: HRT / endocrine molecules (PK chart only).
/// - [PdMode.occupancy]: SSRIs, SNRIs, TCAs, maintenance antipsychotics, mood
///   stabilizers (receptor occupancy or linear plasma therapeutic window, no acute tolerance).
/// - [PdMode.acuteTolerance]: BZDs, dissociatives, stimulants, opioids,
///   psychedelics, caffeine (Hill effect + shared dynamic `EC50/R(t)` shift).
PdMode resolvePdMode(DrugRecord? drug) {
  if (drug == null) return PdMode.acuteTolerance;
  if (drug.pdMode != null) return drug.pdMode!;
  if (drug.source == DrugSource.hrt) return PdMode.pkOnly;
  final ddi = (drug.ddiClass ?? '').toLowerCase();
  final cat = (drug.category ?? '').toLowerCase();
  if (cat == 'endocrine' || ddi == 'hrt_endocrine') {
    return PdMode.pkOnly;
  }
  if (_kExplicitAcuteIds.contains(drug.drugId)) return PdMode.acuteTolerance;
  if (_kExplicitOccupancyIds.contains(drug.drugId)) {
    return PdMode.occupancy;
  }
  if (cat == 'antidepressant' ||
      cat == 'antipsychotic' ||
      ddi == 'ssri' ||
      ddi == 'snri') {
    return PdMode.occupancy;
  }

  final nameLow = drug.name.toLowerCase();
  for (final token in _kOccupancyNameTokens) {
    if (nameLow.contains(token)) return PdMode.occupancy;
  }

  return PdMode.acuteTolerance;
}

bool isOccupancyDrug(DrugRecord? drug) =>
    resolvePdMode(drug) == PdMode.occupancy;

/// True for drugs that bypass acute tolerance tracking ([PdMode.pkOnly] and
/// [PdMode.occupancy]).
bool isMaintenanceDrug(DrugRecord? drug) {
  final mode = resolvePdMode(drug);
  return mode == PdMode.occupancy || mode == PdMode.pkOnly;
}

/// Resolves the receptor/transporter target family of [drug] for target-based
/// Effect Chart curve merging and shared tolerance pooling.
PdTargetGroup resolvePdTargetGroup(DrugRecord? drug) {
  if (drug == null) return PdTargetGroup.individual;
  final mode = resolvePdMode(drug);
  if (mode == PdMode.pkOnly) return PdTargetGroup.individual;

  final ddi = (drug.ddiClass ?? '').toLowerCase();
  final cat = (drug.category ?? '').toLowerCase();
  final nameLow = drug.name.toLowerCase();

  if (mode == PdMode.occupancy) {
    if (_kCuratedOccupancyProfiles.containsKey(drug.drugId)) {
      return _kCuratedOccupancyProfiles[drug.drugId]!.targetGroup;
    }
    if (_kNonSertAtypicalAntidepressantIds.contains(drug.drugId) ||
        nameLow.contains('mirtazapine') ||
        nameLow.contains('bupropion')) {
      return PdTargetGroup.individual;
    }
    if (_kNetPrimaryDrugIds.contains(drug.drugId) ||
        nameLow.contains('nortriptyline') ||
        nameLow.contains('desipramine')) {
      return PdTargetGroup.net;
    }
    if (_kSertDrugIds.contains(drug.drugId) ||
        ddi == 'ssri' ||
        ddi == 'snri' ||
        nameLow.contains('citalopram') ||
        nameLow.contains('sertraline') ||
        nameLow.contains('fluoxetine') ||
        nameLow.contains('paroxetine') ||
        nameLow.contains('fluvoxamine') ||
        nameLow.contains('venlafaxine') ||
        nameLow.contains('duloxetine') ||
        nameLow.contains('milnacipran') ||
        nameLow.contains('vortioxetine') ||
        nameLow.contains('vilazodone')) {
      return PdTargetGroup.sert;
    }
    if (cat == 'antipsychotic' ||
        nameLow.contains('aripiprazole') ||
        nameLow.contains('brexpiprazole') ||
        nameLow.contains('olanzapine') ||
        nameLow.contains('risperidone') ||
        nameLow.contains('haloperidol') ||
        nameLow.contains('clozapine') ||
        nameLow.contains('amisulpride') ||
        nameLow.contains('paliperidone')) {
      return PdTargetGroup.d2;
    }
    if (_kMoodStabilizerIds.contains(drug.drugId) ||
        nameLow.contains('lithium') ||
        nameLow.contains('lamotrigine') ||
        nameLow.contains('valpro') ||
        nameLow.contains('carbamazepine')) {
      return PdTargetGroup.moodStabilizer;
    }
    return PdTargetGroup.individual;
  }

  // PdMode.acuteTolerance target groups (aligned with cross-tolerance classes)
  if (_kBzdDrugIds.contains(drug.drugId) ||
      ddi == 'benzodiazepine' ||
      nameLow.endsWith('zepam') ||
      nameLow.endsWith('zolam')) {
    return PdTargetGroup.gabaBzd;
  }
  if (ddi == 'dxm' ||
      ddi == 'dissociative' ||
      cat == 'dissociative' ||
      nameLow.contains('ketamine') ||
      nameLow.contains('dextromethorphan')) {
    return PdTargetGroup.nmda;
  }
  if (ddi == 'psychedelic' || cat == 'psychedelic') {
    return PdTargetGroup.ht2a;
  }
  if (ddi == 'opioid' || ddi == 'tramadol' || cat == 'opioid') {
    return PdTargetGroup.opioid;
  }
  if (ddi == 'stimulant' || cat == 'stimulant') {
    return PdTargetGroup.stimulant;
  }
  return PdTargetGroup.individual;
}

/// Curated PET-imaging calibrated receptor/transporter occupancy profiles
/// (`Occ = C / (C + IC50)`).
const Map<String, TargetOccupancyProfile> _kCuratedOccupancyProfiles = {
  // SSRIs -> 5-HT / SERT (70%–85% clinical PET therapeutic window; Meyer et al.)
  'journal_citalopram': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.sert,
    primaryIc50: 14.0,
  ),
  'journal_escitalopram': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.sert,
    primaryIc50: 5.0,
  ),
  'journal_sertraline': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.sert,
    primaryIc50: 9.0,
  ),
  'journal_fluoxetine': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.sert,
    primaryIc50: 14.0,
  ),
  'journal_paroxetine': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.sert,
    primaryIc50: 5.5,
  ),
  'journal_fluvoxamine': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.sert,
    primaryIc50: 16.0,
  ),
  'journal_vortioxetine': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.sert,
    primaryIc50: 5.0,
  ),
  'journal_vilazodone': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.sert,
    primaryIc50: 12.0,
  ),
  // SNRIs -> SERT merges into 5-HT/SERT + dose-dependent NET secondary overlay
  'journal_venlafaxine': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.sert,
    primaryIc50: 18.0,
    secondaryIc50: 420.0,
  ),
  'journal_desvenlafaxine': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.sert,
    primaryIc50: 35.0,
    secondaryIc50: 260.0,
  ),
  'journal_duloxetine': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.sert,
    primaryIc50: 8.5,
    secondaryIc50: 55.0,
  ),
  'journal_milnacipran': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.sert,
    primaryIc50: 25.0,
    secondaryIc50: 35.0,
  ),
  'journal_levomilnacipran': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.sert,
    primaryIc50: 35.0,
    secondaryIc50: 20.0,
  ),
  // Serotonergic TCAs -> SERT + NET
  'journal_clomipramine': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.sert,
    primaryIc50: 45.0,
    secondaryIc50: 180.0,
  ),
  'journal_amitriptyline': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.sert,
    primaryIc50: 35.0,
    secondaryIc50: 110.0,
  ),
  'journal_imipramine': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.sert,
    primaryIc50: 45.0,
    secondaryIc50: 150.0,
  ),
  // Noradrenergic TCAs -> NET primary (50%–80%) + SERT secondary
  'journal_nortriptyline': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.net,
    primaryIc50: 45.0,
    secondaryIc50: 140.0,
    windowLow: kNetTherapeuticLow,
    windowHigh: kNetTherapeuticHigh,
  ),
  'journal_desipramine': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.net,
    primaryIc50: 40.0,
    secondaryIc50: 300.0,
    windowLow: kNetTherapeuticLow,
    windowHigh: kNetTherapeuticHigh,
  ),
  // Maintenance Antipsychotics -> D2 receptor
  'journal_olanzapine': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.d2,
    primaryIc50: 12.0,
    windowLow: kD2TherapeuticLow,
    windowHigh: kD2TherapeuticHigh,
  ),
  'journal_risperidone': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.d2,
    primaryIc50: 10.0,
    windowLow: kD2TherapeuticLow,
    windowHigh: kD2TherapeuticHigh,
  ),
  'journal_haloperidol': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.d2,
    primaryIc50: 1.5,
    windowLow: kD2TherapeuticLow,
    windowHigh: kD2TherapeuticHigh,
  ),
  // D2 partial agonists: high affinity (IC50 ~10-12 ng/mL), 80%–95% clinical PET window
  'journal_aripiprazole': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.d2,
    primaryIc50: 12.0,
    windowLow: kD2PartialAgonistTherapeuticLow,
    windowHigh: kD2PartialAgonistTherapeuticHigh,
    isPartialAgonist: true,
  ),
  'journal_brexpiprazole': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.d2,
    primaryIc50: 10.0,
    windowLow: kD2PartialAgonistTherapeuticLow,
    windowHigh: kD2PartialAgonistTherapeuticHigh,
    isPartialAgonist: true,
  ),
  'journal_amisulpride': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.d2,
    primaryIc50: 65.0,
    windowLow: kD2TherapeuticLow,
    windowHigh: kD2TherapeuticHigh,
  ),
  // Clozapine: low D2 affinity, effective clinical PET window 30%–65%
  'journal_clozapine': TargetOccupancyProfile(
    targetGroup: PdTargetGroup.d2,
    primaryIc50: 380.0,
    windowLow: kClozapineD2TherapeuticLow,
    windowHigh: kClozapineD2TherapeuticHigh,
  ),
};

/// Resolves a curated PET receptor/transporter occupancy profile for [drug].
TargetOccupancyProfile? resolveOccupancyProfile(DrugRecord? drug) {
  if (drug == null) return null;
  final direct = _kCuratedOccupancyProfiles[drug.drugId];
  if (direct != null) return direct;
  final nameLow = drug.name.toLowerCase();
  for (final entry in _kCuratedOccupancyProfiles.entries) {
    final keyToken = entry.key.replaceFirst('journal_', '').replaceAll('_', ' ');
    if (nameLow == keyToken) return entry.value;
  }
  return null;
}

/// Clinical AGNP TDM therapeutic plasma reference ranges (steady-state trough/
/// mean levels) for maintenance psychotropics.
const Map<String, TherapeuticRange> _kCuratedTherapeuticRanges = {
  // SSRIs
  'journal_citalopram': TherapeuticRange(
    lowMax: 50,
    midMin: 50,
    midMax: 110,
    highMax: 220,
    unit: 'ng/mL',
  ),
  'journal_escitalopram': TherapeuticRange(
    lowMax: 15,
    midMin: 15,
    midMax: 80,
    highMax: 160,
    unit: 'ng/mL',
  ),
  'journal_sertraline': TherapeuticRange(
    lowMax: 10,
    midMin: 10,
    midMax: 150,
    highMax: 300,
    unit: 'ng/mL',
  ),
  'journal_fluoxetine': TherapeuticRange(
    lowMax: 120,
    midMin: 120,
    midMax: 500,
    highMax: 1000,
    unit: 'ng/mL',
  ),
  'journal_paroxetine': TherapeuticRange(
    lowMax: 20,
    midMin: 20,
    midMax: 65,
    highMax: 120,
    unit: 'ng/mL',
  ),
  'journal_fluvoxamine': TherapeuticRange(
    lowMax: 60,
    midMin: 60,
    midMax: 230,
    highMax: 500,
    unit: 'ng/mL',
  ),
  // SNRIs & Atypical Antidepressants
  'journal_venlafaxine': TherapeuticRange(
    lowMax: 100,
    midMin: 100,
    midMax: 400,
    highMax: 800,
    unit: 'ng/mL',
  ),
  'journal_desvenlafaxine': TherapeuticRange(
    lowMax: 100,
    midMin: 100,
    midMax: 400,
    highMax: 800,
    unit: 'ng/mL',
  ),
  'journal_duloxetine': TherapeuticRange(
    lowMax: 30,
    midMin: 30,
    midMax: 120,
    highMax: 240,
    unit: 'ng/mL',
  ),
  'journal_vortioxetine': TherapeuticRange(
    lowMax: 10,
    midMin: 10,
    midMax: 40,
    highMax: 80,
    unit: 'ng/mL',
  ),
  'journal_mirtazapine': TherapeuticRange(
    lowMax: 30,
    midMin: 30,
    midMax: 80,
    highMax: 160,
    unit: 'ng/mL',
  ),
  // AGNP 2018 active moiety (bupropion + hydroxybupropion): 850–1500 ng/mL
  'journal_bupropion': TherapeuticRange(
    lowMax: 850,
    midMin: 850,
    midMax: 1500,
    highMax: 2000,
    unit: 'ng/mL',
  ),
  'journal_trazodone': TherapeuticRange(
    lowMax: 700,
    midMin: 700,
    midMax: 1000,
    highMax: 1200,
    unit: 'ng/mL',
  ),
  // TCAs
  'journal_amitriptyline': TherapeuticRange(
    lowMax: 80,
    midMin: 80,
    midMax: 200,
    highMax: 300,
    unit: 'ng/mL',
  ),
  'journal_clomipramine': TherapeuticRange(
    lowMax: 230,
    midMin: 230,
    midMax: 450,
    highMax: 600,
    unit: 'ng/mL',
  ),
  'journal_imipramine': TherapeuticRange(
    lowMax: 175,
    midMin: 175,
    midMax: 300,
    highMax: 450,
    unit: 'ng/mL',
  ),
  'journal_nortriptyline': TherapeuticRange(
    lowMax: 70,
    midMin: 70,
    midMax: 170,
    highMax: 300,
    unit: 'ng/mL',
  ),
  // Mood Stabilizers — serum contains dissociated Li+ ions only
  // (0.6–1.2 mmol/L = 4.2–8.3 mg/L Li+, matching group_id "Li" PK curve).
  'journal_lithium_carbonate': TherapeuticRange(
    lowMax: 4.2,
    midMin: 4.2,
    midMax: 8.3,
    highMax: 10.5,
    unit: 'mg/L',
  ),
  'journal_lithium': TherapeuticRange(
    lowMax: 4.2,
    midMin: 4.2,
    midMax: 8.3,
    highMax: 10.5,
    unit: 'mg/L',
  ),
  'journal_lamotrigine': TherapeuticRange(
    lowMax: 3000,
    midMin: 3000,
    midMax: 14000,
    highMax: 20000,
    unit: 'ng/mL',
  ),
  'journal_valproic_acid': TherapeuticRange(
    lowMax: 50000,
    midMin: 50000,
    midMax: 100000,
    highMax: 120000,
    unit: 'ng/mL',
  ),
  'journal_carbamazepine': TherapeuticRange(
    lowMax: 4000,
    midMin: 4000,
    midMax: 12000,
    highMax: 15000,
    unit: 'ng/mL',
  ),
  'journal_carbamazepin': TherapeuticRange(
    lowMax: 4000,
    midMin: 4000,
    midMax: 12000,
    highMax: 15000,
    unit: 'ng/mL',
  ),
  // Antipsychotics
  'journal_aripiprazole': TherapeuticRange(
    lowMax: 100,
    midMin: 100,
    midMax: 350,
    highMax: 1000,
    unit: 'ng/mL',
  ),
  'journal_olanzapine': TherapeuticRange(
    lowMax: 20,
    midMin: 20,
    midMax: 80,
    highMax: 100,
    unit: 'ng/mL',
  ),
  'journal_risperidone': TherapeuticRange(
    lowMax: 20,
    midMin: 20,
    midMax: 60,
    highMax: 120,
    unit: 'ng/mL',
  ),
  'journal_quetiapine': TherapeuticRange(
    lowMax: 100,
    midMin: 100,
    midMax: 500,
    highMax: 1000,
    unit: 'ng/mL',
  ),
  'journal_clozapine': TherapeuticRange(
    lowMax: 350,
    midMin: 350,
    midMax: 600,
    highMax: 1000,
    unit: 'ng/mL',
  ),
  'journal_haloperidol': TherapeuticRange(
    lowMax: 1,
    midMin: 1,
    midMax: 10,
    highMax: 15,
    unit: 'ng/mL',
  ),
  'journal_amisulpride': TherapeuticRange(
    lowMax: 100,
    midMin: 100,
    midMax: 320,
    highMax: 640,
    unit: 'ng/mL',
  ),
};

/// Looks up a curated AGNP TDM therapeutic reference window for [drug].
TherapeuticRange? resolveTherapeuticRange(DrugRecord? drug) {
  if (drug == null) return null;
  final direct = _kCuratedTherapeuticRanges[drug.drugId];
  if (direct != null) return direct;
  final nameLow = drug.name.toLowerCase();
  for (final entry in _kCuratedTherapeuticRanges.entries) {
    final keyToken = entry.key.replaceFirst('journal_', '').replaceAll('_', ' ');
    if (nameLow == keyToken) return entry.value;
  }
  return null;
}

/// Evaluates whether [value] (in [unit]) sits below, inside, or above [range].
TherapeuticZoneStatus evaluateTherapeuticZone({
  required double value,
  required String unit,
  required TherapeuticRange range,
  required double molecularWeight,
}) {
  final targetUnit = unit.isNotEmpty ? unit : range.unit;
  final midMin = convertConcentration(
    range.midMin,
    range.unit,
    targetUnit,
    molecularWeight,
  );
  final midMax = convertConcentration(
    range.midMax,
    range.unit,
    targetUnit,
    molecularWeight,
  );
  if (value < midMin) return TherapeuticZoneStatus.below;
  if (value > midMax) return TherapeuticZoneStatus.above;
  return TherapeuticZoneStatus.inRange;
}
