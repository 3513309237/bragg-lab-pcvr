#requires -Version 7.0
# 在全新工程副本和私有 APPDATA 中运行，不占用真实 OpenXR 运行时。
[CmdletBinding()]
param([string]$GodotExe,[switch]$WithGraphics,[ValidateRange(0,1500)][int]$Duration=0)
$ErrorActionPreference='Stop'
. "$PSScriptRoot/发布工具.ps1"
$engine=Get-BraggEngine $GodotExe
$tag=(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,4)
$dest=Join-Path $BraggRoot "电脑验收/回归-$tag"
$null=[IO.Directory]::CreateDirectory($dest)
$tests=[ordered]@{
    '主线物理与流程'='';'数值验收'='';'预览会话'=''
    '柜门助滑'='';'仪器联锁'='safety.json';'交互联锁复盘'='交互联锁复盘.json'
    '桌面互斥复盘'='桌面互斥复盘.json';'研究断电续测'='研究断电续测.json';'关机顺序'='关机顺序.json'
    '机械验收'='mechanics.json';'手柄主线'='手柄主线.json';'仅右手主线'='仅右手主线.json'
    '波形联动'='';'空间联测'='空间联测.json';'传送与重开'='传送与重开.json'
    '双眼视域'='双眼视域.json';'看板避让'='光学视线/可移动看板.json';'自动对照验收'='自动对照验收.json'
    '研究报告验收'='研究报告验收.json';'研究物理回归'='研究物理回归.json';'研究流程验收'='流程验收.json'
    '四幕直达-桌面'='四幕直达-桌面.json';'四幕直达-模拟手柄'='四幕直达-模拟手柄.json'
    '布拉格立体'='';'布拉格探索'='数值.json';'四幕空间'='';'四幕双眼'=''
    '粉末物相验收'='粉末物相验收.json';'粉末联锁回归'='联锁回归.json';'双实验报告验收'='双实验报告验收.json'
    '定位倍率'='定位倍率.json';'穿光入晶'='穿光入晶/穿梭验收.json'
}
$graphics=[ordered]@{'研究看板验收'='board.json';'研究操作区验收'='操作区.json';'研究中断与重入'='研究中断与重入.json';'图形波形联动'=''
    '图形布拉格立体'='';'图形布拉格探索'='桌面交互.json';'图形四幕空间'='';'图形四幕双眼'='四幕双眼.json';'粉末读谱画面'='图形验收.json'}
if($WithGraphics){foreach($key in $graphics.Keys){$tests[$key]=$graphics[$key]}}
if($Duration){$graphics['稳定性']='stability.json';$tests['稳定性']='stability.json'}
$record=[ordered]@{status='running';version='1.8.1';started=[datetime]::UtcNow.ToString('o');xr='off';tests=[ordered]@{}}
$w=New-BraggScratch
try{
    $project="$w/工程"
    Test-BraggSources $BraggRoot
    $src=Get-BraggFiles "$BraggRoot/工程" -Source
    Write-BraggJson $src "$dest/源码清单.json"
    Copy-BraggSelected "$BraggRoot/工程" $project $src.Keys
    Invoke-BraggGodot -Program $engine -Project $project -UserHome "$w/导入" -Log "$dest/导入.log" -Options @('--import') -AllowLegacyObj
    foreach($name in $tests.Keys){
        $file=switch -Wildcard ($name){'仅右手主线' {'手柄主线'} '图形*' {$name.Substring(2)} '四幕直达-*' {'四幕直达'} default {$name}}
        $out=Join-Path $dest $name
        $null=[IO.Directory]::CreateDirectory($out)
        $log=Join-Path $out "$name.log"
        $opt=@('--script',"$PSScriptRoot/$file.gd",'--',$out)
        if($name -in '交互联锁复盘','桌面互斥复盘'){$opt=@('--fixed-fps','90')+$opt}
        if($file -in '手柄主线','传送与重开','交互联锁复盘','桌面互斥复盘'){$opt+='--simulate'}
        if($name -eq '仅右手主线'){$opt+='--essentials'}
        if($file -eq '四幕直达'){$opt+=@('--crest','--simulate')}
        if($name -eq '四幕直达-模拟手柄'){$opt+='--mock-headset'}
        if($file -eq '粉末物相验收'){$opt+="$PSScriptRoot/粉末参考曲线.csv"}
        if($name -eq '研究中断与重入'){$opt=@('--script',"$PSScriptRoot/$file.gd",'--','--simulate',$out)}
        if($name -eq '稳定性'){$opt+=@("$Duration",'--simulate')}
        $draw=$graphics.Contains($name)
        if($draw){$opt=@('--resolution','1440x900','--position','-4800,-2400','--no-focus')+$opt}
        $result=[ordered]@{success=$false;graphics=$draw;checks=0}
        $record.tests[$name]=$result
        Invoke-BraggGodot -Program $engine -Project $project -UserHome "$w/$name" -Log $log -Options $opt -Graphics:$draw -Seconds (200+$Duration)
        if($file -in '波形联动','布拉格立体','四幕空间'){
            $tail=Get-Content -LiteralPath $log -Tail 1
            if($tail -notmatch '^(?:Optical scene|Bragg|Crest) checks (\d+) failures 0$'){throw "$name 缺少验收摘要"}
            $result.checks=[int]$Matches[1]
        }else{
            $raw=if($tests[$name]){Get-Content -LiteralPath (Join-Path $out $tests[$name]) -Raw}else{Get-Content -LiteralPath $log -Tail 1}
            $a=ConvertFrom-Json -InputObject $raw -Depth 100 -AsHashtable
            $result.checks=if($a.Contains('checks')){[int]$a.checks}else{[int]$a.passed}
            $fields=@('failed','failures','errors','driverFailures')|Where-Object {$a.Contains($_)}
            if(!$fields){throw "$name 没有失败计数"}
            foreach($field in $fields){
                $bad=$a[$field]
                if($null -eq $bad -or ($bad -is [array] -and $bad.Count -gt 0) -or ($bad -isnot [array] -and $bad -ne 0)){throw "$name 有失败记录 $field"}
            }
            if($file -eq '粉末物相验收' -and $a.reference_rows -ne 6801){throw '粉末参考曲线未完整复核'}
            if($file -eq '手柄主线' -and (!$a.completed -or $a.result -ne 'pass')){throw '手柄主线未完成'}
            if($name -eq '仅右手主线' -and ($a.other_input -or $a.manual_view_change -or $a.choices.Count -ne 7)){throw '仅右手路线或七项入口异常'}
            if($name -eq '稳定性' -and ($a.elapsedSeconds -lt $Duration -or $a.cycles -lt 1)){throw '持续时间或完整轮次不足'}
        }
        if($result.checks -le 0){throw "$name 未实际检查"}
        $result.success=$true
        Write-BraggJson $record "$dest/验收.json"
    }
    Assert-BraggFiles $src (Get-BraggFiles $project -Source) '测试副本'
    Assert-BraggFiles $src (Get-BraggFiles "$BraggRoot/工程" -Source) '运行期间工程'
    $record.status='passed'
    Write-Host "通过 $($tests.Count) 组 $dest"
}catch{
    $record.status='failed'
    $record.error=$_.Exception.Message
    throw
}finally{
    $record.finished=[datetime]::UtcNow.ToString('o')
    Write-BraggJson $record "$dest/验收.json"
    Remove-BraggScratch $w
}
