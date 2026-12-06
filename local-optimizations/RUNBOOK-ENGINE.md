# 引擎自建与部署 Runbook

## 一、目录与产物

| 路径 | 内容 |
|---|---|
| `E:\Strata\src\Strata-rdna3-main` | 源码（git 仓库，基线 3921ccc，4,933 文件） |
| `E:\Strata\build-verify` | 原版 0.1.49.1（验证工具链） |
| `E:\Strata\build-kt` | 带内核计时（`STRATA_KSTAGE=1`） |
| `E:\Strata\build-tab2` | **生产用**：`STRATA_MMQ_TAB=ON` + `STRATA_ORCA_Q4KS_MMQ=ON` |
| `E:\Strata\fork-1010-fuse\strata.exe` | 当前生产二进制（41.4 MB，2026-12-05） |
| `E:\Strata\fork-1010-fuse\strata-0.1.49.1-orca.exe` | 版本化副本 |
| `E:\Strata\fork-1010-fuse\strata-before-orca.exe` | 上一个生产版（可回滚） |

## 二、构建（约 12 分钟）

```powershell
cmd /c E:\DSH\eval\build-tab2.cmd      # 生产配置
# 或 build-kt.cmd（带 STRATA_KSTAGE 计时）
```

关键 CMake 选项（已验证可编译）：

```
-DGPU_TARGETS=gfx1100
-DSTRATA_ENABLE_HIP=ON -DSTRATA_ENABLE_CUDA=OFF
-DCMAKE_CXX_COMPILER=<._rocm-1010 clang++>  -DCMAKE_HIP_COMPILER=<同>
-DCMAKE_PREFIX_PATH=E:/Strata/src/.rocm-1010/Lib/site-packages/_rocm_sdk_devel
-DCMAKE_CXX_FLAGS="-Wno-invalid-specialization -DSTRATA_NO_HSA=1 -DSTRATA_HIP_NAME_SHIM=1"
-DCMAKE_HIP_FLAGS="--rocm-path=<sdk> --rocm-device-lib-path=<sdk>/lib/llvm/amdgcn/bitcode -Wno-invalid-specialization"
-DSTRATA_ROCWMMA_INCLUDE_DIR=E:/Strata/src/rocWMMA-1ab208f.../library/include
-DSTRATA_MMQ_TAB=ON        # pointer-table MMQ（HIP 已可编译）
-DSTRATA_ORCA_Q4KS_MMQ=ON   # ★ Q5_0 走 MMQ（本机 prefill +12.9% 的来源）
```

**坑**：链接 `permission denied` = 有 strata 进程占用 exe，先停引擎再编。

## 三、部署（顺序不能错）

```powershell
# 1. 停引擎
Get-Process strata,strata-vision | Stop-Process -Force
Get-CimInstance Win32_Process -Filter "Name='python.exe'" |
  Where-Object { $_.CommandLine -match 'server\.py' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
Start-Sleep 12
# 2. 换 exe（必须先停，否则 permission denied）
Copy-Item E:\Strata\build-tab2\strata.exe E:\Strata\fork-1010-fuse\strata.exe -Force
# 3. 启动
$env:HIP_VISIBLE_DEVICES='1'; $env:STRATA_PROMPT_COMPRESS='0.9'
Start-Process E:\Strata\data\terminal\current\python\python.exe `
  -ArgumentList 'E:\Strata\src\Strata-rdna3-main\serve\server.py','--engine','strata','--config','E:\Strata\fork-8090.json','--port','8090' `
  -WorkingDirectory 'E:\Strata\src\Strata-rdna3-main'
# 4. 验证
Invoke-RestMethod http://127.0.0.1:8090/health
```

## 四、验证清单（每次改动必跑）

| 项 | 命令 | 通过标准 |
|---|---|---|
| 服务 | `GET /health` | loaded=true, images=true |
| 短上下文 | `req-v31t.json` | ≥ 88 t/s |
| 300K prefill | `lc-300k-c.json`（8098，压缩关） | ≥ 2,300 t/s |
| 质量 | `q-0-math.json`（17×23+91） | 答案 482 |
| 计时分解 | `STRATA_PREFILL_TIMING=1` | 与基线对比无退化 |

## 五、回滚

```powershell
Copy-Item E:\Strata\fork-1010-fuse\strata-before-orca.exe E:\Strata\fork-1010-fuse\strata.exe -Force
# 再按第三节重启
```

## 六、当前实测基线（2026-12-05）

| 指标 | 值 |
|---|---|
| 短上下文 decode | 90–102 t/s |
| 300K decode | ≈75 t/s |
| 430K decode | ≈74.6 t/s |
| 300K prefill | **2,385 t/s**（开 Q5_0 MMQ 前 2,113） |
| 300K GPU 时间线 | 126.4 s（前 143.5） |
| 专家命中率 | 84–86% |
| 配置 | kv-resident 20480 / reserve 2048 / kv int8 / ple-io mmap / 压缩 90% |

## 七、已知无效（别重复踩）

| 尝试 | 结果 |
|---|---|
| CPU 内核（AVX-512 VNNI 手写） | DRAM 435 MB 时 0% 提升（带宽受限） |
| 25 组 env 开关扫描 | 最好 +2.7%，多数噪声 |
| `STRATA_ADAPT_OVERLAP=1` | 组合下 −20% |
| 新 expert profile（真实流量采样） | 命中率无变化 |
| `--no-pool` 逐内核计时 | 引擎拒绝（verify 需要专家层） |
| llama.cpp 更新 | 会破坏 tab 指纹，且与瓶颈无关 |
