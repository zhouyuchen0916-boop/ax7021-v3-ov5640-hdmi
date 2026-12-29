# 每次上电后的一键下载与启动

适用：AX7021 V3.0、AN5642 双 OV5640、Zynq-7020 裸机工程、Windows Vitis 2023.1。

每次给板卡上电后，在电脑运行一次脚本，即完成现有 PL 比特流、PS/DDR 初始化和 Cortex-A9 应用程序下载并启动。它不重新综合、不训练、不写 QSPI/SD，不会使程序断电后自行保留。

## 使用

1. 连接板卡电源、JTAG USB 数据线和摄像头，保持可进行 JTAG 调试的启动配置。
2. UART 用于看日志，115200 8N1；HDMI 接采集卡和电脑 OBS，或接显示器。建议先打开串口工具，再执行下载以看到启动日志。
3. 在项目根目录运行 `download_all.bat`；或在资源管理器双击它。无需打开 Vivado 和 Vitis 图形界面。成功标志为 `DOWNLOAD_AND_START_OK`。下载成功后自动在后台运行 `start_viewer.bat` 并打开本地网页；关闭下载窗口不影响网页服务。若服务已运行则复用，不重复占用端口。
4. 确认两路相机 ID、帧号更新、HDMI 双路画面、检测框和距离。脚本下载成功只证明下载启动命令成功，不等于硬件功能测试已经通过。
5. 断电后下次上电，重复运行同一个脚本。无需每次分别打开 Vivado 下 BIT、再打开 Vitis 下 ELF。按键继续后关闭脚本窗口不停止板上的程序。

也可以在 PowerShell 中使用完整路径，请按实际克隆位置调整。
```powershell
& 'D:\fpga\ax7021\download_all.bat'
```

只检查工具/文件和 BIT-XSA 一致性，不访问板卡：
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Vitis\download_all.ps1 -CheckOnly
```

工具装在其他位置时：
```powershell
.\download_all.bat -XsctPath 'E:\Xilinx\Vitis\2023.1\bin\xsct.bat'
```

只下载板卡程序、不打开网页：`download_all.bat -NoViewer`。`-CheckOnly` 及下载失败时均不启动网页。自动化测量也可设置环境变量 `AX7021_NO_VIEWER=1`。
网页初次使用仍需允许浏览器访问视频设备并点击“开始预览”；与 OBS 同时使用时，先在 OBS 启动虚拟摄像机，网页选择 `OBS Virtual Camera`。视频不会自动上传。
后台网页启动日志在 `Vitis/tmp/viewer/`；若网页未打开，可手动运行 `start_viewer.bat` 查看错误。

## 输入和处理

- `Vivado/design_1_wrapper.bit`：双路采集、TinyFace HLS 和 HDMI 等 PL 逻辑。
- `Vitis/manual_build/an5642_single.elf`：当前 PS 裸机程序。
- `Vitis/design_1_wrapper/hw/ps7_init.tcl`：初始化 PS 时钟和 DDR。新克隆的工程缺少该文件时，PowerShell 自动从 XSA 提取到 Vitis/tmp/one_click/。
- `Vitis/download_all.tcl`：连接 → 唯一 Cortex-A9 核0 → 系统复位 → BIT → PS 初始化 → ELF → 运行。

脚本打印输入 SHA256，并在 XSA 含唯一 BIT 时检查两者一致；不把该检查误认为完整 ELF/BSP 兼容性证明。使用已指向本工程的短盘符，或选择空闲盘符；不覆盖指向其他工程的映射。只清理由本次创建且仍指向本工程的映射。日志位于 `Vitis/tmp/one_click/`，不会被提交到 Git。

## 失败处理与验证边界

- 缺文件：先恢复/构建对应 BIT、ELF、ps7_init；旧的 `Bootimage/BOOT.BIN` 不是本入口的输入。
- JTAG 无目标：检查电源、JTAG 接口、USB 数据线、驱动和启动模式；UART 设备存在不能证明 JTAG 可用。
- 多块板卡：目标选择必须唯一，出现歧义会报错；不要依赖枚举顺序自动选板。
- `BIT differs ... XSA`：硬件输出不匹配，先重新导出匹配文件。
- 下载成功而无图：保留下载日志和 UART 输出，再排查相机/VDMA/HDMI；不要把下载成功当作画面验证通过。

实现依据：本项目已使用的 run_jtag.tcl 顺序，以及 AMD Vitis 2023.1 XSCT `targets`、下载和运行接口：
https://docs.amd.com/r/2023.1-English/ug1400-vitis-embedded/Using-JTAG-UART

新增入口交付前检查文件和脚本流程；物理断电上电后的完整验证必须接好实板后执行，不能由离线检查替代。
