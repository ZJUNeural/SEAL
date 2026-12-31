# SEAL 数据生成

在工程根目录执行 `addpath(fullfile(pwd,'DataGeneration'))`，或使用 `seal_setupValidatedAlgorithmLibrary()`。四个生成函数只在这个目录保留正式实现。只添加旧版 `core` 的外部脚本需要补充此路径。请避免递归添加整个仓库和嵌套的旧工程。

## 复现 Simulation 的无噪声投影

```matlab
t = (0:255)/256;
p = struct('waveformtype','erp','samplingRate',256,'amplitude',1e-9, ...
    'decay_model','gaussian','decay',20);
roi = struct('seedvox',1,'extent',100,'waveform_params',p);
opts = struct('sensor_noise_type','none','average_reference',false, ...
    'center_sensor_time',false);
[Y,Yclean,N,S,meta] = seal_generate_sensor_activity(cortex,roi,t,L_fixed,opts);
```

这里的 cortex 包含 Vertices、Faces 和 VertConn，L_fixed 的每列对应一个顶点。extent 默认是平方毫米，decay 是毫米。原 Simulation 依旧先使用固定方向导联场投影，再按用户操作添加背景和传感器白噪声。保存的 s_real 仅包含目标源，界面输入 nA·m 在生成前转换为 A·m。

## 接口差异

- seal_generate_waveform 保留 Gaussian ERP 默认值。Gabor 通过 components.type 指定。custom 使用 waveform 和 amplitude，返回二者的乘积。三个 Simulation 预设也可直接调用。
- seal_generate_source_activity 可以按面积生长，也可以给出 patch_indices 和同序的 spatial_weights。显式权重优先，否则可选 gaussian、flat、linear、exponential。重复顶点不能携带不同的权重。num_orientations 为 3 时按 cortex.Normals 归一化，将每个顶点的活动写到连续 XYZ 行。任意向量时间序列可直接传给传感器接口的 source_activity。
- seal_generate_sensor_noise 支持 white、pink、resting、mixed、real 和 none。white 含跨通道共享分量，区别于 GUI 的独立白噪声。real 在平均参考后需要保留非零通道差异。
- seal_generate_sensor_activity 默认对投影按通道去时间均值、做平均参考，并以 robust_global_rms 为基准添加 10 dB 粉红噪声。可选 global_rms 和 active_rms。metadata.realized_sensor_snr_reference_db 按所选基准计算，realized_sensor_snr_db 按全局功率计算。
- source_snr_db 默认 Inf。若启用，源噪声在投影前缩放。S 包含源噪声，Yclean 包含该噪声的投影，N 仅指传感器噪声，Y = Yclean + N。GUI 的背景信噪比则在投影后计算。
- 显式随机种子只影响单次调用。源信号、传感器噪声、背景噪声分别使用主体种子和偏移 1、2 的种子。未给种子时使用当前随机流。
- 此次合并改变生成器的文件指纹。历史 Monte Carlo 配置请用原快照复现，使用合并版时重新生成实验配置，保留其校验流程。
