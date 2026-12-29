# 双路处理性能优化与复测

硬件：AX7021 V3.0、AN5642 两路 OV5640；Vivado/Vitis 2023.1。BIT、模型参数、两路 1280×720 输入、160×120 模型输入和双路推理次数保持一致。

## 已测结果（2026-12-10）

| 指标 | 计时基线 | 优化版 |
|---|---:|---:|
| 完整双路处理循环 | 6.00 次/秒 | 7.35 次/秒 |
| 两路 PS 预处理合计 | 49.01 ms | 34.19 ms |
| 两次 HLS 调用合计 | 81.83 ms | 81.83 ms |
| 预览合成及显示切换 | 18.38 ms | 16.63 ms |
| 单循环平均时间 | 166.30 ms | 135.66 ms |

上述为两次现场采集中的 PERF 窗口平均值，完整循环速率提高约 **22.6%**，预处理耗时降低约 **30.2%**。等待新相机帧的时间也随循环相位改变，因此提速不等于各计算阶段差值简单相加。场景、检测目标数及日志开销会影响结果；这些数据不代表多人场景最差性能，也不是 HDMI 或浏览器预览刷新率。

原始日志与结果在 `evidence/`。优化版测量开始前残留的两条基线串口记录已从统计样本中排除，原始 UART 日志未删改。当前测量脚本只统计新启动标志之后且 mode 匹配的 PERF 行。

整理后的正式版再次下载复测得到约 **7.33 次/秒**（13 个 PERF 窗口），日志见 [正式版日志](evidence/optimized_final_uart.log)，二进制 SHA256 见对应 JSON。两次优化版结果约为 7.3–7.4 次/秒。

## 改动与正确性

1. 固定 720p 输入采用连续行扫描的 8×6 块均值，将逐单元边界计算和除法移出像素访问循环；保留每个像素相同的 BGR→BT.601 灰度、求和与四舍五入规则。非 1280×720 输入仍走原通用路径。
2. 300 个网格的 objectness sigmoid 每次推理计算一次，在 NMS 多轮选择中复用。阈值、框解码和 NMS 规则保持一致。
3. 显示缓存仅刷新增改的中部 360 行；上下黑边在初始化时已清零并刷入内存。相机帧缓存失效操作仍保留。
4. 使用 Cortex-A9 全局计时器打印 PERF，区分帧等待、合成、预处理、HLS 调用、解码与完整循环。

板端运行了 48 组输入和两种 stride，比较 921,600 个输出像素，结果零差异；对应原始输出见 `evidence/equivalence_uart.log`。测试参考见 `test_preprocess.c`。该测试证明预处理数值一致，不替代人脸精度、跟踪和测距的现场回归。

## 构建与复测

在工程根目录运行，编译器默认位于 `D:\Xilinx\Vitis\2023.1`，需要已有 BSP：

```powershell
powershell -ExecutionPolicy Bypass -File .\performance\build_variant.ps1 -Mode baseline
powershell -ExecutionPolicy Bypass -File .\performance\build_variant.ps1 -Mode optimized
```

两个输出分别位于 `Vitis/tmp/performance/baseline/` 和 `optimized/`。编译不自动替换下载 ELF。
选择要测的输出，复制为 `Vitis/manual_build/an5642_single.elf`，关闭占用 UART 的程序，再运行：

```powershell
D:\Python\python.exe .\performance\measure_board.py --mode optimized --seconds 55
```

此脚本会重新下载并启动板卡，默认 COM3、115200；新测量记录保存在 `Vitis/tmp/performance/`。基线测量使用 `--mode baseline`，必须与所复制 ELF 对应。默认正式 Makefile 启用优化；如用 make 切换 FAST_PATH，应先清理对象后完整重建，避免复用旧对象。

## 本机备份与回退

以下回退脚本仅适用于保留本机快照的开发环境，仓库不含备份。其他用户可在独立目录检出 9769eae 获取优化前的工程。原始备份位于工作区 `backups/before_speed_web_20261210_172159/snapshot.zip`，含原源码、BIT、XSA、ELF 和校验清单。`performance/restore_previous_version.ps1` 可从该备份恢复本轮涉及的 PS 源码、Makefile 和原 ELF，不修改网页或 Windows 组件；恢复后重新运行下载入口才会改变板上程序。

HDMI 彩条排查中，备份原版也曾显示彩条；重新插接 HDMI 与采集卡 USB 后用户确认实景恢复。下载成功、摄像头 ID 正确、VDMA 运行和 HDMI 实景应分别检查。
