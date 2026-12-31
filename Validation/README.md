# SEAL 评价指标

主工程的空间评价和 EMD 实现位于 `Validation/Metrics`。GUI、Benchmark 和 `seal_setupValidatedAlgorithmLibrary` 已接入。单独使用时，在主工程根目录执行以下 MATLAB 代码，避免递归加载嵌套工程和对照测试中的同名函数。

```matlab
addpath(fullfile(pwd,'Validation','Metrics'),'-begin');
info.Vertices = [(0:4).' zeros(5,2)];
r = seal_evaluate_spatial_metrics([0 0 1 0 0], [2 3], 2, info, ...
    'MetricsToCompute', {'DLE','SeedDLE','SD','PR_AUC'});
disp([r.MeanDLE r.MeanSeedDLE r.SD])  % [0 1 0]
```

峰位于活动顶点 3，离种子 2 一个坐标单位。顶点 2 所在分区没有峰，记录在 `DLEMissingTrueIndices` 中。比较实验时同时检查漏检和距离单位。

## 指标定义

| 项目 | 主工程 | 嵌套工程中的差异 |
| --- | --- | --- |
| DLE | 第 2 个参数给出分区中心。按输入顺序去重，缺峰分区的 NaN 不计入均值。SeedDLE 用第 3 个参数，任一分区漏检时整体为 NaN。 | 新版基础函数对中心排序，等距并列可能改变分区。Monte Carlo 把种子传给第 2 个参数，并单列有效源数，缺峰处理与 SeedDLE 不同。 |
| SD | 到最近活动点距离的加权均方根，权重为输入向量的绝对值。对时序做空间评价时传入每行能量。 | 合入新版对不连通网格的处理。零权重点忽略，正权重点不可达时为 Inf。 |
| ROC、PR 和二值分类 | 标准 ROC-AUC 与随机空间平衡诊断分开。PR_AUC 是并列分数组合后的平均精度，保留基线、提升量及空选择起点。 | 共有分类指标公式相同。新版 PR 诊断数组不含空选择起点。 |
| 时序 | MSE_Values 为两个矩阵分别归一化后的 Frobenius 距离。Benchmark 将 MSE 请求展开为 NormalizedFrobeniusDistance 和 RelativeRMSE。 | 新版 Validation 没有时间序列参数。Monte Carlo 单独做最小二乘缩放并求均方误差，另有 TopTrueAreaDice 等独立指标。 |

## 距离与 EMD

- 底层距离使用坐标单位，Benchmark 报毫米。测地距离优先使用预计算矩阵，其次按无向皮层边长求最短路径。无几何连接信息时保留警告和欧氏回退。
- 若非零质量跨越不连通区域，默认测地代价沿用所选点间最大有限正距离的两倍。结果标注 `EMD_Details.IsApproximate` 和 `DisconnectedCostPenalty`。无可用正距离时返回 NaN 和失败原因。自定义代价矩阵优先。
- 保留六参数单输出调用。可用第七、八个参数指定求解策略和精确求解规模上限，第二个输出提供诊断。默认 auto 在 200 点以内优先尝试线性规划，缺少 linprog 时退回去偏 Sinkhorn。显式 exact 要求 linprog。核对 `SinkhornConverged` 和 `SinkhornMarginalResidual` 后再报告近似值。
- 主工程默认迭代上限 1000，按运输计划的边际残差判断收敛。嵌套新版默认 500，判断缩放向量变化。主工程默认保留估计的前 1000 点及全部真实支持点，新版 Monte Carlo 默认最多 512 点。复现实验时应固定支持集、代价、单位、正则化、迭代和求解器版本。
- 本次仅合并 Validation。嵌套工程及 Monte Carlo 入口保持原样。旧实验使用的源码指纹可能与合并后不同，重现原实验请保留原代码与配置。

## 回归检查

```matlab
r = runtests({'test/TestValidationMetrics.m','test/TestSpatiotemporalEvaluation.m', ...
    'test/TestBenchmarkMetricsPhase5.m','test/phase5/TestBenchmarkMetricContractsV2Phase5.m', ...
    'test/TestSimulationBenchmarkPhase5.m'});
assertSuccess(r);
```
