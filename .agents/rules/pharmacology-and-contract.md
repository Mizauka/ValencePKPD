# 定量 PK/PD、TDM 与 DDI 引擎防呆细则

适用：修改 `lib/src/types.dart`、`lib/src/pk_simulation.dart`、`lib/src/pk/special.dart`、`lib/src/calibration.dart`、`lib/src/pd/` 下任何模块之前。

## 1. JSON 严格解析与跨仓字段对齐（`spec/30`）

- `strict: true` 是内置与标准药物库的默认路径：新增合法同义枚举（如 `VdBasis` 接受 `Vd/F`、`VdF`、`vd_over_f`、`V1/F`、`Vss/F`、`Vz/F`，以及显式 `"unknown"` 解析为 `null`）必须与 `spec/30` §30.14 保持逐字一致，严禁一边放行、另一边抛 `FormatException`。
- `estimated_params` / `estimated_parameters` / `estimated_pk_parameters` 与 `estimated_pk` 并存时：若存在细粒度参数表（Map/List），`DrugRecord.estimatedPkParameters` 只收录值为估算的参数键，不得再塞入整表通配符 `'*'`（§30.13）。
- `DosageTiers.tryFromJson` 解析 `routes[route]` 子对象时，未显式声明 `scope` 的子对象必须继承外层 `dosage_tiers.scope`（而非硬编码退回 `'single'`），显式声明了 `scope` 的子对象则按自身 `scope` 覆盖（§30.5）。

## 2. 质量当量、化学计量与分布容积基准

- **别名归并保当量**：`simulatePk` 通过 `alias_of` 将给药记录归并到规范主记录时，必须先按 `_computeAliasDoseEquivalenceScale` 折算给药毫克数（优先取给药记录 `parameters.equivalence_factor / canonicalYield`，次取分子量×`molar_stoichiometry` 比值），防止盐/前药剂量按 1:1 当成游离碱或活性离子输入。
- **摩尔化学计量（`molar_stoichiometry`）**：1 mol 盐解离出多个活性离子（如 $\text{Li}_2\text{CO}_3 \to 2\text{ Li}^+$，`molar_stoichiometry: 2.0`）时，`DrugRecord.effectiveMolarWeight`（`molecularWeight / stoichiometry`）与 `_computeMolarFactor` 必须同步计入化学计量因子，保证 `mg/L ↔ mmol/L` 与 TDM 线性窗换算一致。
- **表观容积还原**：当 `effectiveVdBasis == VdBasis.vdOverF` 时，模拟核必须用同记录参考口服生物利用度还原真实容积 $V_{d,\text{true}} = (V_d/F) \cdot F_{\text{oral}}$，严禁让口服吸收分支再除一次未还原的 $V_d/F$（否则血药浓度被乘上 $F^2$）。
- **`IU` 生物效价单位**：当 `dose_unit == 'IU'` 且 `parameters.iu_potency_mg_per_iu > 0` 时，质量剂量换算必须乘该系数，严禁把 `10 IU` 当作 `10 mg` 投入质量分布容积。

## 3. 活性代谢物物理浓度 vs 药效浓度解耦（§30.11）

- `SimulationOutput.concentrations` 与 `metaboliteConcentrations` **永远只能表示未乘 `potency_ratio` 的物理质量/摩尔浓度**，以供血检化验校准（`computeCalibrationBand` / `estimateIndividualPkMap`）和 TDM 治疗窗直接比对。
- `ActiveMetaboliteSpec.potencyRatio` **只能**乘入 `SimulationOutput.effectConcentrations`（缺省回退 `effectiveConcentrations`），供 `effect_curve.dart`（受体占有率/主观强度）与 `tolerance.dart`（受体下调 ODE）消费。校准缩放（`applyCalibrationBandToOutput` / MAP 校准输出）必须同步缩放 `effectConcentrations`。
- 母药+代谢物物理总和仅在 `metSpec.includeInPkSum`（即 `activeMoietySum ?? (potencyRatio == 1.0)`）为真时写入 `concentrations`，对应 AGNP 活性总和 TDM 窗（氟西汀+去甲氟西汀 `120–500 ng/mL`、安非他酮+羟基安非他酮 `850–1500 ng/mL`、文拉法辛+ODV `100–400 ng/mL`、利培酮+9-OH `20–60 ng/mL`、三环类母药+去甲代谢物）。
- 当 `met.presystemic == true` 且给药途径为肠肝首过途径（`oral` / `rectal` / `sublingual`）时，`activeMetaboliteAmount` 必须叠加首过两步 Bateman 分支 $\max(0, f_a - F_{\text{parent}}) \cdot f_m \cdot \frac{\text{MW}_{\text{met}}}{\text{MW}_{\text{parent}}}$，防止低母药 $F$ 吞掉首过代谢物。

## 4. DDI 分类、活跃窗口与剂量加权防呆

- **尊重 `ddiClassConfirmedNone`**：当 `drug.ddiClassConfirmedNone == true`（来自 `ddi_class_status: "none_confirmed"`）时，`classifyDrugDdiGroup` 必须立即返回 `null`，绝不允许再走 `category` 或 `DrugSource` 启发式兜底；`classifyDrugDdiClasses` 仍须并入显式 `secondaryDdiClasses` 与 `activeMetabolite?.ddiClass`。
- **活跃窗口覆盖活性代谢物与洗脱期（§30.10）**：`resolveDoseActiveEndH` 与模拟曲线尾端扫描必须同时纳入 `activeMetabolite.halfLife`（5 个半衰期）及 `effectiveConcentrations` 残余量，避免母药快清除而长半衰期活性代谢物（去甲氟西汀、去甲地西泮、去甲氯米帕明）仍在体内时提前解除 DDI 告警。
- **镇静剂量加权严禁跨机制滥用（§30.8）**：`_evaluatePairDoseWeightedSeverity` 仅允许在 `rule.doseWeighted && rule.mechanism == 'cns_sedation'` 时执行（`maoi` 绝对禁忌始终豁免降级）；非 `cns_sedation` 机制即使外部错误传入 `dose_weighted: true` 也严禁套用 `_sedationWeightOf`。
- **文献核实判定（`isVerifiedDdiSource`）**：机构缩写（`FDA`、`EMA`、`PMDA`、`MHRA`、`WHO`、`CDC`、`NICE`、`CANMAT`、`AGNP` 等）必须用单词边界正则 `\b...\b` 匹配，严禁写带尾随空格的子串（如 `'fda '`）；同时识别知名药理专著（`Stockley`、`CredibleMeds`、`Meyler`、`Goodman & Gilman`、`LiverTox`）与标准作者年份引文格式。
