import 'package:test/test.dart';
import 'package:valence_pkpd/valence_pkpd.dart';

DdiConfig _ddiConfig() => DdiConfig.fromJson({
  'journal_only_classes': ['benzodiazepine', 'alcohol', 'maoi', 'mdma_empathogen'],
  'classes': [
    {'id': 'benzodiazepine', 'name': 'Benzodiazepines', 'zh_name': '苯二氮䓬类'},
    {'id': 'alcohol', 'name': 'Alcohol', 'zh_name': '酒精'},
    {'id': 'maoi', 'name': 'MAOIs', 'zh_name': '单胺氧化酶抑制剂'},
    {'id': 'mdma_empathogen', 'name': 'MDMA', 'zh_name': 'MDMA'},
  ],
  'interactions': [
    {
      'a': 'benzodiazepine',
      'b': 'alcohol',
      'severity': 'danger',
      'mechanism': 'cns_sedation',
      'dose_weighted': true,
      'zh_cn': '高危呼吸抑制',
      'zh_tw': '高危呼吸抑制',
      'en': 'Respiratory depression risk',
      'ja': '呼吸抑制リスク',
      'sources': ['FDA'],
      'reviewed_at': '2026-01-01',
    },
    {
      'a': 'maoi',
      'b': 'mdma_empathogen',
      'severity': 'danger',
      'mechanism': 'serotonin_toxicity',
      'dose_weighted': false,
      'zh_cn': '致命血清素综合征风险',
      'zh_tw': '致命血清素症候群風險',
      'en': 'Fatal serotonin syndrome risk',
      'ja': '致死的セロトニン症候群リスク',
      'sources': ['FDA'],
      'reviewed_at': '2026-01-01',
    },
  ],
}, strict: true);

