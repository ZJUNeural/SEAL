# SEAL Monte Carlo

在 MATLAB 中从主工程根目录运行下面的示例。也可以先运行 `seal_setupValidatedAlgorithmLibrary`。模块共用主工程的 Registry V2、DataGeneration 和 Validation/Metrics。避免递归加载整个仓库，嵌套工程也有同名函数。

```matlab
addpath(fullfile(pwd, 'SEAL_MonteCarlo'))
[r, check] = example_monte_carlo();
disp(check.validation)
```

[入门示例](example_monte_carlo.m) 使用修正后的 BEM 第 3、7 例，比较 MNE、sLORETA 和 Champagne。第二次重新生成数据并重新求解，预期得到 `verified`、2 个相同试次和 6 行相同指标。传入 `example_monte_carlo(outputDir)` 可更改结果目录。

## 何时使用原 Benchmark

| 需求 | [Phase 5 Benchmark](../core/functional/benchmark/seal_runSimulationBenchmark.m) | Monte Carlo |
| --- | --- | --- |
| 改变实验条件 | 单因素扫描，真实源与噪声分层重复 | 源数、面积、SNR、波形、噪声类型的笛卡尔积，或固定用例 |
| 正逆模型 | 可分别指定，默认传感器增益失配 5% | 共用导场，固定方向。固定用例有独立参考和白化协议 |
| 复现与统计 | 分层种子、原子检查点、长表、配对比较 | 按条件和迭代派生种子，跨 SNR 配对，方案回放或快照，每算法每试次一行 |
| 定位误差 | DLE 按活动顶点，SeedDLE 要求每个种子分区都有峰 | MeanDLE 按种子，仅对有峰的分区取均值，检查 DLEEvaluatedSourceCount |
| 时间误差 | 归一化 Frobenius 距离和相对 RMSE | MSE 先做最小二乘幅值校正，再取均方误差 |
| EMD | 默认开启，正则化 5 mm，估计前 1000 点并入真值支持集 | full 默认开启，普通模板默认关闭，默认最多 512 点，正则化 1 mm |

两套配置、种子、输出表和检查点各自独立。相同的种子数字不会产生相同的数据。比较结果前请核对真值、正逆模型、噪声、单位、支持点和漏检处理。固定案例使用 `caseIndices`，每例只运行一次。

## 按需生成数据

```matlab
cfg = seal_mc_default_config('bem');
cfg.numIterations = 2;
cfg.scenarios.nPatch = [1 2];
cfg.scenarios.snrDb = [0 10];
cfg.scenarios.patchAreaMm2 = [100 1200];
cfg.algorithms = {'MNE','sLORETA','eLORETA','LCMV','Champagne'};

file = seal_mc_create_plan(cfg);       % 只写入生成配置
r = seal_mc_validate(file, cfg);       % 生成、求解、计算指标
check = seal_mc_validate(r.runDir);    % 重新生成并与已有结果核对
disp(r.summary(:,{'algorithm','n_patch','snr_db','patch_area_mm2', ...
    'n_ok','n_failed','n_not_converged','MeanDLE_mean','TopTrueAreaDice_mean','AveragePrecision_mean'}))
```

也可以直接运行 `r = run_seal_monte_carlo(cfg);`。独立参数文件仅记录数据生成条件、种子规则、线程、模型和代码校验信息。算法与评价参数随结果保存。要在同一输入上比较另一组算法，可运行 `seal_mc_validate(r.runDir, {'MNE','FOCUSS'})`。如需修改原生参数，使用 `cfg.algorithmOptions.ByAlgorithm.VSSI_GGD.MaxOuterIterations = 24;` 等设置，再将 cfg 作为第二个参数。

| 配置 | 数据设计 | 预设 |
|---|---|---|
| quick 或 bem | 随机 BEM，32 通道、324 顶点，默认 8 个场景各 2 次 | [quick.mat](plans/quick.mat) |
| sphere | 随机球模型，32 通道、642 顶点 | 用 `seal_mc_default_config('sphere')` 创建 |
| bem8 | 固定 BEM，1 或 2 个源，每个区域 1 或 5 个顶点，0 或 10 dB | [bem8.mat](plans/bem8.mat) |
| sphere16 | 固定球模型，1 或 2 个源，半径 12 或 22 mm，−5、0、10 或 20 dB | [sphere16.mat](plans/sphere16.mat) |
| full | 53 通道、4,747 顶点，默认 6,480 次试验 | 使用主工程 `sample/data` 下的 Gain_4747_default.mat 和 Cortex_4747_default.mat。可自定义 gainFile 和 cortexFile |

随附的参数文件使用相对仓库路径。在其他机器上加载时会核对模型和生成器指纹。若改变了生成代码或头模，使用新配置重新创建参数文件。随机场景对相同条件的不同 SNR 共用源、位置和噪声实现，仅改变噪声幅度。网格面积为离散近似，实际面积记录在 metadata 中。

