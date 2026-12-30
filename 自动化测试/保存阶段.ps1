#requires -Version 7.0
# 从当前开发目录建立源码快照。先在空白路径解压测试，再放入历史版本。
[CmdletBinding()]
param(
    [ValidatePattern('^V1\.8\.1(?:-[A-Za-z0-9_-]+)?$')][string]$Version='V1.8.1',
    [string]$GodotExe,
    [switch]$VerifyOnly
)
$ErrorActionPreference='Stop'
. "$PSScriptRoot/发布工具.ps1"
$engine=Get-BraggEngine $GodotExe
$archive=Join-Path $BraggRoot "历史版本/$Version-工程.zip"
$proof=Join-Path $BraggRoot '电脑验收/快照验证'
if((Test-Path -LiteralPath $archive) -and !$VerifyOnly){throw "保留已有快照。复核请用 -VerifyOnly，另存请加版本后缀 $archive"}
if($VerifyOnly -and !(Test-Path -LiteralPath $archive -PathType Leaf)){throw "找不到快照 $archive"}
$tag=(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,6)
$logs=Join-Path $proof "$Version-$tag"
$null=[IO.Directory]::CreateDirectory($logs)
$receipt=[ordered]@{version=$Version;status='running';startedUTC=[datetime]::UtcNow.ToString('o');evidence="$Version-$tag";xr='off';verifyOnly=[bool]$VerifyOnly;publishedSourceMatch=$false}
$work=New-BraggScratch
try{
    Test-BraggSources $BraggRoot
    $src=Get-BraggFiles "$BraggRoot/工程" -Source
    $expected=[ordered]@{}
    foreach($n in $src.Keys){$expected["工程/$n"]=$src[$n]}
    $tests=@(
        '发布工具.ps1','发布Windows.ps1','保存阶段.ps1','回归验收.ps1','复测双眼.ps1',
        '启动源码.cmd','源码必需文件.txt','体验包首读.txt','说明.md','源码包首读.md',
        '成品资源清单.gd','主线物理与流程.gd','数值验收.gd','预览会话.gd','柜门助滑.gd',
        '仪器联锁.gd','交互联锁复盘.gd','桌面互斥复盘.gd','研究断电续测.gd','关机顺序.gd',
        '机械验收.gd','手柄主线.gd','波形联动.gd','空间联测.gd','传送与重开.gd',
        '双眼视域.gd','看板避让.gd','自动对照验收.gd','研究报告验收.gd','研究物理回归.gd',
        '研究流程验收.gd','研究看板验收.gd','研究操作区验收.gd','研究中断与重入.gd','稳定性.gd',
        'godot-stereo.gd','佩戴视角.gd','重放计数.gd','研究导出复核.py','自动对照复核.py',
        '数据交叉复核.py','报告异常样本.py','定位序列.json','四幕直达.gd','布拉格立体.gd',
        '布拉格探索.gd','四幕空间.gd','四幕双眼.gd','双实验报告验收.gd','粉末联锁回归.gd',
        '粉末读谱画面.gd','粉末物相验收.gd','粉末参考曲线.csv','定位倍率.gd','穿光入晶.gd',
        '双眼操作.gd','双眼校准存取.gd','四幕导览.py','离线演示.cjs','光路取景.gd',
        '生成主线图览.py','主线图览验收.cjs'
    )
    $models=@('晶面之间-科研实验室.blend','建模.py','模型清单.json','导出所选组件.py','验证轴心.py','合成音效.py')
    $extra=$BraggCommands+$BraggGuides+@('Windows成品/Godot-LICENSE.txt','Windows成品/OFL.txt')+
        @($tests|ForEach-Object {"自动化测试/$_"})+@($models|ForEach-Object {"Blender源文件/$_"})
    foreach($name in $extra){
        $item=Get-Item -LiteralPath "$BraggRoot/$name" -Force
        if(!$item.Length -or $item.LinkType){throw "快照附加文件不正确 $name"}
        $expected[$name]=(Get-FileHash -LiteralPath $item.FullName).Hash
    }
    $expected['00-从这里开始.md']=$expected['自动化测试/源码包首读.md']
    # 拒绝把填写过的反馈表当作模板归档。
    if($expected['试戴记录/真人试戴与反馈表.md'] -cne '57B175F0454E1A30038480373ECF0B3E8F3E4B4D0032B288363B19647BBC2063'){throw '反馈表已变化，请使用空白模板，个人记录请另存'}
    if($Version -eq 'V1.8.1'){
        $publication=Get-Content -LiteralPath "$BraggRoot/电脑验收/成品复测/正式发布.json" -Raw|ConvertFrom-Json
        if(!$publication.published -or $publication.version -ne '1.8.1' -or $publication.status -ne 'passed' -or $publication.evidence -notmatch '^正式-\d{8}-\d{6}-[0-9a-f]{4}$'){throw '缺少对应版本的正式发布记录'}
        $release="$BraggRoot/电脑验收/成品复测/$($publication.evidence)"
        $released=Get-Content -LiteralPath "$release/导出源码清单.json" -Raw|ConvertFrom-Json -AsHashtable
        Assert-BraggFiles $released $src '正式成品和归档输入'
        $attached=Get-Content -LiteralPath "$release/导出附件清单.json" -Raw|ConvertFrom-Json -AsHashtable
        foreach($name in $attached.Keys){if($expected[$name] -cne $attached[$name]){throw "发布附件不一致 $name"}}
        $index=Get-Content -LiteralPath "$release/体验包清单.json" -Raw|ConvertFrom-Json -AsHashtable
        foreach($name in $BraggGuides){if($expected[$name] -cne $index.entries[$name]){throw "体验资料与发布版不一致 $name"}}
        if($index.entries['00-先读我.txt'] -cne $expected['自动化测试/体验包首读.txt']){throw '首读与发布版不一致'}
        if((Get-FileHash -LiteralPath "$BraggRoot/晶面之间-V1.8.1-Windows.zip").Hash -cne $publication.archiveSHA256){throw '正式体验包校验不符'}
        $receipt.publishedSourceMatch=$true
        $receipt.release=$publication.evidence
        $receipt.windowsArchiveSHA256=$publication.archiveSHA256
    }
    Write-BraggJson $expected "$logs/文件清单.json"
    $candidate=if($VerifyOnly){$archive}else{"$work/待验证.zip"}
    if(!$VerifyOnly){
        $zip=[IO.Compression.ZipFile]::Open($candidate,[IO.Compression.ZipArchiveMode]::Create)
        try{
            foreach($key in $expected.Keys){
                $path=if($key -eq '00-从这里开始.md'){"$PSScriptRoot/源码包首读.md"}else{"$BraggRoot/$key"}
                $null=[IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,$path,$key,[IO.Compression.CompressionLevel]::Optimal)
            }
        }finally{$zip.Dispose()}
    }
    $receipt.archiveSHA256=(Get-FileHash -LiteralPath $candidate).Hash
    $receipt.bytes=(Get-Item -LiteralPath $candidate).Length
    $restored=Join-Path $work '空白还原目录'
    $entries=Expand-BraggChecked -Archive $candidate -Destination $restored -Snapshot
    Assert-BraggFiles $expected $entries '快照全量比对'
    Test-BraggSources $restored
    $receipt.verifiedFiles=$entries.Count
    $receipt.sourceFiles=$src.Count
    $common=@{Program=$engine;Project="$restored/工程";UserHome="$work/私有数据"}
    Invoke-BraggGodot @common -Options @('--import') -Log "$logs/资源导入.log" -AllowLegacyObj
    Invoke-BraggGodot @common -Options @('--quit-after','30') -Log "$logs/启动.log"
    $boot=Get-BraggStartup "$work/私有数据/$BraggApp/last-session.jsonl"
    $receipt.startup=[ordered]@{stage=$boot.stage;theta=$boot.theta;layers=$boot.n;sample=$boot.sample;xr=$boot.xr}
    $receipt.tests=[ordered]@{}
    foreach($test in '数值验收','主线物理与流程','柜门助滑','预览会话','布拉格探索','粉末联锁回归','双实验报告验收','粉末物相验收'){
        $log="$logs/$test.log"
        $opts=@('--script',"$restored/自动化测试/$test.gd",'--',$logs)
        if($test -eq '粉末物相验收'){$opts+="$restored/自动化测试/粉末参考曲线.csv"}
        Invoke-BraggGodot @common -Options $opts -Log $log
        $data=Get-Content -LiteralPath $log -Tail 1|ConvertFrom-Json -AsHashtable
        $checks=if($data.Contains('checks')){$data.checks}else{$data.passed}
        $fields=@('failures','failed','errors')|Where-Object {$data.Contains($_)}
        if(!$checks -or !$fields){throw "$test 缺少检查或失败记录"}
        foreach($field in $fields){
            $fail=$data[$field]
            if($null -eq $fail -or ($fail -is [array] -and $fail.Count) -or ($fail -isnot [array] -and $fail -ne 0)){throw "$test 未通过"}
        }
        $receipt.tests[$test]=[int]$checks
    }
    Assert-BraggFiles $src (Get-BraggFiles "$restored/工程" -Source) '还原后启动'
    Assert-BraggFiles $src (Get-BraggFiles "$BraggRoot/工程" -Source) '快照期间工程'
    if(!$VerifyOnly){
        $null=[IO.Directory]::CreateDirectory((Split-Path -Parent $archive))
        [IO.File]::Copy($candidate,$archive,$false)
    }
    if((Get-FileHash -LiteralPath $archive).Hash -cne $receipt.archiveSHA256){throw '快照存储校验失败'}
    $receipt.status='passed'
    $receipt.finishedUTC=[datetime]::UtcNow.ToString('o')
    Write-BraggJson $receipt "$proof/$Version.json"
    Write-Host "快照已通过还原验证，共 $($receipt.verifiedFiles) 个文件。SHA-256 $($receipt.archiveSHA256)"
}catch{
    $receipt.status='failed'
    $receipt.error=$_.Exception.Message
    throw
}finally{
    Write-BraggJson $receipt "$logs/验证.json"
    Remove-BraggScratch $work
}
