param([string]$Rscript='', [ValidateRange(1024,65515)][int]$Port=7878, [switch]$NoBrowser, [int]$TestSeconds=0)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$root=Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'environment.ps1')
$settingsFile=Join-Path $root 'app/results/toolbox/settings.json'
$runtimeFile=Join-Path $root 'app/results/toolbox/launcher-runtime.json'
$key=[BitConverter]::ToString([Security.Cryptography.MD5]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($root.ToLowerInvariant()))).Replace('-','')
$new=$false;$mutex=New-Object Threading.Mutex($true,"Local\biometa-$key",[ref]$new)
if(-not $new){if(-not $NoBrowser -and (Test-Path $runtimeFile)){$old=Get-Content $runtimeFile -Raw | ConvertFrom-Json;Start-Process $old.url};$mutex.Dispose();exit}
$script:server=$null;$script:notify=$null;$script:opened=$false;$script:closing=$false;$script:exitRequest=$null
function Save-OwnedServer {
  if(-not $script:server -or $script:server.HasExited){return}
  if(-not $script:exitRequest){return}
  $ack=$script:exitRequest+'.ack'
  Remove-Item -LiteralPath $ack -Force -ErrorAction SilentlyContinue
  [IO.File]::WriteAllText($script:exitRequest,'shutdown')
  $deadline=(Get-Date).AddSeconds(20)
  while(-not (Test-Path -LiteralPath $ack) -and (Get-Date) -lt $deadline -and -not $script:server.HasExited){
    Start-Sleep -Milliseconds 100
  }
  if(-not (Test-Path -LiteralPath $ack)){throw '工作站未确认保存，请稍后重试退出。'}
  $response=[IO.File]::ReadAllText($ack)
  Remove-Item -LiteralPath $ack -Force
  if($response.Trim() -ne 'OK'){throw $response}
  [void]$script:server.WaitForExit(5000)
}
function Test-OwnedProcess($Process, [string]$ProjectRoot, [int]$TrayPid) {
  if($Process.ProcessId -eq $TrayPid){return $false}
  $prefix=$ProjectRoot.TrimEnd('\')+'\'
  $slashPrefix=$prefix.Replace('\','/')
  if($Process.ExecutablePath -and $Process.ExecutablePath.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)){return $true}
  if($Process.Name -in @('powershell.exe','pwsh.exe') -and $Process.CommandLine){
    $normalized=$Process.CommandLine.Replace('/','\')
    foreach($scriptName in @('pick-local.ps1','find-runtimes.ps1')){
      if($normalized.IndexOf(($prefix+'app\tools\'+$scriptName),[StringComparison]::OrdinalIgnoreCase) -ge 0){return $true}
    }
  }
  return ($Process.Name -in @('Rscript.exe','R.exe','Rterm.exe','biometa-core.exe','python.exe','pythonw.exe') -and $Process.CommandLine -and
    ($Process.CommandLine.IndexOf($prefix,[StringComparison]::OrdinalIgnoreCase) -ge 0 -or
     $Process.CommandLine.IndexOf($slashPrefix,[StringComparison]::OrdinalIgnoreCase) -ge 0))
}
function Stop-OwnedServer {
  if($script:server -and -not $script:server.HasExited){
    try{ & taskkill.exe /PID $script:server.Id /T /F 2>$null | Out-Null }catch{}
    if(-not $script:server.HasExited){$script:server.Kill();[void]$script:server.WaitForExit(5000)}
  }
  if($script:server){
    try{$processes=Get-CimInstance Win32_Process -ErrorAction Stop}
    catch{
      try{$processes=Get-WmiObject Win32_Process -ErrorAction Stop}
      catch{
        # Process path remains available for project-local executables if WMI is unavailable.
        $processes=Get-Process -ErrorAction SilentlyContinue | ForEach-Object {
          [pscustomobject]@{ProcessId=$_.Id;ExecutablePath=$_.Path;Name=$_.ProcessName+'.exe';CommandLine=''}
        }
        Write-Warning '无法查询进程命令行，已按进程路径清理可识别的关联程序。'
      }
    }
    foreach($worker in @($processes | Where-Object {Test-OwnedProcess $_ $root $PID})){
      Stop-Process -Id $worker.ProcessId -Force -ErrorAction SilentlyContinue
    }
  }
  if($script:exitRequest){
    Remove-Item -LiteralPath $script:exitRequest,($script:exitRequest+'.ack') -Force -ErrorAction SilentlyContinue
  }
}
function Confirm-Stop {
  $jobs=Join-Path $root 'app/results/toolbox/jobs'
  $active=@(Get-ChildItem -LiteralPath $jobs -Filter status.json -Recurse -ErrorAction SilentlyContinue | Where-Object {
    try{(Get-Content $_.FullName -Raw | ConvertFrom-Json).status -in @('queued','running')}catch{$false}
  })
  if($active.Count){return [Windows.Forms.MessageBox]::Show('Analysis is running. This will stop the tasks. Continue?','biometa','YesNo','Warning') -eq 'Yes'}
  return $true
}
function Start-OwnedServer {
  Stop-OwnedServer
  $chosen=0
  for($candidate=$Port;$candidate -lt $Port+20;$candidate++){
    $listener=$null
    try{$listener=New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback,$candidate);$listener.Start();$chosen=$candidate;break}catch{}finally{if($listener){$listener.Stop()}}
  }
  if(-not $chosen){throw 'No free local port.'}
  $script:url="http://127.0.0.1:$chosen";$script:opened=$false;$script:started=Get-Date
  $logs=Join-Path $root 'logs';New-Item -ItemType Directory -Path $logs -Force | Out-Null
  $stamp=Get-Date -Format 'yyyyMMdd-HHmmss-fff';$stdout=Join-Path $logs "service-$stamp.log";$stderr=Join-Path $logs "service-$stamp.err.log"
  $env:LC_ALL='English_United States.utf8'
  $script:exitRequest=Join-Path (Split-Path $runtimeFile -Parent) ('exit-'+[Guid]::NewGuid().ToString('N')+'.request')
  $env:BIOMETA_EXIT_REQUEST=$script:exitRequest
  Remove-Item Env:R_HOME -ErrorAction SilentlyContinue
  $app=Join-Path $root 'app';$entry=Join-Path $app 'start.R';$startup=Join-Path $logs "startup-$stamp.log"
  $arguments=@('--vanilla',('"'+$entry+'"'),('"'+$app+'"'),[string]$chosen,'FALSE',('"'+$startup+'"'))
  $script:server=Start-Process -FilePath $Rscript -ArgumentList $arguments -WorkingDirectory $root -WindowStyle Hidden -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
  [IO.File]::WriteAllText($runtimeFile, (@{pid=$script:server.Id;launcher_pid=$PID;url=$script:url;root=$root} | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
}
function Read-TrayJson([string]$Path) {
  try { [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8) | ConvertFrom-Json -ErrorAction Stop } catch { $null }
}
function Update-TrayLanguage {
  $language=(Read-TrayJson $settingsFile).language
  $script:trayLabels=switch($language){
    'en' {@{index=2;open='Open';refresh='Refresh';updates='Check for updates';issue='Report an issue';exit='Exit';queued='Queued';running='Running';empty='No analysis tasks'}}
    'fr' {@{index=3;open='Ouvrir';refresh='Actualiser';updates='Rechercher des mises à jour';issue='Signaler un problème';exit='Quitter';queued='En attente';running='En cours';empty='Aucune tâche d''analyse'}}
    'zh-TW' {@{index=1;open='開啟';refresh='重新整理';updates='檢查更新';issue='回報問題';exit='結束';queued='排隊中';running='執行中';empty='尚無分析任務'}}
    default {@{index=0;open='打开';refresh='刷新';updates='检查更新';issue='报告问题';exit='退出';queued='排队中';running='运行中';empty='暂无分析任务'}}
  }
  $script:openItem.Text=$script:trayLabels.open
  $script:refreshItem.Text=$script:trayLabels.refresh
  $script:updatesItem.Text=$script:trayLabels.updates
  $script:issueItem.Text=$script:trayLabels.issue
  $script:exitItem.Text=$script:trayLabels.exit
}
function Get-TrayJobs([string]$Directory) {
  $culture=[Globalization.CultureInfo]::InvariantCulture
  $jobs=foreach($job in (Get-ChildItem -LiteralPath $Directory -Directory -ErrorAction SilentlyContinue)) {
    $status=Read-TrayJson (Join-Path $job.FullName 'status.json')
    if($status.status -notin @('queued','running','completed')) {continue}
    $date=[datetime]::MinValue
    if(-not [datetime]::TryParse([string]$status.updated, $culture, 'AssumeLocal', [ref]$date) -and
        $job.Name -match '^\d{8}-\d{6}(?=-|$)') {
      [void][datetime]::TryParseExact($Matches[0], 'yyyyMMdd-HHmmss', $culture, 'None', [ref]$date)
    }
    [pscustomobject]@{ Id=$job.Name; Status=$status.status; Date=$date; Directory=$job.FullName }
  }
  $sorted=$jobs | Sort-Object -Property Date, Id -Descending
  $sorted | Where-Object { $_.Status -in @('queued','running') }
  $sorted | Where-Object { $_.Status -eq 'completed' } | Select-Object -First 3
}
function Update-TrayJobs($Menu) {
  foreach($item in $script:dynamicItems) {
    $Menu.Items.Remove($item)
    $item.Dispose()
  }
  $script:dynamicItems.Clear()
  $position=$Menu.Items.IndexOf($script:exitSeparator)
  $jobs=@(Get-TrayJobs (Join-Path $root 'app/results/toolbox/jobs'))
  if(-not $jobs.Count) {
    $item=New-Object Windows.Forms.ToolStripMenuItem($script:trayLabels.empty)
    $item.Enabled=$false
    $Menu.Items.Insert($position, $item)
    $script:dynamicItems.Add($item)
    return
  }

  # Localized names follow the order of the language indices in Update-TrayLanguage.
  $toolNames=@{
    bulk=@('Bulk RNA-seq 自动化分析','Bulk RNA-seq 自動化分析','Bulk RNA-seq workflow','Analyse Bulk RNA-seq')
    sc_workflow=@('单细胞转录组','單細胞轉錄組','Single-cell RNA-seq workflow','Analyse RNA-seq unicellulaire')
    pca='PCA'
    pls='PLS'
    oplsda='OPLS-DA'
    deg=@('差异表达分析','差異表達分析','Differential expression','Expression différentielle')
    volcano=@('火山图','火山圖','Volcano plot','Diagramme volcan')
    heatmap=@('基因表达热图','基因表達熱圖','Gene expression heatmap','Carte de chaleur d''expression')
    custom_heatmap=@('目标基因表达热图','目標基因表達熱圖','Target gene heatmap','Carte de chaleur des gènes cibles')
    manual_heatmap=@('通路注释热图','通路註解熱圖','Pathway-annotated heatmap','Carte de chaleur annotée par voie')
    go=@('GO 富集分析','GO 富集分析','GO enrichment','Enrichissement GO')
    kegg=@('KEGG 富集分析','KEGG 富集分析','KEGG enrichment','Enrichissement KEGG')
    gsea=@('GSEA 富集分析','GSEA 富集分析','GSEA enrichment','Enrichissement GSEA')
    gsva=@('GSVA 通路评分','GSVA 路徑評分','GSVA pathway scoring','Scores de voies GSVA')
    immune=@('免疫浸润评分','免疫浸潤評分','Immune infiltration scoring','Scores d''infiltration immunitaire')
    network=@('蛋白质相互作用网络','蛋白質交互作用網路','Protein interaction network','Réseau d''interactions protéiques')
    wgcna=@('WGCNA 共表达网络','WGCNA 共表達網路','WGCNA co-expression network','Réseau de coexpression WGCNA')
    matrix_pca=@('数值矩阵 PCA','數值矩陣 PCA','Matrix PCA','ACP de matrice')
    matrix_heatmap=@('数值矩阵热图','數值矩陣熱圖','Matrix heatmap','Carte de chaleur de matrice')
    circos=@('基因组环形图','基因組環形圖','Circos plot','Diagramme Circos')
    sc_qc=@('单细胞质控','單細胞品質管制','Single-cell quality control','Contrôle qualité unicellulaire')
    sc_filter=@('单细胞过滤','單細胞篩選','Single-cell filtering','Filtrage unicellulaire')
    sc_umap=@('单细胞 UMAP','單細胞 UMAP','Single-cell UMAP','UMAP unicellulaire')
    sc_trajectory=@('拟时序轨迹分析','擬時序軌跡分析','Pseudotime trajectory','Trajectoire en pseudotemps')
    sc_cellcomm=@('细胞通讯分析','細胞通訊分析','Cell communication','Communication cellulaire')
    figure_layout=@('科研图片排版','科研圖像排版','Figure layout','Mise en page de figures')
    sankey=@('桑基图','桑基圖','Sankey diagram','Diagramme de Sankey')
    venn=@('维恩图','維恩圖','Venn diagram','Diagramme de Venn')
    kmeans=@('K-means 聚类','K-means 分群','K-means clustering','Partitionnement K-means')
    beeswarm=@('蜂群图','蜂群圖','Beeswarm plot','Diagramme en essaim')
    radar=@('雷达图','雷達圖','Radar chart','Diagramme radar')
  }
  foreach($job in $jobs) {
    $tool=[string](Read-TrayJson (Join-Path $job.Directory 'parameters.json')).tool
    if([string]::IsNullOrWhiteSpace($tool)) {
      $tool=[string](Read-TrayJson (Join-Path $job.Directory 'outputs/manifest.json')).tool
    }
    $name=$toolNames[$tool]
    if($name -is [array]) { $name=$name[$script:trayLabels.index] }
    if(-not $name) { $name=if($tool) { $tool } else { $job.Id } }
    $parts=@()
    if($job.Status -ne 'completed') { $parts+=$script:trayLabels[$job.Status] }
    $parts+=$name
    if($job.Date -ne [datetime]::MinValue) { $parts+=$job.Date.ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture) }
    $item=New-Object Windows.Forms.ToolStripMenuItem(($parts -join ' · ').Replace('&','&&'))
    $item.Tag=$job.Id
    $item.Add_Click({
      param($sender, $eventArgs)
      Start-Process ($script:url + '/workstation?run=' + [Uri]::EscapeDataString([string]$sender.Tag))
    })
    $Menu.Items.Insert($position, $item)
    $script:dynamicItems.Add($item)
    $position++
  }
}
try {
  $settings=if(Test-Path $settingsFile){Get-Content $settingsFile -Raw -Encoding UTF8 | ConvertFrom-Json}else{[pscustomobject]@{}}
  if(-not $Rscript -and $settings.rscript -and (Test-Path -LiteralPath $settings.rscript)){$Rscript=$settings.rscript}
  if(-not $Rscript){
    $rows=@(Find-BiometaR $root)
    if(-not $rows.Count){Install-BiometaR $root;$rows=@(Find-BiometaR $root)}
    $Rscript=Select-BiometaR $root $rows
  }
  if(-not $Rscript){exit}
  if((Split-Path -Leaf $Rscript) -ine 'Rscript.exe'){throw 'Please select Rscript.exe.'}
  $probe=Invoke-BiometaR $Rscript '--vanilla -e "cat(as.character(getRversion()))"'
  if($probe.code -ne 0){throw ('The selected R cannot run: '+$probe.stderr)}
  $settings | Add-Member -NotePropertyName rscript -NotePropertyValue $Rscript -Force
  $version=$probe.stdout.Trim()
  if(-not ($settings.library_r -eq $version -and $settings.package_library -and (Test-Path -LiteralPath $settings.package_library -PathType Container))){
    $libraryProbe=Invoke-BiometaR $Rscript '--vanilla -e "cat(file.access(.libPaths()[1L], 2L))"'
    if($libraryProbe.code -ne 0){throw $libraryProbe.stderr}
    $localLibrary=Join-Path $root "app/results/toolbox/libraries/R-$version"
    if($libraryProbe.stdout.Trim() -ne '0' -or (Test-Path -LiteralPath $localLibrary -PathType Container)){
      New-Item -ItemType Directory -Path $localLibrary -Force | Out-Null
      $settings | Add-Member -NotePropertyName package_library -NotePropertyValue $localLibrary -Force
      $settings | Add-Member -NotePropertyName library_r -NotePropertyValue $version -Force
    }
  }
  New-Item -ItemType Directory -Path (Split-Path $settingsFile -Parent) -Force | Out-Null
  [IO.File]::WriteAllText($settingsFile, ($settings | ConvertTo-Json -Depth 30), [Text.UTF8Encoding]::new($false))
  if($settings.library_r -eq $probe.stdout.Trim() -and $settings.package_library -and (Test-Path -LiteralPath $settings.package_library -PathType Container)){
    $env:R_LIBS_USER=$settings.package_library
  }
  # Generate this machine's shortcut; never distribute a .lnk containing another machine's paths.
  $shell=New-Object -ComObject WScript.Shell;$link=$shell.CreateShortcut((Join-Path $root 'biometa.lnk'))
  $link.TargetPath=Join-Path $env:WINDIR 'System32/wscript.exe';$link.Arguments='"'+(Join-Path $PSScriptRoot 'start.vbs')+'"';$link.WorkingDirectory=$root;$link.IconLocation=(Join-Path $PSScriptRoot 'biometa.ico')+',0';$link.Save()
  $check=Invoke-BiometaR $Rscript ('--vanilla "'+(Join-Path $root 'app/tools/bootstrap.R')+'" --check') 30000
  if($check.code -ne 0){
    if($check.code -ne 2 -or $TestSeconds -gt 0){throw ('R dependency check failed: '+$check.stdout+$check.stderr)}
    if([Windows.Forms.MessageBox]::Show('Required R packages are missing. Install them now? This requires Internet access.','biometa','YesNo','Question') -ne 'Yes'){throw 'Missing R packages. See INSTALL.md.'}
    $form=New-Object Windows.Forms.Form;$form.Text='biometa - Preparing R packages';$form.Width=720;$form.Height=480
    $text=New-Object Windows.Forms.TextBox;$text.Multiline=$true;$text.ReadOnly=$true;$text.Dock='Fill';$text.ScrollBars='Vertical';$form.Controls.Add($text);$form.Show()
    $log=Join-Path (Split-Path $settingsFile -Parent) 'first-use-packages.log';$err=$log+'.err'
    $env:LC_ALL='English_United States.utf8'
    Remove-Item Env:R_HOME -ErrorAction SilentlyContinue
    $install=Start-Process $Rscript -ArgumentList @('--vanilla',('"'+(Join-Path $root 'app/tools/bootstrap.R')+'"'),'--install') -WindowStyle Hidden -PassThru -RedirectStandardOutput $log -RedirectStandardError $err
    while(-not $install.HasExited){if(Test-Path $log){$text.Text=(Get-Content $log -Tail 60) -join [Environment]::NewLine};[Windows.Forms.Application]::DoEvents();Start-Sleep -Milliseconds 200}
    $form.Dispose();if($install.ExitCode -ne 0){throw "Package installation failed. See $log and $err"}
  }
  $script:notify=New-Object Windows.Forms.NotifyIcon;$script:notify.Icon=New-Object Drawing.Icon((Join-Path $PSScriptRoot 'biometa.ico'));$script:notify.Text='biometa (Beta)';$script:notify.Visible=$true
  $menu=New-Object Windows.Forms.ContextMenuStrip
  $script:openItem=$menu.Items.Add('Open');$script:openItem.Add_Click({Start-Process $script:url})
  $script:refreshItem=$menu.Items.Add('Refresh');$script:refreshItem.Add_Click({if(Confirm-Stop){try{Save-OwnedServer;Start-OwnedServer}catch{[void][Windows.Forms.MessageBox]::Show($_.Exception.Message,'biometa')}}})
  $script:updatesItem=$menu.Items.Add('Check for updates');$script:updatesItem.Add_Click({Start-Process ($script:url + '/workstation?action=check_updates')})
  $script:issueItem=$menu.Items.Add('Report an issue');$script:issueItem.Add_Click({Start-Process ($script:url + '/workstation?action=report_issue')})
  [void]$menu.Items.Add((New-Object Windows.Forms.ToolStripSeparator))
  $script:exitSeparator=New-Object Windows.Forms.ToolStripSeparator
  [void]$menu.Items.Add($script:exitSeparator)
  $script:exitItem=$menu.Items.Add('Exit');$script:exitItem.Add_Click({if(Confirm-Stop){try{Save-OwnedServer;$script:closing=$true;[Windows.Forms.Application]::ExitThread()}catch{[void][Windows.Forms.MessageBox]::Show($_.Exception.Message,'biometa')}}})
  $script:dynamicItems=[Collections.Generic.List[Windows.Forms.ToolStripItem]]::new()
  Update-TrayLanguage
  $menu.Add_Opening({
    param($sender, $eventArgs)
    Update-TrayLanguage
    Update-TrayJobs $sender
  })
  $script:notify.ContextMenuStrip=$menu;$script:notify.Add_DoubleClick({Start-Process $script:url})
  Start-OwnedServer
  $timer=New-Object Windows.Forms.Timer;$timer.Interval=1000
  $timer.Add_Tick({
    Update-TrayLanguage
    if($script:server.HasExited){
      $timer.Stop()
      if($script:server.ExitCode -ne 0){[void][Windows.Forms.MessageBox]::Show('The R service stopped. Check the local logs folder.','biometa')}
      [Windows.Forms.Application]::ExitThread();return
    }
    if(-not $script:opened){try{$request=[Net.WebRequest]::Create($script:url);$request.Timeout=500;$response=$request.GetResponse();$response.Close();$script:opened=$true;if(-not $NoBrowser){Start-Process $script:url}}catch{}}
    if($TestSeconds -gt 0 -and ((Get-Date)-$script:started).TotalSeconds -ge $TestSeconds){Save-OwnedServer;[Windows.Forms.Application]::ExitThread()}
  });$timer.Start();[Windows.Forms.Application]::Run();$timer.Dispose()
}catch{if($TestSeconds -gt 0){Write-Error $_ -ErrorAction Continue}else{[void][Windows.Forms.MessageBox]::Show($_.Exception.Message,'biometa startup error','OK','Error')};exit 1}
finally{try{Stop-OwnedServer}finally{if($script:notify){$script:notify.Visible=$false;$script:notify.Dispose()};if(Test-Path $runtimeFile){Remove-Item -LiteralPath $runtimeFile -Force};$mutex.ReleaseMutex();$mutex.Dispose()}}
