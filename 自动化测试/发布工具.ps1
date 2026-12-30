#requires -Version 7.0
# 供 发布Windows.ps1 及独立回归使用。此文件本身不执行导出。
$BraggRoot=Split-Path -Parent $PSScriptRoot
$BraggApp='BraggLabPCVR_v181'
$BraggCommands=@('1-电脑体验.cmd','2-PICO体验.cmd','3-打开Godot编辑器.cmd','4-电脑运行源码.cmd','5-PICO运行源码.cmd','6-快速预览.cmd','7-电脑直达第四步.cmd','8-PICO直达第四步.cmd')
$BraggDemo=@('电脑验收/晶面之间-电脑操作演示.html','电脑验收/晶面之间-电脑操作演示.mp4','电脑验收/晶面之间-电脑操作演示.vtt')
$BraggSnapshotExtras=@('Windows成品/Godot-LICENSE.txt','Windows成品/OFL.txt','试戴记录/真人试戴与反馈表.md')
$BraggGuides=@('01-V1.8.1全实验流程与反馈.md','开发与操作说明/快速体验指南.md','开发与操作说明/学生实验手册.md','开发与操作说明/头显试戴与排查.md','试戴记录/真人试戴与反馈表.md')
$BraggCore=@($BraggCommands[0,1,5,6,7])+@('Windows成品/BraggLab.exe','Windows成品/BraggLab.pck','Windows成品/Godot-LICENSE.txt','Windows成品/OFL.txt','00-先读我.txt')+$BraggGuides
$BraggGallery='电脑验收/主线图览/index.html'
$BraggIncluded=$BraggCore+$BraggDemo+@($BraggGallery)
$BraggScratch=@{}

function Get-BraggEngine([string]$Editor){
    if(!$Editor){$Editor=$env:BRAGG_GODOT}
    if(!$Editor){$Editor=Join-Path (Split-Path -Parent $BraggRoot) '共用开发工具/Godot/Godot_v4.7.2-stable_win64.exe'}
    (Resolve-Path -LiteralPath $Editor).Path
}

