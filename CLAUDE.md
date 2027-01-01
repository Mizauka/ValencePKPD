# ValencePKPD：纯 Dart PK/PD、校准与 DDI 引擎

本仓是 Valence 工作台的纯 Dart 定量药代动力学 / 药效动力学与相互作用（DDI）计算核心（无 Flutter 依赖，GPL-3.0），消费 `valence_drug_data_list` 的药物与 DDI JSON，并由 `ValenceClient`（`lib/engine/index.dart`）再导出。

## 谁说了算（跨仓契约真理源）

`../ValenceClient/spec/30-dataset-and-ddi.md` → 本文件 → `.agents/rules/pharmacology-and-contract.md` → 代码。

- **严禁在本仓私自发明 JSON 字段名、枚举值或静默回退逻辑**。凡涉及 `DrugRecord`、`DosageTiers`、`ActiveMetaboliteSpec`、`VdBasis`、`DdiConfig` 的解析键或语义变更，必须先对齐 `spec/30-dataset-and-ddi.md`。
- 任何 AI 生成的产出都不署名：提交信息、PR 描述、代码注释、文档末尾严禁出现 `Co-Authored-By`、`Generated with …` 等归属行。

## 历史事故教训（为什么必须先读本文件）

过往多 Agent 跨仓并行修改时，因本仓缺少事先阅读规范、且未在有 Dart 工具链的环境下与 `ValenceDrugDataList` 跑跨包契约联调，曾导致：
1. **字段与枚举撕裂**：数据仓写入 `vd_basis: "VdF"` / `"unknown"`、`estimated_params`、`ddi_class_status: "none_confirmed"`，引擎却只认 `"Vd/F"` / `estimated_pk` 并忽略 `none_confirmed` 回退按 `category` 误分类，严格解析与 DDI 判定双双失真。
2. **物理血药浓度与药效权重混同**：将 `active_metabolite.potency_ratio` 乘入物理浓度曲线 `concentrations`（使可待因等前药血药浓度虚增数倍），且漏算高首过药物（安非他酮、文拉法辛、右美沙芬）的肠肝首过代谢物生成量。
3. **盐基/前药质量与离子摩尔基准错位**：`alias_of` 归并丢弃给药盐的 `equivalence_factor`，双价盐（$\text{Li}_2\text{CO}_3 \to 2\text{ Li}^+$）摩尔换算漏算化学计量数，血锂治疗窗混用碳酸锂盐质量与血清 $\text{Li}^+$ 离子质量。
4. **DDI 正则与镇静权重越界**：`isVerifiedDdiSource` 子串匹配尾部空格破坏 11 条单测；`_evaluatePairDoseWeightedSeverity` 对非 `cns_sedation` 机制误套用镇静权重降级告警。

## 红线与常用命令

```bash
dart pub get
dart analyze
dart test
```

- 每次改动代码后，**必须**在本仓跑通 `dart analyze`（0 issue）与 `dart test`（全绿）；若联动修改了 `ValenceDrugDataList` 或 `ValenceClient`，还必须在 `ValenceClient` 用临时 `pubspec_overrides.yaml` 跑通 `test/contract/dataset_engine_contract_test.dart` 与 `curated_tiers_drift_test.dart`（跑完删掉 `pubspec_overrides.yaml`）。
- 引擎中 `DdiConfig.empty` 必须保持零硬编码 DDI 规则；`_kCuratedDosageTiers` 与数据仓重叠的 75 个 ID 必须保持零漂移。

## 细则

| 主题 | 路径 | 什么时候读 |
| --- | --- | --- |
| 定量 PK/PD、TDM 与 DDI 引擎防呆细则 | `.agents/rules/pharmacology-and-contract.md` | 改 `types.dart`、`pk_simulation.dart`、`special.dart`、`therapeutic_range.dart`、`dosage_tiers.dart`、`ddi*.dart` 之前必读 |
