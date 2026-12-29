param([switch]$WithOptional, [switch]$NonInteractive, [switch]$CheckOnly, [string]$Rscript='')
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'environment.ps1')
$settingsFile=Join-Path $root 'app/results/toolbox/settings.json'
$bootstrap=Join-Path $root 'app/tools/bootstrap.R'
$env:LC_ALL='English_United States.utf8'
Remove-Item Env:R_HOME -ErrorAction SilentlyContinue

try {
  $settings=if(Test-Path -LiteralPath $settingsFile){Get-Content -LiteralPath $settingsFile -Raw -Encoding UTF8 | ConvertFrom-Json}else{[pscustomobject]@{}}
  if(-not $Rscript -and $settings.rscript -and (Test-Path -LiteralPath $settings.rscript -PathType Leaf)){
    $Rscript=$settings.rscript
  }
  if(-not $Rscript){
    $rows=@(Find-BiometaR $root)
    if(-not $rows.Count -and -not ($CheckOnly -or $NonInteractive)){
      Add-Type -AssemblyName System.Windows.Forms
      Install-BiometaR $root
      $rows=@(Find-BiometaR $root)
    }
    if($CheckOnly -or $NonInteractive){
      if(-not $rows.Count){throw 'R was not found. Run Setup.cmd interactively or supply -Rscript.'}
      $Rscript=$rows[0].path
    }else{
      Add-Type -AssemblyName System.Windows.Forms
      $Rscript=Select-BiometaR $root $rows
    }
  }
  if(-not $Rscript){throw 'No R selected.'}
  $Rscript=(Resolve-Path -LiteralPath $Rscript).ProviderPath
  if((Split-Path -Leaf $Rscript) -ine 'Rscript.exe'){throw 'Select Rscript.exe.'}
  $probe=Invoke-BiometaR $Rscript '--vanilla -e "cat(as.character(getRversion()), .libPaths()[1L], file.access(.libPaths()[1L], 2L), sep=''|'')"'
  if($probe.code -ne 0){throw $probe.stderr}
  $version,$defaultLibrary,$access=$probe.stdout.Trim().Split('|')
  Write-Host "R $version - $Rscript"
  $library=$defaultLibrary
  if($settings.library_r -eq $version -and $settings.package_library -and (Test-Path -LiteralPath $settings.package_library -PathType Container)){
    $library=$settings.package_library
  }elseif($access -ne '0'){
    $library=Join-Path $root "app/results/toolbox/libraries/R-$version"
  }
  Write-Host "Package library: $library"
  try{$pythonRows=& (Join-Path $root 'app/tools/find-runtimes.ps1') -Kind Python -Configured ([string]$settings.python) | ConvertFrom-Json}catch{Write-Warning "Python discovery failed: $_";$pythonRows=@()}
  $python=if(@($pythonRows).Count -and $pythonRows){@($pythonRows)[0].path}else{''}
  Write-Host "Python (optional): $python"
  if(Test-Path -LiteralPath $library -PathType Container){$env:R_LIBS_USER=$library}
  if($CheckOnly){
    & $Rscript --vanilla $bootstrap --check
    exit $LASTEXITCODE
  }
  New-Item -ItemType Directory -Path $library -Force | Out-Null
  $env:R_LIBS_USER=$library
  $settings | Add-Member -NotePropertyName rscript -NotePropertyValue $Rscript -Force
  $settings | Add-Member -NotePropertyName package_library -NotePropertyValue $library -Force
  $settings | Add-Member -NotePropertyName library_r -NotePropertyValue $version -Force
  if(-not $settings.python -and $python){$settings | Add-Member -NotePropertyName python -NotePropertyValue $python -Force}
  New-Item -ItemType Directory -Path (Split-Path -Parent $settingsFile) -Force | Out-Null
  [IO.File]::WriteAllText($settingsFile, ($settings | ConvertTo-Json -Depth 30), [Text.UTF8Encoding]::new($false))

  & $Rscript --vanilla $bootstrap --check
  $checkCode=$LASTEXITCODE
  if($checkCode -notin @(0,2)){throw "Dependency check failed ($checkCode)."}
  if(-not ($WithOptional -or $NonInteractive)){
    $WithOptional=(Read-Host 'Install optional advanced single-cell packages? [y/N]') -match '^(y|yes)$'
  }
  if($checkCode -eq 2 -or $WithOptional){
    $installArgs=@('--vanilla',$bootstrap,'--install')
    if($WithOptional){$installArgs+='--with-optional'}
    & $Rscript @installArgs
    if($LASTEXITCODE -ne 0){throw "Required package installation failed ($LASTEXITCODE)."}
  }
  $shell=New-Object -ComObject WScript.Shell
  $link=$shell.CreateShortcut((Join-Path $root 'biometa.lnk'))
  $link.TargetPath=Join-Path $env:WINDIR 'System32/wscript.exe'
  $link.Arguments='"'+(Join-Path $PSScriptRoot 'start.vbs')+'"'
  $link.WorkingDirectory=$root
  $link.IconLocation=(Join-Path $PSScriptRoot 'biometa.ico')+',0'
  $link.Save()
  Write-Host 'Setup complete. Open biometa.lnk now to start the workstation.'
  exit 0
}catch{
  Write-Error $_ -ErrorAction Continue
  exit 1
}
