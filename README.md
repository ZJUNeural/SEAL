# SEAL

[![MATLAB](https://img.shields.io/badge/MATLAB-R2022b%2B-blue.svg)](https://www.mathworks.com/products/matlab.html)
[![License](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

**SEAL** 是一款用于 EEG 源成像的 MATLAB 工具箱。你可以在图形界面中管理数据、预处理信号、估计并显示皮层源活动，也可以通过脚本生成仿真数据、比较算法并回放实验。

**SEAL** is a MATLAB toolbox for EEG source imaging. Use the graphical interface to organize recordings, preprocess signals, and visualize estimated cortical activity. Use the scripting interface to simulate data, compare solvers, and replay experiments.

[快速开始 · Quick start](#quick-start) · [算法 · Algorithms](#algorithms) · [仿真 · Simulation](#simulation) · [文档 · Documentation](#documentation) · [贡献者 · Contributors](#contributors)

<a id="quick-start"></a>
## 快速开始 · Quick start

需要 MATLAB R2022b 或更高版本和 Signal Processing Toolbox。部分小波功能还需要 Wavelet Toolbox。

Use MATLAB R2022b or later with Signal Processing Toolbox. Some wavelet features also require Wavelet Toolbox.

> [!IMPORTANT]
> 启动时，SEAL 会检查每个注册项能否在本项目的 `Algorithms/` 中找到求解器。当前版本有部分注册项缺少对应的求解器，初始化会在 `seal_IRES` 处停止。请先核对[注册文件和求解器](#algorithms)。
>
> At startup, SEAL checks that every registered solver resolves inside this project's `Algorithms/` directory. Some registered solvers are missing from the current checkout, so initialization stops at `seal_IRES`. Check the [registry and solver files](#algorithms) before running the examples.

### 安装与启动 · Installation and launch

下载并解压仓库 ZIP，或使用 Git 克隆仓库。保留原有的目录层级。

Download and extract the repository ZIP, or clone it with Git. Keep the directory structure intact.

```bash
git clone https://github.com/ZJUNeural/SEAL.git
cd SEAL
```

在 MATLAB 中进入包含 `SEAL.m` 的仓库根目录，运行以下命令打开界面。从其他目录启动时，先用 `addpath` 添加仓库根目录即可。

In MATLAB, open the repository root containing `SEAL.m` and run the command below. If you are working elsewhere, use `addpath` to add just the repository root first.

```matlab
SEAL
```

启动程序会加载所需模块，保留当前工作目录，且不会调用 `savepath`。旧脚本仍可通过 `app/SEAL.m` 启动。请避免递归加载整个仓库，以免测试文件或其他副本中的同名函数干扰运行。

The launcher loads the required modules, keeps the current working directory, and leaves the saved MATLAB path unchanged. Older scripts can still use `app/SEAL.m`. Avoid adding the entire repository recursively, since tests or other copies can introduce functions with the same names.

### 图形界面 · Graphical interface

| 功能 · Feature | 中文 | English |
| --- | --- | --- |
| 数据管理 · Data management | 按项目、协议和会话组织记录。节点保存元数据和文件路径，大型数据按需加载。 | Organize recordings by project, protocol, and session. Nodes store metadata and file paths, while large datasets load on demand. |
| 导入与预处理 · Import and preprocessing | 导入 EEG/MEG 数据，进行高通、低通、带通或带阻滤波、降采样、重参考、插值和表面拉普拉斯变换。 | Import EEG/MEG recordings and apply high-pass, low-pass, band-pass, or band-stop filters, downsampling, re-referencing, interpolation, and surface Laplacian transforms. |
| 成像与可视化 · Imaging and visualization | 选择逆解算法，查看 EEG 波形、皮层模型和源估计。 | Choose an inverse solver and inspect EEG traces, cortical surfaces, and estimated sources. |

<a id="algorithms"></a>
## 算法与注册表 · Algorithms and registry

[Registry V2](Algorithms/registry/README.md) 为每个算法保留独立的注册文件。发行版使用 MATLAB P-code（`.p`）分发求解器、注册函数和参考模型生成器。算法包括 MNE、sLORETA、eLORETA、LCMV、MCMV、FOCUSS、DeESI、SmoothChampagne 和 uSTAR。

[Registry V2](Algorithms/registry/README.md) gives each algorithm its own registration file. The distribution ships solvers, registration functions, and reference model generators as MATLAB P-code (`.p`). Methods include MNE, sLORETA, eLORETA, LCMV, MCMV, FOCUSS, DeESI, SmoothChampagne, and uSTAR.

**检查安装 · Check your installation**

在仓库根目录运行以下代码，可列出缺少本地求解器的注册项。若显示空表，说明注册表中列出的求解器都能在当前算法目录下找到。

Run this check from the repository root to list registrations whose solvers cannot be found in the local algorithm directory. An empty table means that all registered solvers resolve there.

```matlab
algoDir = fullfile(pwd, 'Algorithms');
addpath(genpath(algoDir), '-begin');
catalog = seal_getAlgorithmCatalog('refresh');
ids = string({catalog.Algorithms.ID})';
solvers = string(arrayfun(@(s) s.Execution.Solver, catalog.Algorithms, ...
    'UniformOutput', false))';
files = arrayfun(@(name) string(which(char(name))), solvers);
missing = ~startsWith(files, [algoDir filesep], 'IgnoreCase', ispc);
disp(table(ids(missing), solvers(missing), 'VariableNames', {'ID','Solver'}))
```

**查看参数 · Inspect parameters**

安装完整后，在无界面脚本中先初始化 SEAL。以下示例列出算法标识并读取 DeESI 的参数定义。部分算法需要额外的皮层几何信息、基矩阵或特征值，详见[扩展算法输入要求](Algorithms/registry/README.md#native-method-inputs)。

With a complete installation, initialize SEAL before calling solvers from a script. This example lists algorithm IDs and retrieves the DeESI specification. Some methods require cortical geometry, a basis matrix, or eigenvalues. See [Native method inputs](Algorithms/registry/README.md#native-method-inputs) for the required fields and source orientations.

```matlab
seal_setupValidatedAlgorithmLibrary();
catalog = seal_getAlgorithmCatalog('refresh');
disp({catalog.Algorithms.ID});
spec = seal_getAlgorithmSpec('DeESI');
disp(spec.Parameters);
```

<a id="simulation"></a>
## 仿真与回放 · Simulation and replay

[Monte Carlo 示例](SEAL_MonteCarlo/README.md) 使用两组 BEM 仿真数据，分别运行 MNE、sLORETA 和 Champagne。程序重新生成数据并求解，比较两次运行的 6 行指标。回放一致时，`check.validation.status` 为 `"verified"`。

The [Monte Carlo example](SEAL_MonteCarlo/README.md) runs MNE, sLORETA, and Champagne on two simulated BEM cases. It regenerates the data, reruns the solvers, and compares all six metric rows. A matching replay returns `"verified"` in `check.validation.status`.

```matlab
seal_setupValidatedAlgorithmLibrary();
[results, check] = example_monte_carlo();
disp(check.validation)
```

[基准模型](Algorithms/benchmarks) 包括边界元模型（BEM）和球模型。[模型目录](sample/data) 包含 4747 顶点模型及 `5/` 下的固定方向模型。发行包不含受试者原始 EEG 记录。

The [benchmark models](Algorithms/benchmarks) include a boundary element model (BEM) and a spherical model. The [model directory](sample/data) contains a 4,747-vertex model and a fixed-orientation model under `5/`. The distribution excludes raw participant EEG recordings.

## 算法执行策略 · Execution policy

GUI、Quick API 和文件夹批处理通过 `ExecutionPolicy` 统一控制试次处理和噪声处理。默认配置为 `canonical`。GUI 会使用界面选定的噪声策略，初始值为 `brainstorm`。

The GUI, Quick API, and folder batch runner use `ExecutionPolicy` to control trial handling and noise processing. All three default to `canonical`. The GUI uses the selected noise strategy, initially `brainstorm`.

| Profile | `TrialMode` | `NoiseStrategy` | 用途 · Purpose |
| --- | --- | --- | --- |
| `canonical` | `independent` | `brainstorm` | 三个入口的默认设置 · Default for all three entry points |
| `legacy_quick` | `independent` | `brainstorm` | 保留旧 Quick 对无效协方差和 `pass_through` 的回退行为 · Retains the original Quick fallbacks for invalid covariance and `pass_through` |
| `legacy_batch` | `concatenate` | `unwhitened` | 沿时间拼接试次，跳过白化 · Concatenates trials in time and skips whitening |

`TrialMode` 支持逐试次求解（`independent`）、沿时间拼接（`concatenate`）或拒绝三维多试次输入（`reject`）。在 GUI 中，逐试次求解时，程序会等当前算法的全部试次求解完成后再逐个保存。求解失败或取消会终止该算法的本次执行，保存错误则按试次记录。

`TrialMode` can solve trials separately (`independent`), join them along the time axis (`concatenate`), or reject three-dimensional input (`reject`). In independent mode, the GUI finishes solving all trials for an algorithm before saving each trial. A solver failure or cancellation stops that algorithm's run. The GUI records save errors per trial.

**噪声策略 · Noise strategies**

`brainstorm` · `precomputed` · `baseline` · `data_cov` · `identity` · `pass_through` · `unwhitened`

估计三维数据的基线协方差时，SEAL 按试次顺序展平数据，只取整段序列开头的 `BaselineSamples` 个样本。协方差缺失或无效时，处理方式取决于所选策略的回退设置。

For baseline covariance estimation on three-dimensional data, SEAL flattens the trials in order and takes the first `BaselineSamples` samples of the entire sequence. The policy's fallback settings govern missing or invalid covariance estimates.

**调用示例 · API examples**

将 `packagePath` 设为输入包路径，便可在 Quick API 中覆盖单项设置。开发者也可以向共享执行入口传入算法标识、上下文和参数。该入口对数据、导联场和传感器空间资源应用一致的变换，再运行求解器并投影输出。

Set `packagePath` to the input package path to override individual Quick API settings. Developers can also pass an algorithm ID, context, and parameters to the shared runner. It applies consistent transformations to the data, leadfield, and sensor-space resources before solving and projecting the output.

```matlab
out = seal_runQuickSourceImaging(packagePath, ...
    'ExecutionPolicy', 'canonical', ...
    'TrialMode', 'independent', ...
    'NoiseStrategy', 'data_cov');
```

```matlab
execution = seal_executeAlgorithmWithPolicy( ...
    algorithmID, context, parameterOverrides, 'canonical');
```

结果元数据包含 `ExecutionPolicy`、`ExecutionPolicyReport` 和 `NoiseWhitening`。`ExecutionSummary` 记录试次模式、数量及白化设置。Quick 的 `AlgorithmInfo` 只保存摘要，省去完整白化矩阵、逆算子及其他大型中间量。

Result metadata includes `ExecutionPolicy`, `ExecutionPolicyReport`, and `NoiseWhitening`. The `ExecutionSummary` records the trial mode, trial count, and whitening settings. Quick results store a compact `AlgorithmInfo` summary that omits the full whitening matrix, inverse operator, and other large intermediate arrays.

<a id="documentation"></a>
## 项目结构与文档 · Repository and documentation

| 目录 · Directory | 中文 | English |
| --- | --- | --- |
| [app](app) · [docImg](docImg) | 图形界面、预处理窗口和图标 | GUI, preprocessing windows, and icons |
| [core](core) · [utilities](utilities) | 节点、元数据、执行策略、批处理和工具函数 | Nodes, metadata, execution policies, batch processing, and utilities |
| [Algorithms](Algorithms) | 注册表、求解器和参考模型 | Registry, solvers, and reference models |
| [DataGeneration](DataGeneration) | 源活动、波形、传感器信号和噪声生成 | Source, waveform, sensor signal, and noise generation |
| [Validation](Validation) | 源成像评价指标 | Source imaging metrics |
| [SEAL_MonteCarlo](SEAL_MonteCarlo) | 仿真计划、算法对比和回放 | Simulation plans, solver comparisons, and replay |
| [sample/data](sample/data) | 皮层及导联场模型 | Cortical surfaces and leadfield models |
| [external](external) | 第三方辅助函数 | Third-party helper functions |
| [test](test) · [tools](tools) | 测试和基准评测工具 | Tests and benchmarking tools |

[项目概览 · Overview](docs/document.md) · [项目结构 · Structure](docs/proj_structure.md) · [数据字典 · Data dictionary](docs/data_dict.md) · [存储结构 · Storage](docs/storage_structure.md) · [需求分析 · Requirements](docs/requirements_analysis.md) · [编码规范 · Coding standards](docs/coding_standards.md)

### 开发与扩展 · Development and extensions

- **节点 · Nodes** — 节点树采用组合模式。新增节点时继承 [BaseNode](core/nodes/BaseNode.m)，实现抽象属性和方法，创建相应的 Info 类，并在父节点中接入子节点管理。

  The node tree uses the composite pattern. Extend [BaseNode](core/nodes/BaseNode.m), implement its abstract properties and methods, create the corresponding Info class, and add child management to the parent node.
- **算法 · Algorithms** — 按 [Registry V2](Algorithms/registry/README.md) 定义独立注册项，并查阅[执行接口](core/functional/algorithm_execution/README.md)了解参数绑定与输出格式。

  Define a separate registration for each solver using [Registry V2](Algorithms/registry/README.md). The [execution interface](core/functional/algorithm_execution/README.md) describes input binding and output formats.
- **预处理 · Preprocessing** — 在 [core/functional](core/functional) 实现处理函数，并在 GUI 中添加相应控件。

  Implement preprocessing functions in [core/functional](core/functional) and expose the corresponding controls in the GUI.

### 测试 · Tests

在仓库根目录运行以下测试，检查独立注册项和 Monte Carlo 功能。部分历史开发测试需要算法源码或本地数据。

Run these tests from the repository root to check independent registrations and Monte Carlo workflows. Some historical development tests require solver source files or local datasets.

```matlab
results = runtests('test/TestIndependentAlgorithmRegistry.m');
assertSuccess(results);
results = runtests('SEAL_MonteCarlo/tests/SealMonteCarloTest.m');
assertSuccess(results);
```

<a id="contributors"></a>
## 贡献者 · Contributors

| 贡献者 · Contributor | 主要贡献 | Contributions |
| --- | --- | --- |
| Zhenchen Huang | 图形界面与部分后端算法开发 | GUI development and backend algorithm implementation |
| Zhao Feng | 源成像算法开发 | Source imaging algorithm development |
| Yihui Wang | 软件架构与程序框架搭建 | Software architecture and framework development |
| OpenAI Codex | AI 辅助代码重构、算法集成、回归测试与实验复现自动化 | AI assistance with refactoring, algorithm integration, regression testing, and reproducible experiment workflows |

## 许可证与致谢 · License and acknowledgments

项目采用 [MIT 许可证](LICENSE)。感谢 [EEGLAB](https://sccn.ucsd.edu/eeglab/)、[Brainstorm](https://neuroimage.usc.edu/brainstorm/) 和 [Newtopoplot](https://www.mathworks.com/matlabcentral/fileexchange/17287-newtopoplot) 的开发者。仓库随附部分 ICA、导联场处理和地形图绘制函数。第三方声明见相应文件及[上游许可目录](docs/algorithm_upgrade/upstream_notices)。

SEAL uses the [MIT License](LICENSE). We thank the developers of EEGLAB, Brainstorm, and Newtopoplot. The repository includes selected functions for ICA, leadfield processing, and topographic plotting. See the individual files and [upstream notices](docs/algorithm_upgrade/upstream_notices) for third-party terms.

## 更新日志 · Changelog

| 日期 · Date | 中文 | English |
| --- | --- | --- |
| 2026-04-21 | 完成工具箱基本功能，修复多项交互问题 | Completed the core toolbox features and fixed usability issues |
| 2026-01-31 | 重构节点系统，建立数据字典，更新项目结构说明 | Refactored the node system, added the data dictionary, and updated the project structure guide |
| 2025-11-01 | 改进界面交互、路径处理和文件覆盖逻辑 | Improved GUI interactions, path handling, and file overwrite behavior |

项目仍在开发中，API 可能调整。SEAL is under active development and its APIs may change.
