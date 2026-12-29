param([string]$Snapshot)
$ErrorActionPreference='Stop'
$project=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')).TrimEnd('\')
if(-not $Snapshot){$Snapshot=Join-Path $project '..\..\backups\before_speed_web_20261210_172159\snapshot.zip'}
$Snapshot=[IO.Path]::GetFullPath($Snapshot)
Add-Type -AssemblyName System.IO.Compression.FileSystem
$files=@('Vitis/auto_create_vitis/src/an5642_single/display_demo.c','Vitis/auto_create_vitis/src/an5642_single/tiny_face_runtime.c','Vitis/auto_create_vitis/src/an5642_single/tiny_face_runtime.h','Vitis/manual_build/Makefile','Vitis/manual_build/an5642_single.elf')
$zip=[IO.Compression.ZipFile]::OpenRead($Snapshot)
try{
 # Validate every entry before restoring any file.
 foreach($relative in $files){if(-not $zip.GetEntry('project/'+$relative)){throw "Snapshot entry missing: $relative"}}
 foreach($relative in $files){
  $target=[IO.Path]::GetFullPath((Join-Path $project $relative))
  if(-not $target.StartsWith($project+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Target escaped project'}
  $entry=$zip.GetEntry('project/'+$relative);$inputStream=$entry.Open()
  try{$outputStream=[IO.File]::Create($target);try{$inputStream.CopyTo($outputStream)}finally{$outputStream.Dispose()}}finally{$inputStream.Dispose()}
  Write-Host "RESTORED=$relative"
 }
}finally{$zip.Dispose()}
Write-Host 'Original PS files restored. Run download_all.bat to apply them to the board.'
