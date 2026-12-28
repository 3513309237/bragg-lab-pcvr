#requires -Version 7.0
# 默认只在临时目录完整导出和复测。-Publish 才能更新正式 EXE、PCK 和 ZIP。
[CmdletBinding()]
param([string]$GodotExe,[switch]$Publish,[switch]$ExerciseZip,[switch]$RequireDemo)
$ErrorActionPreference='Stop'
. "$PSScriptRoot/发布工具.ps1"
$editor=Get-BraggEngine $GodotExe
$parent=Join-Path $BraggRoot '电脑验收/成品复测'
$tag=($(if($Publish){'正式'}else{'隔离预演'})+'-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,4))
$evidence=if($Publish){Join-Path $parent $tag}else{Join-Path $parent "预演记录/$tag"}
$null=[IO.Directory]::CreateDirectory($evidence)
$archive='晶面之间-V1.9-Windows.zip'
$built=@('Windows成品/BraggLab.exe','Windows成品/BraggLab.pck',$archive)
$summary=[ordered]@{version='1.9';utc=[datetime]::UtcNow.ToString('o');status='running';published=$false;evidence=$tag}
$zipRequested=$Publish -or $ExerciseZip -or $RequireDemo
$work=New-BraggScratch
$stage=Join-Path $work '程序与源码'
try{
    if($zipRequested){
        $summary.hasDemo=Test-BraggDemoFolder -Folder $BraggRoot -RequireDemo:$RequireDemo
        foreach($path in ($BraggGuides+@('自动化测试/体验包首读.txt'))){
            if(!(Test-Path -LiteralPath "$BraggRoot/$path" -PathType Leaf)){throw "打包前缺少 $path"}
        }
    }
    Export-BraggWork -Folder $stage -Editor $editor -UserHome "$work/导入用户" -Evidence $evidence
    Test-BraggPack -Folder $stage -Editor $editor -UserHome "$work/空白检查工程" -Evidence $evidence
    Test-BraggLaunchers -Folder $stage -Editor $editor -UserHome "$work/入口用户" -Evidence "$evidence/八个入口"
    $app=Test-BraggExperience -Folder $stage -UserHome "$work/正式程序" -Evidence "$evidence/Windows成品"
    $summary.mainChecks=$app.main.checks
    $summary.previewChecks=$app.preview.checks
    $summary.previewEntries=$app.preview.previewEntries
    $summary.csv=$app.csv
    $summary.resourcePack=Get-Content -LiteralPath "$evidence/资源包验证.json" -Raw -Encoding utf8|ConvertFrom-Json
    $summary.entries=8
    $summary.xrForcedOff=$true
    if($zipRequested){
        $zip=Join-Path $work $archive
        New-BraggDistribution -Folder $stage -BraggZip $zip -Evidence $evidence -RequireDemo:$RequireDemo
        $summary.unpacked=Test-BraggDistribution -BraggZip $zip -IndexFile "$evidence/体验包清单.json" -Scratch $work -Evidence "$evidence/独立解压" -RequireDemo:$RequireDemo
        if($summary.unpacked.hasDemo -ne $summary.hasDemo){throw '复测期间演示资源发生变化'}
        $summary.archiveSHA256=$summary.unpacked.archiveSHA256
    }
    $src=Get-Content -LiteralPath "$evidence/导出源码清单.json" -Raw -Encoding utf8|ConvertFrom-Json -AsHashtable
    $attachments=Get-Content -LiteralPath "$evidence/导出附件清单.json" -Raw -Encoding utf8|ConvertFrom-Json -AsHashtable
    $windows=Get-Content -LiteralPath "$evidence/导出成品清单.json" -Raw -Encoding utf8|ConvertFrom-Json -AsHashtable
    Assert-BraggFiles $src (Get-BraggFiles "$stage/工程" -Source) '导出副本复测后'
    Assert-BraggFiles $windows (Get-BraggFiles "$stage/Windows成品") '暂存成品复测后'
    $summary.inputFiles=$src.Count
    if($Publish){
        # 仅在复测结束、正式源码和打包附件都未改动时写入。旧版文件先备份到本次发布证据目录。
        Assert-BraggFiles $src (Get-BraggFiles "$BraggRoot/工程" -Source) '等待复测期间当前工程'
        $index=Get-Content -LiteralPath "$evidence/体验包清单.json" -Raw -Encoding utf8|ConvertFrom-Json -AsHashtable
        foreach($key in $attachments.Keys){
            if((Get-FileHash -LiteralPath "$BraggRoot/$key").Hash -ne $attachments[$key]){throw "导出后入口或许可发生变化 $key"}
        }
        if((Test-BraggDemoFolder -Folder $BraggRoot -RequireDemo:$RequireDemo) -ne $summary.hasDemo){throw '打包后演示资源发生变化'}
        if($summary.hasDemo){
            $built+=@($BraggGallery)
            $null=[IO.Directory]::CreateDirectory("$BraggRoot/电脑验收/主线图览")
        }
        $included=if($summary.hasDemo){$BraggIncluded}else{$BraggCore}
        foreach($name in $included){
            $current=if($name -in $built){"$stage/$name"}elseif($name -eq '00-先读我.txt'){"$PSScriptRoot/体验包首读.txt"}else{"$BraggRoot/$name"}
            if((Get-FileHash -LiteralPath $current).Hash -ne $index.entries[$name]){throw "打包后附件发生变化 $name"}
        }
        $old=@($built|Where-Object {Test-Path -LiteralPath "$BraggRoot/$_" -PathType Leaf})
        $back=Join-Path $evidence '发布前备份'
        if($old.Count){
            Copy-BraggSelected $BraggRoot $back $old
            foreach($name in $old){
                if((Get-FileHash -LiteralPath "$back/$name").Hash -ne (Get-FileHash -LiteralPath "$BraggRoot/$name").Hash){throw "旧成品备份不符 $name"}
            }
        }
        $pending=@{}
        $placed=@()
        try{
            foreach($name in $built){
                $source=if($name -eq $archive){$zip}else{"$stage/$name"}
                $temp="$BraggRoot/$name.$tag.new"
                if(Test-Path -LiteralPath $temp){throw "发布临时文件冲突 $temp"}
                $pending[$name]=$temp
                [IO.File]::Copy($source,$temp,$false)
                $hash=if($name -eq $archive){$summary.archiveSHA256}else{$index.entries[$name]}
                if((Get-FileHash -LiteralPath $temp).Hash -ne $hash){throw "发布复制失败 $name"}
            }
            foreach($name in $built){
                [IO.File]::Move($pending[$name],"$BraggRoot/$name",$true)
                $placed+=$name
            }
            Assert-BraggFiles $windows (Get-BraggFiles "$BraggRoot/Windows成品") '最终 Windows 成品'
            if((Get-FileHash -LiteralPath "$BraggRoot/$archive").Hash -ne $summary.archiveSHA256){throw '最终压缩包哈希不符'}
            if($summary.hasDemo){
                foreach($name in '截图清单.json','图览验收.json'){
                    Copy-Item -LiteralPath "$evidence/主线图览/$name" -Destination "$BraggRoot/电脑验收/主线图览/$name" -Force
                }
            }
            $summary.published=$true
        }catch{
            foreach($name in $placed){
                if($name -in $old){[IO.File]::Copy("$back/$name","$BraggRoot/$name",$true)}
                else{[IO.File]::Move("$BraggRoot/$name",$pending[$name],$false)}
            }
            throw
        }finally{
            foreach($path in $pending.Values){
                if(Test-Path -LiteralPath $path -PathType Leaf){Remove-Item -LiteralPath $path -Force}
            }
        }
    }else{
        # 预演期间允许其他协作者继续编辑。该字段标明哪一份证据仍对应当前工程。
        $summary.matchesCurrentSource=$true
        try{Assert-BraggFiles $src (Get-BraggFiles "$BraggRoot/工程" -Source) '预演期间源码'}catch{$summary.matchesCurrentSource=$false}
    }
    $summary.status='passed'
    $summary.finishedUTC=[datetime]::UtcNow.ToString('o')
    if($Publish){
        Write-BraggJson $summary "$parent/正式发布.json"
        Write-Host "已交付 $archive，SHA-256 $($summary.archiveSHA256)"
    }else{Write-Host '仅完成隔离预演，未覆盖任何正式成品。'}
    Write-Host "结果 $evidence"
}catch{
    $summary.status='failed'
    $summary.error=$_.Exception.Message
    $summary.trace=$_.ScriptStackTrace
    throw
}finally{
    Write-BraggJson $summary "$evidence/执行结果.json"
    Remove-BraggScratch $work
}