void main() {
  group('P0 #2: DDI PK clearance alignment & ddi_washout_h (§30.10)', () {
    test(
      'DrugRecord parses and round-trips ddi_washout_h and rejects invalid values in strict mode',
      () {
        final raw = {
          'drug_id': 'journal_phenelzine',
          'name': 'Phenelzine',
          'ddi_class': 'maoi',
          'ddi_washout_h': 336.0,
          'model_type': 'one_compartment',
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {
            'half_life': 11.6,
            'ka': 1.2,
            'bioavailability': 0.85,
            'volume_of_distribution': 1.2,
          },
        };
        final rec = DrugRecord.fromRawJson(raw, strict: true);
        expect(rec.ddiWashoutH, 336.0);
        expect(rec.toRawJson()['ddi_washout_h'], 336.0);

        expect(
          () => DrugRecord.fromRawJson({...raw, 'ddi_washout_h': -10}, strict: true),
          throwsFormatException,
        );
        expect(
          () => DrugRecord.fromRawJson({...raw, 'ddi_washout_h': 0}, strict: true),
          throwsFormatException,
        );
        expect(
          () => DrugRecord.fromRawJson({...raw, 'ddi_washout_h': '14d'}, strict: true),
          throwsFormatException,
        );

        // Lenient mode drops invalid washout without aborting record recovery
        final lenient = DrugRecord.fromRawJson(
          {...raw, 'ddi_washout_h': -5},
          strict: false,
        );
        expect(lenient.ddiWashoutH, isNull);
      },
    );

    test(
      'long half-life clonazepam stays active for DDI well beyond short subjective duration_phases',
      () {
        final clonazepam = DrugRecord.fromRawJson({
          'drug_id': 'journal_clonazepam',
          'name': 'Clonazepam',
          'ddi_class': 'benzodiazepine',
          'model_type': 'one_compartment',
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {
            'half_life': 39.5,
            'ka': 1.2,
            'bioavailability': 0.9,
            'volume_of_distribution': 3.0,
          },
          'duration_phases': {
            'oral': {'onset_h': 0.67, 'peak_h': 3.0, 'offset_h': 4.5, 'total_h': 10.0},
          },
        });
        final alcohol = DrugRecord.fromRawJson({
          'drug_id': 'journal_alcohol',
          'name': 'Alcohol',
          'ddi_class': 'alcohol',
          'model_type': 'widmark_bac',
          'routes': [
            {'route': 'oral', 'unit': 'g'},
          ],
          'parameters': {'widmark_r': 0.615, 'widmark_vmax_mg_dl_h': 15.0},
        });

        final t0 = 1000.0;
        final clonaDose = DoseRecord(
          doseId: 'c1',
          drugId: clonazepam.drugId,
          doseAmount: 1.0,
          timestamp: t0,
          route: 'oral',
        );
        final endH = resolveDoseActiveEndH(clonazepam, clonaDose);
        // 39.5 * 5 = 197.5h >> 10h subjective duration
        expect(endH, closeTo(t0 + 197.5, 1e-6));

        // Taking alcohol 24h after clonazepam MUST still trigger high-risk BZD + Alcohol warning
        final warnings = evaluateActiveInteractions(
          [
            clonaDose,
            DoseRecord(
              doseId: 'a1',
              drugId: alcohol.drugId,
              doseAmount: 30000.0,
              timestamp: t0 + 24.0,
              route: 'oral',
            ),
          ],
          (id) => id == clonazepam.drugId ? clonazepam : alcohol,
          config: _ddiConfig(),
          nowH: t0 + 25.0,
        );
        expect(warnings, isNotEmpty);
        expect(warnings.first.severity, DdiSeverity.danger);
      },
    );

    test(
      'explicit ddi_washout_h keeps irreversible MAOI active across 14-day washout period',
      () {
        final phenelzine = DrugRecord.fromRawJson({
          'drug_id': 'journal_phenelzine',
          'name': 'Phenelzine',
          'ddi_class': 'maoi',
          'ddi_washout_h': 336.0, // 14-day clinical washout despite 11.6h plasma half-life
          'model_type': 'one_compartment',
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {
            'half_life': 11.6,
            'ka': 1.2,
            'bioavailability': 0.85,
            'volume_of_distribution': 1.2,
          },
        });
        final mdma = DrugRecord.fromRawJson({
          'drug_id': 'journal_mdma',
          'name': 'MDMA',
          'ddi_class': 'mdma_empathogen',
          'model_type': 'one_compartment',
          'routes': [
            {'route': 'oral', 'unit': 'mg'},
          ],
          'parameters': {
            'half_life': 8.7,
            'ka': 1.4,
            'bioavailability': 0.8,
            'volume_of_distribution': 5.0,
          },
        });

        final t0 = 2000.0;
        final maoiDose = DoseRecord(
          doseId: 'm1',
          drugId: phenelzine.drugId,
          doseAmount: 15.0,
          timestamp: t0,
          route: 'oral',
        );
        expect(resolveDoseActiveEndH(phenelzine, maoiDose), closeTo(t0 + 336.0, 1e-6));

        // 10 days (240h) later, phenelzine plasma is gone (5*11.6=58h) but MAO inhibition persists
        final warnings = evaluateActiveInteractions(
          [
            maoiDose,
            DoseRecord(
              doseId: 'e1',
              drugId: mdma.drugId,
              doseAmount: 100.0,
              timestamp: t0 + 240.0,
              route: 'oral',
            ),
          ],
          (id) => id == phenelzine.drugId ? phenelzine : mdma,
          config: _ddiConfig(),
          nowH: t0 + 241.0,
        );
        expect(warnings, isNotEmpty);
        expect(warnings.first.severity, DdiSeverity.danger);

        // After 14-day washout (350h), warning clears
        final cleared = evaluateActiveInteractions(
          [
            maoiDose,
            DoseRecord(
              doseId: 'e2',
              drugId: mdma.drugId,
              doseAmount: 100.0,
              timestamp: t0 + 350.0,
              route: 'oral',
            ),
          ],
          (id) => id == phenelzine.drugId ? phenelzine : mdma,
          config: _ddiConfig(),
          nowH: t0 + 351.0,
        );
        expect(cleared, isEmpty);
      },
    );
  });
}
