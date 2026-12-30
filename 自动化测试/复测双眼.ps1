#requires -Version 7.0
# 在一次性工程副本中模拟两台眼相机，不接入系统 OpenXR。
# -AllHeights 依次检查三组眼高和瞳距。-Controllers 增加模拟手柄走查。
# -Explore 在中等眼高的两实验后继续七项探索。-RealTime 按原时长播放演示。
[CmdletBinding()]
param([string]$GodotExe,[switch]$AllHeights,[switch]$Controllers,[switch]$Explore,[switch]$RealTime)
$ErrorActionPreference='Stop'
. "$PSScriptRoot/发布工具.ps1"
$engine=Get-BraggEngine $GodotExe
$tag=(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,4)
$dest=Join-Path $BraggRoot "电脑验收/双眼复测-$tag"
$null=[IO.Directory]::CreateDirectory($dest)
$work=New-BraggScratch
try{
    Test-BraggSources $BraggRoot
    $project="$work/工程"
    $src=Get-BraggFiles "$BraggRoot/工程" -Source
    Write-BraggJson $src "$dest/原始清单.json"
    Copy-BraggSelected "$BraggRoot/工程" $project $src.Keys
    Assert-BraggFiles $src (Get-BraggFiles $project -Source) '模拟前的副本'
    $cfg="$project/project.godot"
    $settings=[IO.File]::ReadAllText($cfg)
    if(!$settings.Contains('openxr/enabled=true') -or !$settings.Contains('config/custom_user_dir_name="BraggLabPCVR_v181"')){throw '需要检查当前版本的 OpenXR 和用户目录设置'}
    $settings=$settings.Replace('openxr/enabled=true','openxr/enabled=false').Replace('BraggLabPCVR_v181','BraggLabPCVR_v181_OfflineEyes')
    [IO.File]::WriteAllText($cfg,$settings,[Text.UTF8Encoding]::new($false))
    Copy-Item -LiteralPath "$PSScriptRoot/godot-stereo.gd" -Destination "$project/LocalStereoBase.gd"
    $common=@{Program=$engine;Project=$project;UserHome="$work/私有数据";Seconds=300}
    Invoke-BraggGodot @common -Options @('--import') -Log "$dest/导入.log" -AllowLegacyObj
    $render=@('--rendering-method','mobile','--no-focus','--position','-4800,-2400','--audio-driver','Dummy','--script')
    $trials=[ordered]@{'1.60'=64}
    if($AllHeights){$trials['1.45']=58;$trials['1.80']=72}
    $coverage=[ordered]@{}
    $staticNames=@('01-开门','02-测量','03-两列波','04-拼出方程','05-波长拉伸','06-同时出发与重新对齐','07-半程相消','08-第二层与第十层','09-八组合成','10-手动复亮',
        '11-实验一小结','12-实验一原理','13-装入石英','14-石英扫描','15-方解石扫描','16-样品 X 扫描','17-三谱对照','18-独立判断','19-鉴别证据','20-双实验报告')
    $captureNames=@('装入样品 A','00-晶面之间','拼出方程','波长拉伸','同时出发与重新对齐','半程相消','第二层与第十层','八组合成','复亮',
        '装入石英','石英扫描','装入方解石','方解石扫描','装入样品 X','样品 X 扫描','三谱对照','鉴别证据','个人报告')
    $buttons=@('peak','dark','screenSite','beginRestore','result','nextSummary','startPowder','powderStart','powderContinue','powderQuartz','powderCalcite','powderSubmit','powderReport','saveReport')
    foreach($height in $trials.Keys){
        $outside=$height -ne '1.60'
        $folder=if($outside){"$dest/眼高-$height"}else{$dest}
        $null=[IO.Directory]::CreateDirectory($folder)
        $flags=@('--simulate','--simulated-stereo',"--eye-height=$height","--ipd-mm=$($trials[$height])")
        $opt=$render+@("$PSScriptRoot/佩戴视角.gd",'--',$folder)+$flags
        Invoke-BraggGodot @common -Options $opt -Log "$folder/双眼模拟.log" -Graphics
        $r=Get-Content -LiteralPath "$folder/双眼结果.json" -Raw -Encoding utf8|ConvertFrom-Json -Depth 60
        $images=@(Get-ChildItem -LiteralPath $folder -Filter '*.jpg' -File|Where-Object Length -gt 0)
        $views=0
        if(($r.cases.name -join '|') -cne ($staticNames -join '|')){throw "静态场景缺失或顺序错误 $height"}
        foreach($scene in $r.cases){
            if($scene.overlaps.Count){throw "模型相交 $($scene.name)"}
            $aims=switch($scene.step){
                'open' {'正视,右板'}
                'path' {'正视,右转3度,右板'}
                'sweep' {if($scene.phase -eq 'turn'){'正视,右板'}elseif($scene.phase -eq 'opposed'){'正视,左看波谷,右板'}else{'正视,右看两峰,右板'}}
                'cancelled' {'正视,左看波谷,右板'}
                'restore' {'正视,双轮,右板'}
                default {'正视,右板,左板'}
            }
            if(($scene.views.aim -join ',') -cne $aims){throw "视线覆盖错误 $($scene.name)"}
            if($scene.step -in 'sweep','cancelled','restore'){
                if($scene.crestCoverage.Count -ne 2 -or @($scene.crestCoverage|Where-Object {$_.unseen.Count}).Count){throw "逐眼观察未覆盖全部实际波峰 $($scene.name)"}
                foreach($idx in 0..1){
                    if($scene.views[-1].eyes[$idx].右板.unblocked -ne 1681){throw "右板有外部遮挡 $($scene.name)"}
                    if($scene.phase -eq 'turn'){
                        $eye=$scene.crestCoverage[$idx]
                        if($scene.views[0].eyes[$idx].光屏 -or $eye.total -ne 16 -or $eye.unseen.Count -or $eye.edgePx -le 50 -or $eye.minPitchPx -le 20 -or $eye.layer2to10Px -le 20){throw "俯视光路或波峰覆盖不完整 $($scene.name)"}
                    }elseif($scene.views[0].eyes[$idx].光屏.unblocked -ne 1681){throw "前屏有外部遮挡 $($scene.name)"}
                }
            }
            foreach($view in $scene.views){
                $views++
                if($view.eyes.Count -ne 2 -or !($images.Name -ccontains "$($scene.name)-$($view.aim).jpg")){throw "双眼或截图缺失 $($scene.name) $($view.aim)"}
            }
        }
        if($r.systemXR -ne $false -or $r.pixelsPerSide -ne 2160 -or $r.checks -lt 1000 -or $r.failed.Count -or $images.Count -ne $views -or
            $r.eyeCounts[0] -ne $r.eyeCounts[1] -or $r.capturedPairs -ne $r.eyeCounts[0] -or $r.capturedPairs -lt 2*$views){throw '双眼覆盖不完整或存在失败'}
        $restore=$r.cases[9]
        foreach($surface in '光屏','右板'){
            $clearance=$restore.views[0].wheelClearance.$surface
            if($clearance.Count -ne 2 -or @($clearance|Where-Object { $_.blocked -ne 0 -or $_.raysChecked -ne 3362 }).Count){throw "手轮遮挡或视线采样不足 $surface $height"}
        }
        if([math]::Abs($r.heightM-[double]$height) -gt .0001 -or [math]::Abs($r.ipdMM-$trials[$height]) -gt .001){throw "眼高或瞳距不一致 $height"}
        $coverage[$height]=[ordered]@{ipdMM=$r.ipdMM;staticChecks=$r.checks;staticScenes=$r.cases.Count;imagePairs=$views;wheelClearance=$restore.views[0].wheelClearance;restoreCrests=$restore.crestCoverage;overheadCrests=$r.cases[6].crestCoverage}
        Write-Host "眼高 $height 米，静态双眼检查通过 $($r.checks) 项，共 $views 对图片。"
        if($Controllers -or $Explore){
            $hands="$folder/手柄"
            $null=[IO.Directory]::CreateDirectory($hands)
            $extra=@('--quick','--compact','--eye-size=1440')
            if(!$RealTime){$extra+='--clock-scale=6'}
            if($outside){$extra+=@('--journey-only','--skip')}
            elseif($Explore){$extra+='--tasks'}
            $opt=$render+@("$PSScriptRoot/双眼操作.gd",'--',$hands)+$flags+$extra
            $common.Seconds=600
            Invoke-BraggGodot @common -Options $opt -Log "$hands/运行.log" -Graphics
            $run=Get-Content -LiteralPath "$hands/godot-stereo.json" -Raw -Encoding utf8|ConvertFrom-Json -Depth 64
            if($run.failed.Count -or $run.checks -lt 500 -or $run.eyeCounts[0] -lt 100 -or $run.eyeCounts[0] -ne $run.eyeCounts[1] -or $run.frames -ne $run.eyeCounts[0] -or
                $run.eyePixels -ne 1440 -or [math]::Abs($run.headHeight-[double]$height) -gt .0001 -or [math]::Abs(1000*$run.ipd-$trials[$height]) -gt .001){throw "操作双眼渲染或断言不完整 $height"}
            if(($run.captures.name -join '|') -cne ($captureNames -join '|')){throw "操作截图缺失或顺序错误 $height"}
            foreach($tag in $captureNames){
                if(!(Get-Item -LiteralPath "$hands/Godot-$tag.png").Length){throw "缺少操作截图 $height $tag"}
            }
            foreach($id in $buttons){
                if($id -cnotin $run.buttons){throw "缺少手柄操作 $height $id"}
            }
            $powder=$run.evidence.powder
            if($powder.points -ne 6801 -or $powder.scans.Count -ne 3 -or ($powder.identified -join ',') -cne '石英,方解石' -or
                $powder.found.Count -ne 2 -or $powder.quartz.Count -ne 2 -or !$powder.submissions[-1].ok -or
                $run.evidence.safetyCount -ne 4 -or $run.record.main.intensity -lt 99){throw "两个实验未完成 $height"}
            if(!$outside -and ($powder.submissions.Count -ne 2 -or $powder.submissions[0].ok)){throw '缺少漏选后重新提交记录'}
            foreach($j in 0..2){
                $scan=$powder.scans[$j]
                if($scan.sample -cne @('石英','方解石','X')[$j] -or $scan.rack -ne @(1,2,0)[$j] -or $scan.points -ne 6801 -or
                    $scan.seconds -ne 15 -or $scan.interruptions -ne 0 -or $scan.peaks.Count -ne @(5,7,11)[$j]){throw "粉末扫描记录不符 $height 第 $($j+1) 轮"}
            }
            foreach($part in '.md','-粉末衍射谱.svg','-粉末衍射谱.csv'){
                if(!(Test-Path -LiteralPath "$hands/双手模拟主实验$part" -PathType Leaf)){throw "缺少报告证据 $height $part"}
            }
            if($Explore -and !$outside -and $run.record.exploration.codes.Count -ne 7){throw '七项自由探索未完成'}
            $coverage[$height].controllerChecks=$run.checks
            $coverage[$height].controllerImages=$run.captures.Count
            $coverage[$height].safetyCount=$run.evidence.safetyCount
            $coverage[$height].powderScans=$powder.scans
            $coverage[$height].explorationCodes=@($run.record.exploration.codes | Where-Object {$_})
            $coverage[$height].renderedPairs=$run.frames
            $coverage[$height].clockScale=$run.clockScale
            Write-Host "眼高 $height 米，模拟手柄检查通过 $($run.checks) 项。"
        }
    }
    Assert-BraggFiles $src (Get-BraggFiles "$BraggRoot/工程" -Source) '模拟期间正式工程'
    Write-BraggJson $coverage "$dest/双眼验收汇总.json"
    Write-Host "双眼复测完成，未接入系统 OpenXR。结果 $dest"
}finally{Remove-BraggScratch $work}
