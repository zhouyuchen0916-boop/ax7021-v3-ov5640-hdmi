param([ValidateSet('baseline','optimized')][string]$Mode='optimized')
$ErrorActionPreference='Stop'
$project=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$src=Join-Path $project 'Vitis\auto_create_vitis\src\an5642_single'
$bsp=Join-Path $project 'Vitis\design_1_wrapper\ps7_cortexa9_0\standalone_domain\bsp\ps7_cortexa9_0'
$compiler='D:\Xilinx\Vitis\2023.1\gnu\aarch32\nt\gcc-arm-none-eabi\bin\arm-none-eabi-gcc.exe'
$dest=Join-Path $project ('Vitis\tmp\performance\'+$Mode)
New-Item -ItemType Directory -Path $dest -Force | Out-Null
$elf=Join-Path $dest 'an5642_single.elf'
$fast=if($Mode -eq 'optimized'){'1'}else{'0'}
$flags=@('-O2','-g','-Wall','-Wextra','-ffunction-sections','-fdata-sections','-mcpu=cortex-a9','-mfpu=vfpv3','-mfloat-abi=hard',"-DAX7021_FAST_PATH=$fast",'-I'+(Join-Path $bsp 'include'),'-I'+$src,'-I'+(Join-Path $src 'display_ctrl'),'-I'+(Join-Path $src 'dynclk'),'-I'+(Join-Path $src 'i2c'))
$sources=@('display_demo.c','stereo_runtime.c','tiny_face_runtime.c','display_ctrl\display_ctrl.c','dynclk\dynclk.c','i2c\PS_i2c.c','ov5640.c','vdma.c') | ForEach-Object {Join-Path $src $_}
$link=@('-Wl,-T,'+(Join-Path $project 'Vitis\manual_build\lscript.ld'),'-Wl,--gc-sections','-L'+(Join-Path $bsp 'lib'),'-Wl,--start-group','-lxil','-lgcc','-lc','-lm','-Wl,--end-group','-o',$elf)
& $compiler @flags @sources @link
if($LASTEXITCODE -ne 0 -or -not(Test-Path -LiteralPath $elf)){throw "Build failed: $Mode"}
Get-Item -LiteralPath $elf | Select-Object FullName,Length