三个随附方案用当前主工程的生成代码重建。历史方案若因指纹不同被拒绝，请在对应版本中回放。请勿改写历史指纹。可用原实验参数另建方案用于比较。

## 回放和单独评分

```matlab
plan = fullfile(fileparts(which('seal_mc_validate')), 'plans','bem8.mat');
t = seal_mc_replay_trial(plan, 7);
[row, X] = seal_mc_solve_trial(t, 'MNE');

[trial, estimate, row] = example_replay_monte_carlo_result(r.runDir, 1, 'sLORETA');
rows = example_replay_scenario_algorithms(r, 1, {'MNE','FOCUSS'}, 2);
```

[t.source 与 t.sensor 的生成入口](seal_mc_run_trial.m)产生顶点 × 时间、通道 × 时间矩阵。若只想评估已有的估计矩阵，可以调用以下函数。

```matlab
scores = seal_mc_evaluate_estimate(struct(), X, t.source, ...
    t.activeIndices, t.seedVertices, t.cortex, t.cfg);
```

固定基准也可在 MATLAB 中直接调用[球模型](../Algorithms/benchmarks/external_reference_20261205/generate_reference_cases.p)和 [BEM](../Algorithms/benchmarks/bem_reference_20261207/generate_bem_cases.p) 脚本。第二参数传入空矩阵时只在内存中生成。BEM 先对选出的顶点排序再计算权重，避免距离顺序和索引顺序不一致。

```matlab
cfg = seal_mc_default_config('bem8');
addpath(cfg.paths.referenceDataDir);
[cases, model] = generate_bem_cases(cfg.paths.gainFile, [], [3 7]);
```

## 结果解读

- 默认在本目录的 `results/` 内新建独立运行目录。recipe.mat 保存生成条件，metadata.mat 保存配置和试次指纹，metrics 与 summary 各提供 MAT 和 CSV 文件。验证时另写 validation.mat。运行时每个试次生成一次，供所有选定算法共享。需要保存随机试验的模型和 ROI 快照时，设 `cfg.storageMode = 'snapshot'` 并调用 `run_seal_monte_carlo(cfg)`。
- `fresh` 表示首次评价，`verified` 表示与基线的数据指纹、代码版本及评分一致，`comparison` 表示运行设置有变化。校验不比较耗时。指标表中 `status` 为 ok、empty 或 failed，`converged` 分别以 1、0、NaN 表示明确收敛、未收敛和未知。
- DLE 和 SD 以毫米表示。DLE 只计入能定位峰值的种子，结合 DLEEvaluatedSourceCount 查看。TopTrueAreaDice 按真值面积截断，PR_AUC 和 AveragePrecision 报告平均精确率。采用相同正逆模型和模拟噪声协方差，适合做受控对照。
- [算法适配](seal_mc_run_algorithm.m) 从 Registry V2 获取求解器，保留新版已有的参数、白化和单位换算。没有专用参数规则的注册项通过 seal_runAlgorithm 调用。去偏组稀疏算法仅使用 `DeESI`，例如 `cfg.algorithmOptions.ByAlgorithm.DeESI.MaxIterations = 2000;`。TFMxNE_MNE 是 TFMxNE 的参数预设。未注册的外部 SSM 不随本模块启用。
- `cfg.metrics.emd.solverPolicy` 支持 auto、exact 和 sinkhorn。精确 EMD 需要 Optimization Toolbox。auto 在精确求解不可用时回退到去偏 Sinkhorn。静息态噪声需要 Signal Processing Toolbox。
- `verified` 只表示回放一致。报告 EMD 前请检查 `EMD_method`、`EMD_sinkhorn_converged` 和 `EMD_marginal_residual`。若收敛标志为 0，当前汇总仍包含该有限估计值，建议提高 `cfg.metrics.emd.maxIterations` 后用 `seal_mc_validate(r.runDir,cfg)` 在同一数据上重算。算法本身的收敛状态另见 `converged`。

## 依赖与测试

两份模型均为固定法向模板导场，用 MNE-Python 1.6.0 构建。[球模型](../Algorithms/benchmarks/external_reference_20261205/model.mat) 为半径 90 mm 的球形头模，径向偶极子位于 65 mm 球面。[BEM 模型](../Algorithms/benchmarks/bem_reference_20261207/model.mat) 来自 fsaverage 三层 BEM、ico2 白质面和标准 10–20 电极。仅包含导场、几何和通道等模板信息。求解器取自 [SEAL 算法目录](../Algorithms/registry/README.md)。

```matlab
root = fileparts(which('seal_mc_validate'));
assertSuccess(runtests(fullfile(root,'tests')))
```
