# 批量化处理模板设计
- Template    
    - trial1
    - trial2
    - trial3
        - EEGData
            - Preprocessed Data
            - ResultData
        - CortexData
        - Lead-Field Matrix
    - ...


# RunBatch功能

1. Import Template(choose a folder)
2. create a Node(type: Batch)
   1. RunBatch
   2. open the files' address
   3. delete
3. auto pop up Preprocess.m
4. auto pop up SelectAlgorithm.m
   1. set up parameter
      1. (optional)save the parameter as a struct
5. Run 
6. Export the results as a folder
7. create a childNode of BatchNode(type result)
   1. visualize
   2. open the files' address
   3. delete

## 文件夹批处理的执行策略

`seal_runFolderBasedBatch` 默认使用 `canonical` profile：三维数据按试次独立执行（`TrialMode='independent'`），并使用 `NoiseStrategy='brainstorm'` 将数据与 leadfield 变换到同一白化传感器坐标系。若未在函数调用中显式指定策略，单个 task 中的 `ExecutionPolicy` 可以覆盖该默认值；显式传入的文件夹级策略优先于 task 设置。

若需要复现旧版批处理的未白化、跨试次拼接及二维持久化行为，显式指定 `legacy_batch`：

```matlab
report = seal_runFolderBasedBatch( ...
    app, parentFolder, taskRecipe, ...
    'ExecutionPolicy', 'legacy_batch');
```

另外两个内置 profile 为 `canonical`（当前统一默认）和 `legacy_quick`（旧版 Quick 默认路径及常用回退的兼容配置）。自定义策略可用标量 struct 覆盖 `TrialMode` 或 `NoiseStrategy`，例如：

```matlab
policy = struct( ...
    'Profile', 'canonical', ...
    'TrialMode', 'independent', ...
    'NoiseStrategy', 'data_cov');
report = seal_runFolderBasedBatch( ...
    app, parentFolder, taskRecipe, ...
    'ExecutionPolicy', policy);
```

每个已保存结果的元数据记录 `ExecutionPolicy`、`ExecutionPolicyReport`、`NoiseWhitening`、`TrialMode` 和 `TrialCount`，用于追踪实际采用的 profile、回退规则、白化来源及试次语义。数值白化矩阵不写入该 provenance。


- Export folder template 
  - trial1
  - trial2
  - trial3
    - ResultData