function New-BraggScratch {
    $id='晶面验收 181-'+[Guid]::NewGuid().ToString('N').Substring(0,12)
    $parent=(Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path.TrimEnd('\')
    $scratch=Join-Path $parent $id
    if(Test-Path -LiteralPath $scratch){throw '验收临时目录重名'}
    $folder=New-Item -ItemType Directory -Path $scratch
    $BraggScratch[$folder.FullName]=$id
    $folder.FullName
}

function Remove-BraggScratch([string]$Folder){
    $path=(Resolve-Path -LiteralPath $Folder).Path
    $name=$BraggScratch[$path]
    $parent=(Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path.TrimEnd('\')
    if(!$name -or $name -notmatch '^晶面验收 181-[0-9a-f]{12}$' -or $path -cne (Join-Path $parent $name) -or
        (Get-Item -LiteralPath $path -Force).LinkType -or (Get-ChildItem -LiteralPath $path -Recurse -Force -Attributes ReparsePoint)){
        throw "保留未核实的工作目录 $path"
    }
    Remove-Item -LiteralPath $path -Recurse -Force
    $BraggScratch.Remove($path)
}

function Write-BraggJson($Object,[string]$Path){
    $null=[IO.Directory]::CreateDirectory((Split-Path -Parent $Path))
    ConvertTo-Json -InputObject $Object -Depth 30 | Set-Content -LiteralPath $Path -Encoding utf8
}

function Get-BraggFiles([string]$Path,[switch]$Source){
    $files=[ordered]@{}
    if(!(Test-Path -LiteralPath $Path -PathType Container)){return $files}
    foreach($item in (Get-ChildItem -LiteralPath $Path -File -Recurse -Force | Sort-Object FullName)){
        $key=[IO.Path]::GetRelativePath($Path,$item.FullName).Replace('\','/')
        if($Source -and $key -match '(^|/)(\.godot|__pycache__|\.git)/|\.blend[0-9]+$|\.tmp$'){continue}
        if($item.LinkType -or ($Source -and $key -match '\.(exe|pck|zip|log|jsonl|csv|blend|pyc|dll)$|(^|/)(试戴记录|电脑验收|个人报告)/')){throw "请检查非工程文件 $key"}
        $files[$key]=(Get-FileHash -LiteralPath $item.FullName).Hash
    }
    return $files
}

function Assert-BraggFiles($Expected,$Actual,[string]$Label){
    foreach($key in $Expected.Keys){
        if($Expected[$key] -cne $Actual[$key]){throw "$Label 文件变化或丢失 $key"}
    }
    foreach($key in $Actual.Keys){
        if(!$Expected.Contains($key)){throw "$Label 出现额外文件 $key"}
    }
}

function Copy-BraggSelected([string]$Src,[string]$Dst,[string[]]$Names){
    foreach($name in $Names){
        $destFile=Join-Path $Dst $name
        $null=[IO.Directory]::CreateDirectory((Split-Path -Parent $destFile))
        Copy-Item -LiteralPath (Join-Path $Src $name) -Destination $destFile -Force
    }
}

function Test-BraggDemoSet([string[]]$Names,[switch]$RequireDemo){
    $missing=@($BraggDemo|Where-Object {$_ -cnotin $Names})
    if(!$missing.Count){return $true}
    if(!$RequireDemo -and $missing.Count -eq $BraggDemo.Count){return $false}
    throw "演示三件套不完整。请从开发目录补入或重新录制，缺少 $missing"
}

function Test-BraggDemoFolder([string]$Folder,[switch]$RequireDemo){
    $found=@($BraggDemo|Where-Object {Test-Path -LiteralPath "$Folder/$_" -PathType Leaf})
    return Test-BraggDemoSet -Names $found -RequireDemo:$RequireDemo
}

function Expand-BraggChecked([string]$Archive,[string]$Destination,[switch]$Snapshot){
    if(Test-Path -LiteralPath $Destination){throw "解压目录已存在 $Destination"}
    $z=[IO.Compression.ZipFile]::OpenRead($Archive)
    $expected=[ordered]@{}
    try{
        foreach($entry in $z.Entries){
            $key=$entry.FullName
            if(!$key -or $expected.Contains($key) -or $key -match '(^|/)\.\.?(/|$)|^/|[\\:*?"<>|\x00-\x1f]|//|[. ](/|$)|/$|(^|/)(CON|PRN|AUX|NUL|COM\d|LPT\d)(\.|/|$)' -or
                 ($entry.ExternalAttributes -band 0x400) -or (($entry.ExternalAttributes -shr 16) -band 0xf000) -eq 0xa000){throw "压缩包路径不合法或重复 $key"}
            if($Snapshot){
                if($key -cnotin $BraggSnapshotExtras -and ($key -notmatch '^(工程|Blender源文件|自动化测试|开发与操作说明)/|^[^/]+\.(cmd|md)$' -or
                    $key -match '(^|/)(\.godot|\.git|__pycache__|个人报告|试戴记录|电脑验收)/|\.(exe|pck|dll|log|jsonl|pyc|blend[0-9]+)$')){throw "快照包含非工程文件 $key"}
            }elseif($key -cnotin ($BraggIncluded+@('SHA256SUMS.txt'))){throw "体验包包含非发布文件 $key"}
            $s=$entry.Open()
            try{$expected[$key]=(Get-FileHash -Algorithm SHA256 -InputStream $s).Hash}finally{$s.Dispose()}
        }
        $required=if($Snapshot){
            @('工程/project.godot','工程/main.gd','工程/main.tscn','工程/openxr_action_map.tres','工程/export_presets.cfg','自动化测试/数值验收.gd','Blender源文件/晶面之间-科研实验室.blend')+$BraggCommands
        }else{
            $BraggCore+@('SHA256SUMS.txt')
            if(Test-BraggDemoSet -Names $expected.Keys){$BraggDemo+@($BraggGallery)}
        }
        foreach($name in $required){if(!$z.GetEntry($name) -or !$z.GetEntry($name).Length){throw "压缩包缺少 $name"}}
        [IO.Compression.ZipFileExtensions]::ExtractToDirectory($z,$Destination)
    }finally{$z.Dispose()}
    Assert-BraggFiles $expected (Get-BraggFiles $Destination) '解压复核'
    return $expected
}

function Invoke-BraggProcess {
    [CmdletBinding()]
    param([string]$Program,[string[]]$Options,[string]$Directory,[string]$UserHome,[hashtable]$EnvVars=@{},
        [ValidateRange(5,1800)][int]$Seconds=180)
    $null=[IO.Directory]::CreateDirectory((Join-Path $UserHome $BraggApp))
    $info=[Diagnostics.ProcessStartInfo]::new()
    $info.FileName=(Resolve-Path -LiteralPath $Program).Path
    $info.WorkingDirectory=$Directory
    $info.UseShellExecute=$false
    $info.CreateNoWindow=$true
    $info.RedirectStandardOutput=$true
    $info.RedirectStandardError=$true
    $info.StandardOutputEncoding=[Text.Encoding]::UTF8
    $info.StandardErrorEncoding=[Text.Encoding]::UTF8
    $info.Environment['APPDATA']=$UserHome
    $info.Environment['LOCALAPPDATA']=$UserHome
    foreach($key in $EnvVars.Keys){$info.Environment[$key]=$EnvVars[$key]}
    foreach($option in $Options){$info.ArgumentList.Add($option)}
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $proc=[Diagnostics.Process]::Start($info)
    try{
        $stdout=$proc.StandardOutput.ReadToEndAsync()
        $stderr=$proc.StandardError.ReadToEndAsync()
        if(!$proc.WaitForExit($Seconds*1000)){
            $proc.Kill($true)
            $proc.WaitForExit()
            throw "运行超时 $Program $Options"
        }
        $watch.Stop()
        $result=[pscustomobject]@{code=$proc.ExitCode;seconds=[math]::Round($watch.Elapsed.TotalSeconds,3);text=($stdout.Result+" "+$stderr.Result).Trim()}
        return $result
    }finally{$proc.Dispose()}
}

function Test-BraggLog([string]$Log,[datetime]$Since,[switch]$Graphics,[switch]$Summary,[switch]$AllowLegacyObj){
    if(!(Test-Path -LiteralPath $Log -PathType Leaf) -or (Get-Item -LiteralPath $Log).LastWriteTimeUtc -lt $Since.AddSeconds(-1)){throw "本次缺少日志 $Log"}
    $lines=Get-Content -LiteralPath $Log -Encoding utf8
    $bad=@($lines|Where-Object {$_ -match 'SCRIPT ERROR|ERROR:|WARNING:|^FAIL |^CHECK FAILED|^OpenXR:|^FATAL:|^CRASH:'})
    if($AllowLegacyObj){$bad=@($bad|Where-Object {$_ -notmatch 'OBJ: Ambient light for material .+ is ignored in PBR'})}
    if($bad.Count){throw "运行出现异常 $Log。$($bad|Select-Object -First 5)"}
    if(!($lines -match '^Godot Engine v4\.7\.2\.stable')){throw "Godot 版本不符 $Log"}
    if($Graphics -and !($lines -match '^Vulkan .+ - Forward Mobile - ')){throw "渲染器不符 $Log"}
    if($Summary){
        $tail=$lines|Where-Object {$_ -match '^\{"'}|Select-Object -Last 1
        if(!$tail){throw "缺少断言摘要 $Log"}
        $record=$tail|ConvertFrom-Json -Depth 30
        if(!$record.checks -or $null -eq $record.failures -or $record.failures -ne 0 -or $record.failed.Count){throw "断言失败 $Log"}
        return $record
    }
}

function Invoke-BraggGodot {
    [CmdletBinding()]
    param([string]$Program,[string]$Log,[string]$UserHome,[string[]]$Options,[string]$Project='',
        [switch]$Graphics,[switch]$Summary,[switch]$AllowLegacyObj,[int]$Seconds=180)
    $null=[IO.Directory]::CreateDirectory((Split-Path -Parent $Log))
    $argv=@('--xr-mode','off','--log-file',$Log)
    if(!$Graphics){$argv+='--headless'}
    if($Project){$argv+=@('--path',$Project)}
    $argv+=$Options
    $since=[datetime]::UtcNow
    $wd=if($Project){$Project}else{Split-Path -Parent $Program}
    $r=Invoke-BraggProcess -Program $Program -Options $argv -Directory $wd -UserHome $UserHome -Seconds $Seconds
    if($r.code -ne 0){
        if($r.text){$r.text|Set-Content -LiteralPath ($Log+'.console.txt') -Encoding utf8}
        throw "退出码 $($r.code)，日志 $Log"
    }
    $answer=Test-BraggLog -Log $Log -Since $since -Graphics:$Graphics -Summary:$Summary -AllowLegacyObj:$AllowLegacyObj
    Write-Host "$([IO.Path]::GetFileName($Log)) 通过 $($r.seconds) 秒 $($answer.checks)"
    if($Summary){return $answer}
}

function Get-BraggStartup([string]$Path,[switch]$Preview,[switch]$Fallback){
    $startup=@(Get-Content -LiteralPath $Path -Encoding utf8|ForEach-Object {$_|ConvertFrom-Json -Depth 20}|Where-Object type -eq 'startup')
    $s=$startup[0]
    if($startup.Count -ne 1 -or $s.version -ne '1.8.1' -or $s.xr -or $s.simulated -or $s.stage -ne 'bench' -or
        $s.theta -ne 18 -or $s.two_theta -ne 36 -or $s.sample -ne 'A' -or $s.n -ne 16 -or $s.wavelength -ne .154 -or $s.d -ne .2 -or
        $s.example -ne [bool]$Preview -or ($Fallback -and $s.mode -notlike '*未建立 VR 会话*')){throw "初始化参数不符 $Path"}
    return $s
}

function Invoke-BraggEntry {
    [CmdletBinding()]
    param([string]$Folder,[int]$Number,[string]$UserHome,[string]$Evidence,[string]$Editor,[switch]$ExpectMissing)
    $name=$BraggCommands[$Number-1]
    $file=Join-Path $Folder $name
    $mode=@('desktop','PICO','editor','desktop','PICO','preview','crest','PICO-crest')[$Number-1]
    $digest=(Get-FileHash -LiteralPath $file).Hash
    $vars=@{BRAGG_GODOT=$Editor;BRAGG_SMOKE_LOG="$Evidence/入口$Number.log"}
    $common=@{Program=$env:ComSpec;Directory=$Folder;UserHome=$UserHome;EnvVars=$vars}
    $check=Invoke-BraggProcess @common -Options @('/D','/C',$name,'--check')
    if($check.text -match 'not recognized|不是内部或外部命令|�'){throw "启动脚本输出异常 $name $($check.text)"}
    if($ExpectMissing){
        if($check.code -ne 1 -or $check.text -match 'OK '){throw "缺件检查不生效 $name"}
        return $check.text
    }
    if($check.code -ne 0 -or $check.text -notmatch '^OK '){throw "入口检查失败 $name $($check.text)"}
    $source=[IO.File]::ReadAllText($file)
    $isSource=$Number -in 3,4,5
    if($isSource){
        $key=@('editor','desktop','vr')[$Number-3]
        if(!$source.Contains('set "MODE='+$key+'"')){throw "入口模式不符 $name"}
        $source=[IO.File]::ReadAllText((Join-Path $Folder '自动化测试/启动源码.cmd'))
    }
    $argLine=switch($mode){'crest'{'--xr-mode off -- --crest'}'PICO-crest'{'--xr-mode on -- --vr --crest'}'PICO'{'--xr-mode on -- --vr'}'preview'{'--xr-mode off -- --preview'}'editor'{'--xr-mode off --editor "res://main.tscn"'}default{'--xr-mode off'}}
    if(!$source.Contains($argLine)){throw "缺少参数 $argLine"}
    $null=[IO.Directory]::CreateDirectory($Evidence)
    $since=[datetime]::UtcNow
    $r=Invoke-BraggProcess @common -Options @('/D','/C',$name,'--smoke')
    if($r.text -match 'not recognized|不是内部或外部命令|�'){throw "启动提示异常 $name $($r.text)"}
    if($r.code){throw "$name 无头显试启动失败，退出码 $($r.code)，$($r.text)"}
    Test-BraggLog -Log $vars.BRAGG_SMOKE_LOG -Since $since -Graphics:($Number -ne 3) -AllowLegacyObj:($Number -eq 3)
    $startup=$null
    if($Number -ne 3){
        $event=if($Number -in 2,5,8){
            $vrFiles=@(Get-ChildItem -LiteralPath (Join-Path $Folder '试戴记录') -Filter 'Godot-*.jsonl' -File |Where-Object LastWriteTimeUtc -ge $since.AddSeconds(-1)|Sort-Object LastWriteTimeUtc -Descending)
            if(!$vrFiles.Count){throw "未写入本次 VR 回退日志 $name"}
            $vrFiles[0].FullName
        }elseif($Number -eq 6){"$UserHome/$BraggApp/preview-session.jsonl"}elseif($Number -eq 7){"$UserHome/$BraggApp/crest-session.jsonl"}else{"$UserHome/$BraggApp/last-session.jsonl"}
        if((Get-Item -LiteralPath $event).LastWriteTimeUtc -lt $since.AddSeconds(-1)){throw "未更新本次启动记录 $event"}
        $startup=Get-BraggStartup $event -Preview:($Number -in 6,7,8) -Fallback:($Number -in 2,5,8)
        Copy-Item -LiteralPath $event -Destination "$Evidence/入口$Number.jsonl" -Force
    }
    Write-Host "$name 检查及试启动通过 $($r.seconds) 秒"
    [pscustomobject]@{name=$name;mode=$mode;sha256=$digest;check=$true;smoke=$true;smokeXR='off';seconds=$r.seconds;startup=$startup}
}

function Test-BraggSources([string]$Folder){
    $required=@(Get-Content -LiteralPath "$Folder/自动化测试/源码必需文件.txt" -Encoding utf8 | ForEach-Object {$_.Replace('\','/')})
    $actual=Get-BraggFiles "$Folder/工程" -Source
    $essential=@($actual.Keys | Where-Object {$_ -notmatch '\.(uid|import)$'})
    $diff=Compare-Object $required $essential -CaseSensitive
    if($diff){throw "源码清单需更新 $($diff.InputObject)"}
    # Godot 的 UID 参与源码归档，但无需加入启动器的运行文件清单。
    foreach($item in $essential){
        if($item -match '\.(gd|gdshader)$' -and !$actual.Contains("$item.uid")){throw "源码缺少 Godot 标识文件 $item.uid"}
    }
}

function Export-BraggWork([string]$Folder,[string]$Editor,[string]$UserHome,[string]$Evidence){
    $proj=Join-Path $Folder '工程'
    $win=Join-Path $Folder 'Windows成品'
    $null=[IO.Directory]::CreateDirectory($Evidence)
    Test-BraggSources $BraggRoot
    $files=Get-BraggFiles "$BraggRoot/工程" -Source
    Copy-BraggSelected "$BraggRoot/工程" $proj $files.Keys
    Assert-BraggFiles $files (Get-BraggFiles $proj -Source) '干净源码副本'
    Write-BraggJson $files "$Evidence/导出源码清单.json"
    $launchFiles=$BraggCommands+@('自动化测试/启动源码.cmd','自动化测试/源码必需文件.txt','Windows成品/Godot-LICENSE.txt','Windows成品/OFL.txt')
    Copy-BraggSelected $BraggRoot $Folder $launchFiles
    $commands=[ordered]@{}
    foreach($name in $launchFiles){$commands[$name]=(Get-FileHash -LiteralPath "$Folder/$name").Hash}
    Write-BraggJson $commands "$Evidence/导出附件清单.json"
    $common=@{Program=$Editor;Project=$proj;UserHome=$UserHome;AllowLegacyObj=$true}
    Invoke-BraggGodot @common -Log "$Evidence/import.log" -Options @('--import')
    Invoke-BraggGodot @common -Log "$Evidence/export.log" -Options @('--export-release','Windows Desktop',"$win/BraggLab.exe") -Seconds 360
    Assert-BraggFiles $files (Get-BraggFiles $proj -Source) '导出期间源码副本'
    $windows=Get-BraggFiles $win
    foreach($name in 'BraggLab.exe','BraggLab.pck'){
        if(!$windows.Contains($name) -or (Get-Item -LiteralPath "$win/$name").Length -lt 1024){throw "导出缺少 $name"}
    }
    if($windows.Count -ne 4){throw "Windows 导出存在需要检查的运行库 $($windows.Keys)"}
    Write-BraggJson $windows "$Evidence/导出成品清单.json"
}

function Test-BraggMissing([string]$Folder,[string]$UserHome,[string]$Evidence,[string]$Editor,[switch]$RuntimeOnly){
    $authorized=$false
    $res=(Resolve-Path -LiteralPath $Folder).Path
    foreach($ok in $BraggScratch.Keys){
        if($res.StartsWith($ok+'\',[StringComparison]::OrdinalIgnoreCase)){$authorized=$true}
    }
    if(!$authorized){throw '缺件模拟只允许在本次临时副本中执行'}
    $cases=@(@{file='Windows成品/BraggLab.pck';ids=@(1,2,6,7,8);msg='BraggLab.pck'},@{file='Windows成品/BraggLab.exe';ids=@(1,2,6,7,8);msg='BraggLab.exe'})
    if(!$RuntimeOnly){
        $cases+=@(@{file='工程/experiment/InstrumentSafety.gd';ids=@(3,4,5);msg='InstrumentSafety.gd'},
            @{file='工程/assets/models/UltraR.glb';ids=@(3,4,5);msg='UltraR.glb'},
            @{file='工程/shaders/guided_wave.gdshader';ids=@(3,4,5);msg='guided_wave.gdshader'},
            @{file='工程/scenes/GuidedOptics.gd';ids=@(3,4,5);msg='GuidedOptics.gd'},
            @{file='工程/experiment/Powder.gd';ids=@(3,4,5);msg='Powder.gd'},
            @{file='工程/experiment/OpticalTour.gd';ids=@(3,4,5);msg='OpticalTour.gd'},
            @{file='工程/ui/PowderPlot.gd';ids=@(3,4,5);msg='PowderPlot.gd'},
            @{file='工程/scenes/BraggWorld.gd';ids=@(3,4,5);msg='BraggWorld.gd'},
            @{file='工程/scenes/CrestWorld.gd';ids=@(3,4,5);msg='CrestWorld.gd'},
            @{file='工程/scenes/CrestOverhead.gd';ids=@(3,4,5);msg='CrestOverhead.gd'},
            @{file='工程/shaders/overhead_atom.gdshader';ids=@(3,4,5);msg='overhead_atom.gdshader'},
            @{file='工程/shaders/overhead_wave.gdshader';ids=@(3,4,5);msg='overhead_wave.gdshader'},
            @{file='工程/interaction/ScreenStand.gd';ids=@(3,4,5);msg='ScreenStand.gd'})
    }
    $results=@()
    foreach($test in $cases){
        $file=Join-Path $Folder $test.file
        $temp=$file+'.hold-verify'
        if(!(Test-Path -LiteralPath $file -PathType Leaf) -or (Test-Path -LiteralPath $temp)){throw "测试文件有误 $file"}
        [IO.File]::Move($file,$temp)
        try{
            foreach($id in $test.ids){
                $msg=Invoke-BraggEntry -Folder $Folder -Number $id -UserHome $UserHome -Evidence $Evidence -Editor $Editor -ExpectMissing
                if(!$msg.Contains($test.msg)){throw "缺件检查没有指出 $($test.file) $msg"}
                $results+=[pscustomobject]@{entry=$id;removed=$test.file;detected=$true}
            }
        }finally{[IO.File]::Move($temp,$file)}
    }
    Write-BraggJson $results "$Evidence/缺件检查.json"
    Write-Host "缺件检查通过 $($results.Count) 项。"
}

function Test-BraggLaunchers([string]$Folder,[string]$UserHome,[string]$Evidence,[string]$Editor,[switch]$RuntimeOnly){
    $order=if($RuntimeOnly){@(1,2,6,7,8)}else{@(1,2,3,4,5,6,7,8)}
    if(@(Get-ChildItem -LiteralPath $Folder -File -Filter '*.cmd').Count -ne $order.Count){throw '启动入口数量错误'}
    $launched=@(foreach($index in $order){
        Invoke-BraggEntry -Folder $Folder -Number $index -UserHome $UserHome -Evidence $Evidence -Editor $Editor
    })
    Write-BraggJson $launched "$Evidence/启动入口.json"
    Test-BraggMissing -Folder $Folder -UserHome $UserHome -Evidence $Evidence -Editor $Editor -RuntimeOnly:$RuntimeOnly
}

function Test-BraggExperience {
    [CmdletBinding()]
    param([string]$Folder,[string]$UserHome,[string]$Evidence,[switch]$SkipTasks,[switch]$Source,[string]$Editor)
    # 新版研究测试拒绝相对路径，所有测试都使用同一独立的绝对输出目录。
    $Evidence=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Evidence)
    if(![IO.Path]::IsPathFullyQualified($Evidence)){throw '测试证据目录必须是绝对路径'}
    $null=[IO.Directory]::CreateDirectory($Evidence)
    $program=Join-Path $Folder 'Windows成品/BraggLab.exe'
    $common=@{Program=$program;UserHome=$UserHome;Graphics=$true;Seconds=360}
    if($Source){$common.Program=$Editor;$common.Project=Join-Path $Folder '工程'}
    $profileDir=Join-Path $UserHome $BraggApp
    $reports=Join-Path $profileDir '测试报告'
    $shared=Join-Path $Folder '试戴记录'
    $preexisting=Get-BraggFiles $shared
    if((Test-Path -LiteralPath $reports) -or (Test-Path -LiteralPath "$profileDir/last-session.jsonl")){throw '请使用全新用户目录运行完整回归'}
    # 后台发布验收不争抢桌面焦点。真实用户切出窗口时的安全归位仍由产品和联锁复盘检查。
    $graphics=@('--resolution','1280x800','--no-focus','--position','-4800,-2400','--quit-after','12000')
    $open=@()
    $initial=@('--resolution','1280x800','--no-focus','--position','-4800,-2400','--quit-after','30')
    Invoke-BraggGodot @common -Log "$Evidence/首次启动.log" -Options $initial
    $open+=Get-BraggStartup "$profileDir/last-session.jsonl"
    $record=[ordered]@{version='1.8.1';utc=[datetime]::UtcNow.ToString('o');target=if($Source){'source'}else{'Windows release'};success=$false}
    $record.main=Invoke-BraggGodot @common -Log "$Evidence/self-test.log" -Options ($graphics+@('--','--self-test',$Evidence)) -Summary
    $summary=Get-Content -LiteralPath "$Evidence/godot-render.json" -Raw -Encoding utf8 | ConvertFrom-Json
    if($record.main.checks -ne $summary.checks -or $summary.failures -or $summary.engine -notlike '4.7.2-*'){throw '主线测试输出不符'}
    $timeline=Get-Content -LiteralPath "$Evidence/self-test.log" -Encoding utf8 -Raw
    foreach($stage in 'open','pick','load','close','power','peak','peak_reason','dark','pair','flight','path','sweep','cancelled','restore','restored','power_off','unlock','remove','return','empty','interlude','powder','report'){
        if(!$timeline.Contains("STEP $stage / ")){throw "主线缺少 $stage"}
    }
    foreach($img in '01-正前方','02-安全须知','07-竖直测角仪','15-波形截面','15a-两段光程预读','15a2-入射多走','15b3-两段拼接中','15d-布拉格方程','15e-拉开晶面','15g-波峰拉开','15h3-角度对照','15i-回到刚才的实验','17-慢放开始','17c-随波飞行','17c2-向左看晶面','18a-俯视亮峰','18-俯视半程','18b-暗点定格','19a-观察第十层','19b-横向移近','19c-两波相消','19c2-左侧波峰与波谷','19e-八组相消','20-相消','22-亮峰恢复','17c3-右侧第一层','17c4-散射转向','17d2-光程截面','25f2-直接取方解石','25h2-直接取样品X','25-卸样','25a-实验一小结','25c-三份白色粉末','25a2-实验一复亮小结','25e-石英扫描中','25f-石英自动标峰','25g-方解石扫描中','25h-方解石自动标峰','25i-未知样品扫描中','25j-未知样品自动标峰','25k-三谱独立对照','25m2-判断重试','25l-重叠峰','25n-鉴别结果','26-实验报告','27-自由探索'){
        if(!(Test-Path -LiteralPath "$Evidence/Godot-$img.png" -PathType Leaf)){throw "主线截图缺少 $img"}
    }
    foreach($stage in 'unlock','remove','return','empty'){
        if([regex]::Matches($timeline,"STEP $stage / ").Count -ne $(if($stage -eq "empty"){2}else{4})){throw "安全操作次数不符 $stage"}
    }
    $saved=@(Get-ChildItem -LiteralPath $reports -File -Filter '*.md')
    if($saved.Count -ne 2 -or $saved[0].Name -eq $saved[1].Name){throw '两次导出必须使用两个独立文件名'}
    $record.mainReports=$saved.Count
    $body=Get-Content -LiteralPath $saved[0].FullName -Raw -Encoding utf8
    if($body.Contains('自主选峰') -or $body.Contains('指向角度 2θ')){throw '不应记录已移除的手动选峰任务'}
    foreach($expected in 'V1.8.1','实验二 · 自动标峰','实验二 · 提交判断','实验一 · 布拉格衍射原理','实验二 · XRD 物相鉴别','石英','方解石','6801','手动复亮','未通过','自动验证'){
        if(!$body.Contains($expected)){throw "主实验报告缺少 $expected"}
    }
    foreach($md in $saved){
        $raw=[IO.File]::ReadAllText($md.FullName)
        foreach($end in '-粉末衍射谱.csv','-粉末衍射谱.svg'){
            $part=$md.BaseName+$end
            if(!$raw.Contains("($part)") -or !(Test-Path -LiteralPath (Join-Path $reports $part))){throw "主实验报告附件缺失 $part"}
        }
    }
    foreach($end in '-粉末衍射谱.csv','-粉末衍射谱.svg'){
        Copy-Item -LiteralPath (Join-Path $reports ($saved[0].BaseName+$end)) -Destination "$Evidence/主实验报告样例$end" -Force
    }
    [IO.File]::WriteAllText("$Evidence/主实验报告样例.md",$body.Replace($saved[0].BaseName,'主实验报告样例'))
    Copy-Item -LiteralPath "$profileDir/last-session.jsonl" -Destination "$Evidence/主线操作记录.jsonl" -Force
    $before=(Get-FileHash -LiteralPath "$profileDir/last-session.jsonl").Hash
    $reportFiles=Get-BraggFiles $reports
    Invoke-BraggGodot @common -Log "$Evidence/第四步直达.log" -Options ($initial+@('--','--crest'))
    $record.crest=Get-BraggStartup "$profileDir/crest-session.jsonl" -Preview
    if((Get-FileHash -LiteralPath "$profileDir/last-session.jsonl").Hash -ne $before){throw '试戴示例覆盖了个人日志'}
    Assert-BraggFiles $reportFiles (Get-BraggFiles $reports) '试戴示例影响了学生报告'
    $record.preview=Invoke-BraggGodot @common -Log "$Evidence/preview.log" -Options ($graphics+@('--','--preview','--preview-test',$Evidence)) -Summary
    if($record.preview.template -eq [bool]$Source -or $record.preview.previewEntries -ne 18 -or $record.preview.screenshots -lt 19){throw '预览测试范围不完整'}
    if((Get-FileHash -LiteralPath "$profileDir/last-session.jsonl").Hash -ne $before){throw '预览覆盖了学生日志'}
    Assert-BraggFiles $reportFiles (Get-BraggFiles $reports) '示例会话影响了学生报告'
    $events=@(Get-Content -LiteralPath "$profileDir/preview-session.jsonl" -Encoding utf8|ForEach-Object {$_|ConvertFrom-Json -Depth 30})
    $views=@($events|Where-Object type -eq 'preview')
    if($views.Count -lt 18 -or @($events|Where-Object {-not $_.example}).Count){throw '预览日志标记缺失'}
    $record.previewVisits=$views.Count
    $record.previewPreservesReportsAndSession=$true
    Copy-Item -LiteralPath "$profileDir/preview-session.jsonl" -Destination "$Evidence/预览操作记录.jsonl" -Force
    if(!$SkipTasks){
        $record.researchOutput=$Evidence
        $record.research=Invoke-BraggGodot @common -Log "$Evidence/research.log" -Options ($graphics+@('--','--research-test',$Evidence)) -Summary
        $res=$record.research
        $completed=@('d','wavelength','n','darks','unknown','scan','count')
        if($res.template -eq [bool]$Source -or $res.counts -ne 20 -or $res.samples -ne 3 -or $res.runs -ne 5 -or $res.groups -ne 9 -or
           (Compare-Object $completed @($res.completed) -CaseSensitive)){throw '七项研究任务回归范围不完整'}
        Copy-Item -LiteralPath "$profileDir/last-session.jsonl" -Destination "$Evidence/研究操作记录.jsonl" -Force
        $record.csv=Test-BraggReports -Evidence $Evidence -Reports $reports
    }
    Invoke-BraggGodot @common -Log "$Evidence/再次启动.log" -Options $initial
    $open+=Get-BraggStartup "$profileDir/last-session.jsonl"
    foreach($r in $open){
        if($r.guide -ne 'front' -or $r.on -or $r.sampleAt -ne 'rack' -or $r.door -ne 0.0){throw '重新启动未恢复开场定位、空柜及锁闭'}
    }
    $record.reopened=$open
    Assert-BraggFiles $preexisting (Get-BraggFiles $shared) '自测期间用户资料变化'
    if(Test-Path -LiteralPath "$profileDir/个人报告"){throw '自测数据写入学生目录'}
    $record.screenshots=@(Get-ChildItem -LiteralPath $Evidence -File -Filter 'Godot-*.png').Count
    $record.success=$true
    $record.fullExperience=-not [bool]$SkipTasks
    Write-BraggJson $record "$Evidence/体验复测.json"
    return $record
}

function Test-BraggReports([string]$Evidence,[string]$Reports){
    # 按实际导出的行逐次检查。停止后的记录长度不固定，禁止补点。
    $one=@(Get-ChildItem -LiteralPath $Reports -File -Filter '*-采样.csv')
    if($one.Count -ne 1){throw '没有且仅有一份研究报告数据'}
    $stem=$one[0].FullName.Substring(0,$one[0].FullName.Length-'-采样.csv'.Length)
    $copy=Join-Path $Evidence '自动验收'
    $encoding=[ordered]@{required='EFBBBF';files=[ordered]@{};passed=$false}
    $strictUtf8=[Text.UTF8Encoding]::new($false,$true)
    $normalized=[IO.File]::ReadAllText("$stem.md").Replace([IO.Path]::GetFileName($stem),'自动验收')
    if($normalized -cne [IO.File]::ReadAllText("$copy.md")){throw '报告副本内容与相对链接不一致'}
    foreach($suffix in '-粉末衍射谱.csv','-粉末衍射谱.svg','-自动对照.csv','-手动复测.csv','-采样.csv','-计数.csv'){
        $sha=(Get-FileHash -LiteralPath "$stem$suffix").Hash
        if($sha -ne (Get-FileHash -LiteralPath "$copy$suffix").Hash){throw "测试报告副本不一致 $suffix"}
        if($suffix -eq '-粉末衍射谱.svg'){continue}
        $bytes=[IO.File]::ReadAllBytes("$stem$suffix")
        $prefix=[BitConverter]::ToString($bytes,0,[math]::Min(3,$bytes.Length)).Replace('-','')
        $repeated=($bytes.Length -ge 6 -and [BitConverter]::ToString($bytes,3,3) -eq 'EF-BB-BF')
        $validUtf8=$true
        try{$null=$strictUtf8.GetCharCount($bytes)}catch{$validUtf8=$false}
        $encoding.files["自动验收$suffix"]=[ordered]@{header=$prefix;duplicateBOM=$repeated;utf8=$validUtf8;sha256=$sha
            passed=($prefix -ceq $encoding.required -and !$repeated -and $validUtf8)}
    }
    $invalid=@($encoding.files.Keys|Where-Object {!$encoding.files[$_].passed})
    $encoding.passed=($encoding.files.Count -eq 5 -and !$invalid.Count)
    Write-BraggJson $encoding "$Evidence/CSV编码验证.json"
    if(!$encoding.passed){throw "CSV 需使用含单个 EF BB BF 文件头的有效 UTF-8 编码，异常文件 $invalid"}
    $md=Get-Content -LiteralPath "$stem.md" -Raw -Encoding utf8
    foreach($caption in '实验一 · 布拉格衍射原理','实验二 · XRD 物相鉴别','多条特征峰','石英','方解石','自动标峰','主实验','手动复亮','自动对照','手动复测','两个暗点','未知样品鉴定','采样步长','计数时间','U-01','U-02','U-03'){
        if(!$md.Contains($caption)){throw "报告缺少 $caption"}
    }
    $powder=@(Import-Csv -LiteralPath "$stem-粉末衍射谱.csv" -Encoding utf8)
    if($powder.Count -ne 6801){throw '粉末采样点数错误'}
    for($i=0;$i -lt $powder.Count;$i++){
        $sample=$powder[$i]
        $mixture=.65*[double]$sample.quartz_reference+.85*[double]$sample.calcite_reference
        if([math]::Abs([double]$sample.two_theta_deg-(18.+$i*.005)) -gt 1e-8 -or [math]::Abs([double]$sample.sample_X_simulated-$mixture) -gt 1.26e-6){throw "粉末图谱角度或强度不符 $i"}
    }
    $auto=@(Import-Csv -LiteralPath "$stem-自动对照.csv" -Encoding utf8)
    $manual=@(Import-Csv -LiteralPath "$stem-手动复测.csv" -Encoding utf8)
    $grid=@(Import-Csv -LiteralPath "$stem-采样.csv" -Encoding utf8)
    $counts=@(Import-Csv -LiteralPath "$stem-计数.csv" -Encoding utf8)
    $runs=@($auto | Group-Object run)
    $grids=@($grid | Group-Object run)
    if($runs.Count -ne 9 -or $grids.Count -ne 5 -or $counts.Count -ne 20){throw '记录轮数不符'}
    $autoComplete=0
    $gridComplete=0
    $maxErr=0.
    $labels=@()
    $steps=@()
    foreach($group in ($runs+$grids)){
        $start=$group.Group[0]
        $isAuto=[bool]$start.variable
        $d=if($isAuto){[double]$start.d_nm}else{.2}
        $wavelength=if($isAuto){[double]$start.wavelength_nm}else{.154}
        $layers=[int]$start.N
        $step=if($isAuto){.01}else{[double]$start.step_theta_deg}
        $first=if($isAuto){15.}else{18.}
        $target=1+[int][math]::Round((27.-$first)/$step)
        if($start.status -eq 'done'){
            if($group.Count -ne $target){throw '完整扫描点数错误'}
            if($isAuto){
                $autoComplete+=$group.Count
                $labels+="$($start.variable)/$d/$wavelength/$layers"
            }else{
                $gridComplete+=$group.Count
                $steps+=$step
            }
        }elseif($start.status -ne 'stop' -or $group.Count -ge $target){throw '暂停后停止的数据未保留或被补点'}
        for($j=0;$j -lt $group.Count;$j++){
            $pt=$group.Group[$j]
            $theta=$first+$step*$j
            if($pt.status -ne $start.status -or [int]$pt.sample_index -ne $j -or [math]::Abs([double]$pt.theta_deg-$theta) -gt 1e-8 -or
                [math]::Abs([double]$pt.two_theta_deg-2*$theta) -gt 1e-8){throw "离散角度或状态不符 $($group.Name) $j"}
            $u=[math]::PI*2*$d*[math]::Sin([math]::PI*$theta/180)/$wavelength
            $ref=if([math]::Abs([math]::Sin($u)) -lt 1e-12){100.}else{100.*[math]::Pow([math]::Sin($layers*$u)/($layers*[math]::Sin($u)),2)}
            $maxErr=[math]::Max($maxErr,[math]::Abs([double]$pt.intensity_pct-$ref))
        }
    }
    $expected=@('d/0.2/0.154/16','d/0.24/0.154/16','wavelength/0.2/0.154/16','wavelength/0.2/0.135/16','wavelength/0.2/0.168/16',
        'n/0.2/0.154/16','n/0.2/0.154/8','n/0.2/0.154/32')
    if($autoComplete -ne 9608 -or $gridComplete -ne 1192 -or $maxErr -gt 1e-7 -or (Compare-Object $expected $labels) -or
       (Compare-Object @(.5,.1,.05,.01) $steps)){throw "对照或采样数据有误 $autoComplete $gridComplete $maxErr $labels $steps"}
    $peaks=@($manual|Where-Object peak_mark -eq '1')
    $darks=@($manual|Where-Object dark_mark -eq '1')
    if($peaks.Count -ne 1 -or $darks.Count -ne 1 -or [double]$peaks[0].intensity_pct -lt 99 -or [double]$darks[0].intensity_pct -gt .1){throw '手动复测标记不完整'}
    foreach($c in $counts){
        $dur=[double]$c.duration_s
        if(!$c.seed -or $dur -notin .1,1.,10. -or [math]::Abs([double]$c.rate_per_s-([int]$c.counts)/$dur) -gt 1e-6 -or
            [math]::Abs([double]$c.expected_counts-(10.*[double]$c.ideal_pct+10.)*$dur) -gt 1e-6){throw '计数率或期望值与记录不符'}
    }
    return [ordered]@{automaticRows=$auto.Count;automaticCompleted=$autoComplete;automaticStopped=$auto.Count-$autoComplete
        manualRows=$manual.Count;gridRows=$grid.Count;gridCompleted=$gridComplete;gridStopped=$grid.Count-$gridComplete
        counts=$counts.Count;maxErrorPercentPoints=$maxErr;powderRows=$powder.Count;csvNames=@('自动对照','手动复测','采样','计数','粉末衍射谱');encoding=$encoding}
}

function Test-BraggPackList([string]$Manifest,[string]$Project){
    $report=Get-Content -LiteralPath $Manifest -Encoding utf8 -Raw | ConvertFrom-Json
    if($report.errors.Count){throw "资源包内目录无法读取 $($report.errors)"}
    $files=@($report.files)
    $essential=@('project.binary','.godot/global_script_class_cache.cfg','.godot/uid_cache.bin','assets/OFL.txt')
    $src=Get-BraggFiles $Project -Source
    foreach($item in $src.Keys){
        switch -Regex ($item){
            '\.gd$' { $essential+="$item.remap";$essential+=$item+'c';continue }
            '\.gdshader$' { $essential+=$item;continue }
            '\.(tscn|tres)$' {
                $essential+="$item.remap"
                $export=[IO.Path]::GetFileNameWithoutExtension($item)+$(if($item.EndsWith('.tscn')){'.scn'}else{'.res'})
                $paths=@($files|Where-Object {$_ -cmatch ('^\.godot/exported/[0-9]+/export-[a-f0-9]{32}-'+[regex]::Escape($export)+'$')})
                if($paths.Count -ne 1){throw "场景或输入映射不唯一 $export"}
                $essential+=$paths[0]
                continue
            }
            '\.import$' {
                $essential+=$item
                $meta=Get-Content -LiteralPath "$Project/$item" -Raw -Encoding utf8
                if($meta -notmatch '(?m)^path="res://(\.godot/imported/[^/"]+\.(?:scn|sample|mesh|fontdata|ctex))"\r?$'){throw "无法识别导入资源 $item"}
                $essential+=$Matches[1]
                continue
            }
        }
    }
    $diff=Compare-Object $essential $files -CaseSensitive
    if($diff){throw "成品资源与当前工程允许清单不符 $($diff.InputObject)"}
    $api=@(Get-ChildItem -LiteralPath $Project -Recurse -File -Filter '*.gd' |
        Where-Object {$_.FullName -notmatch '[\\/]\.godot[\\/]'} |
        Select-String -Pattern 'HTTPRequest|HTTPClient|WebSocketPeer|StreamPeerTCP|PacketPeerUDP|ENetMultiplayerPeer|OS\.shell_open|OS\.execute|OS\.create_process|https?://(?!www\.w3\.org/2000/svg")')
    if($api.Count){throw "需要人工复核的外部依赖 $($api.Path)"}
    return [ordered]@{entryCount=$files.Count;matchesExpected=$true;extraRecords=0;networkApiMatches=$api.Count;networkDisconnected=$false}
}

function Test-BraggPack([string]$Folder,[string]$Editor,[string]$UserHome,[string]$Evidence){
    $probe=Join-Path $UserHome '空白项目'
    $null=[IO.Directory]::CreateDirectory($probe)
    'config_version=5'|Set-Content -LiteralPath "$probe/project.godot" -Encoding utf8
    $manifest=Join-Path $Evidence 'PCK.json'
    $res=Invoke-BraggGodot -Program $Editor -Log "$Evidence/PCK.log" -UserHome $UserHome -Project $probe -Summary -Options @(
        '--script',"$PSScriptRoot/成品资源清单.gd",'--',"$Folder/Windows成品/BraggLab.pck",$manifest)
    $pack=Test-BraggPackList -Manifest $manifest -Project "$Folder/工程"
    if($pack.entryCount -ne $res.checks){throw 'PCK 清单与枚举结果不一致'}
    Write-BraggJson $pack "$Evidence/资源包验证.json"
}

# 图览直接取自本次 Windows 程序的渲染结果。浏览器检查读取的是独立解压后的那一份。
function New-BraggGallery([string]$Folder,[string]$Evidence){
    $python=$env:BRAGG_PYTHON
    if(!$python){$python=Join-Path $PSHOME '../../python/python.exe'}
    if(!(Test-Path -LiteralPath $python -PathType Leaf)){$python=(Get-Command python.exe -ErrorAction Stop).Source}
    $opts=@('-X','utf8',"$PSScriptRoot/生成主线图览.py",'--source',"$Evidence/Windows成品",'--output',"$Evidence/主线图览")
    $r=Invoke-BraggProcess -Program $python -Directory $BraggRoot -Options $opts -UserHome "$Folder/取图环境" -Seconds 180
    if($r.code -ne 0){throw "图览生成失败 $($r.text)"}
    $null=[IO.Directory]::CreateDirectory("$Folder/电脑验收/主线图览")
    Copy-Item -LiteralPath "$Evidence/主线图览/index.html" -Destination "$Folder/$BraggGallery"
    Write-Host "图览 $($r.text)"
}
function Test-BraggGallery([string]$Folder,[string]$Evidence,[string]$Scratch){
    $nodeRoot=Join-Path $PSHOME '../../node'
    $node=Join-Path $nodeRoot 'bin/node.exe'
    if(!(Test-Path -LiteralPath $node -PathType Leaf)){$node=(Get-Command node.exe -ErrorAction Stop).Source}
    $vars=@{}
    if(Test-Path -LiteralPath "$nodeRoot/node_modules/playwright/package.json"){$vars.NODE_PATH=(Resolve-Path -LiteralPath "$nodeRoot/node_modules").Path}
    $dir=Join-Path $Evidence '主线图览'
    $options=@("$PSScriptRoot/主线图览验收.cjs",$dir,"$Folder/$BraggGallery")
    $r=Invoke-BraggProcess -Program $node -Directory $Folder -Options $options -UserHome "$Scratch/图览回放" -EnvVars $vars -Seconds 160
    if($r.code -ne 0){throw "独立图览复测失败 $($r.text)"}
    $v=Get-Content -LiteralPath "$dir/图览验收.json" -Raw -Encoding utf8|ConvertFrom-Json
    if(!$v.success -or !$v.offline -or $v.version -ne '1.8.1' -or $v.images -ne 67 -or $v.chapters -ne 8 -or $v.overheadSwitches -ne 18 -or $v.viewports.Count -ne 6 -or $v.external.Count -or $v.errors.Count){throw '图览内容、操作或离线回放验证不完整'}
    Write-Host "解压图览通过 $($v.images) 幅图片、$($v.viewports.Count) 种尺寸的离线验证。"
    return $v
}

function New-BraggDistribution([string]$Folder,[string]$BraggZip,[string]$Evidence,[switch]$RequireDemo){
    $hashes=[ordered]@{}
    $hasDemo=Test-BraggDemoFolder -Folder $BraggRoot -RequireDemo:$RequireDemo
    $included=if($hasDemo){$BraggIncluded}else{$BraggCore}
    Copy-BraggSelected $BraggRoot $Folder $BraggGuides
    if($hasDemo){
        Copy-BraggSelected $BraggRoot $Folder $BraggDemo
        New-BraggGallery $Folder $Evidence
    }
    else{Write-Host '无演示三件套，仅构建主体体验包。可从开发目录补入或重新录制后再次打包。'}
    Copy-Item -LiteralPath "$PSScriptRoot/体验包首读.txt" -Destination "$Folder/00-先读我.txt" -Force
    foreach($name in $included){
        if((Get-Item -LiteralPath "$Folder/$name").Length -lt 30){throw "发布附件为空 $name"}
        $hashes[$name]=(Get-FileHash -LiteralPath "$Folder/$name").Hash
    }
    $manifest=Join-Path $Folder 'SHA256SUMS.txt'
    $hashes.Keys | ForEach-Object {"$($hashes[$_])  $_"} | Set-Content -LiteralPath $manifest -Encoding utf8
    $hashes['SHA256SUMS.txt']=(Get-FileHash -LiteralPath $manifest).Hash
    $archive=[IO.Compression.ZipFile]::Open($BraggZip,[IO.Compression.ZipArchiveMode]::Create,[Text.Encoding]::UTF8)
    try{
        foreach($key in $hashes.Keys){
            $level=if($key.EndsWith('.mp4')){[IO.Compression.CompressionLevel]::NoCompression}else{[IO.Compression.CompressionLevel]::Optimal}
            $null=[IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive,"$Folder/$key",$key,$level)
        }
    }finally{$archive.Dispose()}
    $index=[ordered]@{version='1.8.1';file=[IO.Path]::GetFileName($BraggZip);archiveSHA256=(Get-FileHash -LiteralPath $BraggZip).Hash
        bytes=(Get-Item -LiteralPath $BraggZip).Length;hasDemo=$hasDemo;entries=$hashes}
    Write-BraggJson $index "$Evidence/体验包清单.json"
    Write-Host "已生成暂存体验包，含 $($hashes.Count) 个文件。"
}

function Test-BraggDemonstration([string]$Folder,[string]$Scratch,[string]$Evidence,[switch]$MetadataOnly){
    # 仅开发机验收使用 Node 和 Playwright。解压包内的网页直接用本机浏览器打开。
    $nodeRoot=Join-Path $PSHOME '../../node'
    $node=Join-Path $nodeRoot 'bin/node.exe'
    if(!(Test-Path -LiteralPath $node -PathType Leaf)){$node=(Get-Command node.exe -ErrorAction Stop).Source}
    $vars=@{}
    $modules=Join-Path $nodeRoot 'node_modules'
    if(Test-Path -LiteralPath "$modules/playwright/package.json"){$vars.NODE_PATH=(Resolve-Path -LiteralPath $modules).Path}
    $null=[IO.Directory]::CreateDirectory($Evidence)
    $report=Join-Path $Evidence '离线演示验证.json'
    $options=@("$PSScriptRoot/离线演示.cjs",(Join-Path $Folder '电脑验收'),$report)
    if($MetadataOnly){$options+='--metadata-only'}
    $r=Invoke-BraggProcess -Program $node -Directory $Folder -Options $options -UserHome "$Scratch/演示回放" -EnvVars $vars -Seconds 150
    if($r.code -ne 0){throw "离线演示验证失败 $($r.text)"}
    $demo=Get-Content -LiteralPath $report -Encoding utf8 -Raw | ConvertFrom-Json
    if(!$demo.success -or $demo.version -ne '1.8.1' -or $demo.chapters.Count -ne 5 -or $demo.cues -ne 22 -or
       (!$MetadataOnly -and (!$demo.offlineBrowser -or !$demo.overheadPreviewPaused -or $demo.framesDecoded -ne 5 -or $demo.seeks -ne 22 -or $demo.externalRequests.Count))){throw '演示章节、字幕或离线回放验证不完整'}
    Write-Host "演示通过 $($demo.chapters.Count) 章，$($demo.cues) 条字幕，实际逐章解码 $($demo.framesDecoded) 章。"
    return $demo
}

function Test-BraggDistribution([string]$BraggZip,[string]$IndexFile,[string]$Scratch,[string]$Evidence,[switch]$RequireDemo){
    $index=Get-Content -LiteralPath $IndexFile -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable
    if($index.version -ne '1.8.1' -or (Get-FileHash -LiteralPath $BraggZip).Hash -ne $index.archiveSHA256 -or
        (Get-Item -LiteralPath $BraggZip).Length -ne $index.bytes){throw 'ZIP 文件与发布记录不符'}
    $dest=Join-Path $Scratch '独立体验 空目录'
    $files=Expand-BraggChecked -Archive $BraggZip -Destination $dest
    Assert-BraggFiles $index.entries $files 'ZIP 条目校验'
    $hasDemo=Test-BraggDemoSet -Names $files.Keys -RequireDemo:$RequireDemo
    if($hasDemo -ne [bool]$index.hasDemo){throw '演示文件与打包清单不符'}
    $included=if($hasDemo){$BraggIncluded}else{$BraggCore}
    $list=[ordered]@{}
    foreach($line in (Get-Content -LiteralPath "$dest/SHA256SUMS.txt" -Encoding utf8)){
        if($line -cnotmatch '^([A-F0-9]{64})  (.+)$' -or $Matches[2] -cnotin $included -or $list.Contains($Matches[2]) -or
            $files[$Matches[2]] -cne $Matches[1]){throw "内置清单有误 $line"}
        $list[$Matches[2]]=$Matches[1]
    }
    if($list.Count -ne $included.Count){throw '内置清单不完整'}
    $before=Get-BraggFiles "$dest/试戴记录"
    if($before.Count -ne 1 -or !$before.Contains('真人试戴与反馈表.md')){throw '存在非交付的用户记录'}
    $demo=$null
    if($hasDemo){
        $play=Test-BraggDemonstration -Folder $dest -Scratch $Scratch -Evidence $Evidence
        $gallery=Test-BraggGallery -Folder $dest -Evidence (Split-Path -Parent $Evidence) -Scratch $Scratch
        $demo=[ordered]@{galleryImages=$gallery.images;gallerySizes=$gallery.viewports.Count;browser=$play.browser;offlineBrowser=$play.offlineBrowser;chapters=$play.framesDecoded;cues=$play.cues;seconds=$play.seconds;externalRequests=$play.externalRequests.Count}
    }
    Test-BraggLaunchers -Folder $dest -UserHome "$Scratch/解压入口" -Evidence $Evidence -RuntimeOnly
    $checks=Test-BraggExperience -Folder $dest -UserHome "$Scratch/解压体验" -Evidence $Evidence
    foreach($file in $files.Keys){
        if((Get-FileHash -LiteralPath "$dest/$file").Hash -ne $files[$file]){throw "运行改变了原始文件 $file"}
    }
    $extra=@((Get-BraggFiles $dest).Keys |Where-Object {$_ -cnotin $files.Keys})
    if($extra.Count -ne 2 -or @($extra|Where-Object {$_ -notmatch '^试戴记录/Godot-[0-9T-]+\.jsonl$'}).Count){throw "运行中产生意外文件 $extra"}
    $fallback=@(foreach($name in $extra){
        $start=@(Get-Content -LiteralPath "$dest/$name" -Encoding utf8|ForEach-Object {$_|ConvertFrom-Json}|Where-Object type -eq 'startup')
        Get-BraggStartup "$dest/$name" -Preview:([bool]$start[0].example) -Fallback
    })
    if(@($fallback | Where-Object example).Count -ne 1){throw '完整与试戴入口标识不符'}
    $proof=[ordered]@{version='1.8.1';utc=[datetime]::UtcNow.ToString('o');verifiedFiles=$files.Count;embeddedHashes=$list.Count
        archiveSHA256=$index.archiveSHA256;launchers=@(1,2,6,7,8);xrForcedOff=$true;fallback=$fallback
        startupDataIncluded=$false;newRuntimeFiles=$extra;independentEXE=$true;networkDisconnected=$false
        hasDemo=$hasDemo;demo=$demo
        mainChecks=$checks.main.checks;previewChecks=$checks.preview.checks;researchChecks=$checks.research.checks;csv=$checks.csv;success=$true}
    Write-BraggJson $proof "$Evidence/独立解压验收.json"
    return $proof
}
