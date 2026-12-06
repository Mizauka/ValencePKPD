/// Structured clinical package insert or harm-reduction monograph loaded
/// lazily per dataset shard from `valence_drug_data_list/assets/data/inserts/`.
class DrugPackageInsert {
  const DrugPackageInsert({
    required this.drugId,
    required this.source,
    required this.sourceType,
    this.sourceUrl = '',
    this.secondaryUrls = const [],
    this.title = '',
    this.effectiveDate = '',
    this.boxedWarning = '',
    this.indications = '',
    this.dosageAndAdministration = '',
    this.dosageFormsAndStrengths = '',
    this.contraindications = '',
    this.warnings = '',
    this.adverseReactions = '',
    this.drugInteractions = '',
    this.overdosage = '',
    this.pharmacokinetics = '',
    this.harmReductionNotes = '',
  });

  final String drugId;
  final String source;
  final String sourceType;
  final String sourceUrl;
  final List<String> secondaryUrls;
  final String title;
  final String effectiveDate;
  final String boxedWarning;
  final String indications;
  final String dosageAndAdministration;
  final String dosageFormsAndStrengths;
  final String contraindications;
  final String warnings;
  final String adverseReactions;
  final String drugInteractions;
  final String overdosage;
  final String pharmacokinetics;
  final String harmReductionNotes;

  bool get hasContent =>
      boxedWarning.isNotEmpty ||
      indications.isNotEmpty ||
      dosageAndAdministration.isNotEmpty ||
      dosageFormsAndStrengths.isNotEmpty ||
      contraindications.isNotEmpty ||
      warnings.isNotEmpty ||
      adverseReactions.isNotEmpty ||
      drugInteractions.isNotEmpty ||
      overdosage.isNotEmpty ||
      pharmacokinetics.isNotEmpty ||
      harmReductionNotes.isNotEmpty;

  factory DrugPackageInsert.fromJson(
    String drugId,
    Map<String, dynamic> json,
  ) => DrugPackageInsert(
    drugId: drugId,
    source: json['source']?.toString().trim() ?? '',
    sourceType: json['source_type']?.toString().trim() ?? '',
    sourceUrl: json['source_url']?.toString().trim() ?? '',
    secondaryUrls:
        (json['secondary_urls'] as List<dynamic>?)
            ?.map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList() ??
        const [],
    title: json['title']?.toString().trim() ?? '',
    effectiveDate: json['effective_date']?.toString().trim() ?? '',
    boxedWarning: json['boxed_warning']?.toString().trim() ?? '',
    indications: json['indications']?.toString().trim() ?? '',
    dosageAndAdministration:
        json['dosage_and_administration']?.toString().trim() ?? '',
    dosageFormsAndStrengths:
        json['dosage_forms_and_strengths']?.toString().trim() ?? '',
    contraindications: json['contraindications']?.toString().trim() ?? '',
    warnings: json['warnings']?.toString().trim() ?? '',
    adverseReactions: json['adverse_reactions']?.toString().trim() ?? '',
    drugInteractions: json['drug_interactions']?.toString().trim() ?? '',
    overdosage: json['overdosage']?.toString().trim() ?? '',
    pharmacokinetics: json['pharmacokinetics']?.toString().trim() ?? '',
    harmReductionNotes: json['harm_reduction_notes']?.toString().trim() ?? '',
  );

  Map<String, dynamic> toJson() => {
    'source': source,
    'source_type': sourceType,
    if (sourceUrl.isNotEmpty) 'source_url': sourceUrl,
    if (secondaryUrls.isNotEmpty) 'secondary_urls': secondaryUrls,
    if (title.isNotEmpty) 'title': title,
    if (effectiveDate.isNotEmpty) 'effective_date': effectiveDate,
    if (boxedWarning.isNotEmpty) 'boxed_warning': boxedWarning,
    if (indications.isNotEmpty) 'indications': indications,
    if (dosageAndAdministration.isNotEmpty)
      'dosage_and_administration': dosageAndAdministration,
    if (dosageFormsAndStrengths.isNotEmpty)
      'dosage_forms_and_strengths': dosageFormsAndStrengths,
    if (contraindications.isNotEmpty) 'contraindications': contraindications,
    if (warnings.isNotEmpty) 'warnings': warnings,
    if (adverseReactions.isNotEmpty) 'adverse_reactions': adverseReactions,
    if (drugInteractions.isNotEmpty) 'drug_interactions': drugInteractions,
    if (overdosage.isNotEmpty) 'overdosage': overdosage,
    if (pharmacokinetics.isNotEmpty) 'pharmacokinetics': pharmacokinetics,
    if (harmReductionNotes.isNotEmpty)
      'harm_reduction_notes': harmReductionNotes,
  };
}
