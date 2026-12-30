// 仅检查解压后的本地文件，可传 --metadata-only 完全不启动浏览器。
const fs = require('node:fs')
const path = require('node:path')
const {pathToFileURL, fileURLToPath} = require('node:url')
const assert = require('node:assert/strict')
const [dir, proof, mode] = process.argv.slice(2)
const title = '晶面之间-电脑操作演示'
const local = ext => path.join(dir, title + '.' + ext)
const result = {success:false, checkedUTC:new Date().toISOString(), browser:null, offlineBrowser:false,
  externalRequests:[], errors:[], chapters:[], framesDecoded:0, cues:0}

// 从 MP4 的 moov/udta/chpl 核实文件内章节。忽略媒体数据区中的同名字符。
function box(data, name) {
  for (let i = 0; i+8 <= data.length;) {
    let size = data.readUInt32BE(i), header = 8
    if (size === 1) {size = Number(data.readBigUInt64BE(i+8)); header = 16}
    if (size === 0) size = data.length - i
    assert(size >= header && i + size <= data.length, 'MP4 数据段损坏')
    if (data.toString('ascii', i+4, i+8) === name) return data.subarray(i+header, i+size)
    i += size
  }
  throw Error('MP4 缺少 ' + name)
}
function readMetadata(){
  const page = fs.readFileSync(local('html'), 'utf8')
  assert(page.includes('<title>晶面之间 V1.8.1 · 跟随波峰</title>'),'需要 V1.8.1 章节页')
  result.version='1.8.1'
  const links = [...page.matchAll(/\b(href|src)="([^"]+)"/g)].map(m=>m[2])
  assert.deepEqual(links, [title+'.mp4',title+'.mp4',title+'.vtt'], '本地视频链接不完整，或出现额外依赖')
  assert(!/(https?:|@import\s|url\(|fetch\(|XMLHttpRequest|WebSocket)/i.test(page), '请复核演示页的外部资源')
  const nav = JSON.parse(page.match(/,parts=(\[.*\]);$/m)[1])
  assert.equal(nav.length,5,'四幕及手动复亮共五章')
  assert.deepEqual(nav.map(r=>r[1]),['A4.1','A4.2','A4.3','A4.4','A5'])
  assert.equal(nav[1][2],'俯视波峰错位')
  assert.match(nav[1][3],/16 列反射波/)
  const movie = fs.readFileSync(local('mp4'))
  const moov = box(movie,'moov'), embedded = box(box(moov,'udta'),'chpl')
  const mvhd = box(moov,'mvhd'), offset = mvhd[0] === 1 ? 20 : 12
  result.seconds = (offset === 20 ? Number(mvhd.readBigUInt64BE(offset+4)) : mvhd.readUInt32BE(offset+4)) / mvhd.readUInt32BE(offset)
  result.videoBytes = movie.length
  assert(box(movie,'mdat').length > 0 && result.seconds > 0)
  assert.equal(embedded[8], nav.length)
  let at = 9
  for (const [i, row] of nav.entries()){
    const start = Number(embedded.readBigUInt64BE(at))/1e7, len = embedded[at+8]
    const name = embedded.toString('utf8',at+9,at+9+len)
    at += 9 + len
    assert.equal(row[1]+' '+row[2],name)
    assert(Math.abs(row[0]-start) < .001 && start < result.seconds)
    assert(i ? result.chapters[i-1].start < start : start === 0)
    result.chapters.push({id:i+1, name, start})
  }
  assert.equal(at,embedded.length)
  const body = fs.readFileSync(local('vtt'),'utf8').replace(/\r/g,'').trim().split('\n\n')
  assert.equal(body.shift(),'WEBVTT')
  const cues = JSON.parse(page.match(/^const titles=(.+),parts=/m)[1])
  assert.equal(body.length,cues.length)
  assert.equal(cues.length,22)
  const overhead=cues.filter(([at])=>at>=nav[1][0]&&at<nav[2][0])
  assert.equal(overhead.length,5)
  const expected=[/俯视晶格.*16 列反射波.*横线/,/反射方向始终朝上.*逐层错开/,/四分之一周期/,/斜线.*逐层累积/,/暗点.*第 2 层.*第 10 层.*半个周期/]
  overhead.forEach(([,text],i)=>assert.match(text,expected[i]))
  for(const [i,seconds] of [[2,4.5],[3,6.5],[4,11]]){
    assert(Math.abs(overhead[i][0]-overhead[1][0]-seconds)<.001,'第二幕 4.5、2、4.5 秒节奏不符')
  }
  assert(overhead[0][0]+.75<overhead[1][0],'第二幕深链需要预读时间')
  const clock = s => { const [h,m,t] = s.split(':').map(Number); return h*3600+m*60+t }
  let prior=0
  for (const [i, part] of body.entries()) {
    const [num,times, ...text] = part.split('\n')
    const [start,end] = times.split(' --> ').map(clock)
    assert.equal(Number(num),i+1)
    assert.equal(text.join('\n'), cues[i][1])
    assert(start < end && Math.abs(cues[i][0]-start) < .001)
    assert(Math.abs(prior-start)<.001)
    prior=end
  }
  for(const c of result.chapters) assert(cues.some(r=>Math.abs(r[0]-c.start)<.001))
  assert(Math.abs(prior-result.seconds)<.05)
  result.cues = cues.length
}

async function play() {
  const {chromium} = require('playwright')
  const browser = await chromium.launch({channel:'msedge', headless:true,
    args:['--disable-gpu','--disable-background-networking','--mute-audio']})
  try {
    result.browser = 'Microsoft Edge ' + browser.version()
    const context = await browser.newContext({offline:true,serviceWorkers:'block',viewport:{width:1440,height:1000}})
    result.offlineBrowser = true
    const pg = await context.newPage()
    pg.setDefaultTimeout(8000)
    pg.on('pageerror', err => result.errors.push(String(err)))
    pg.on('request', req => {
      if (!req.url().startsWith('file:')) result.externalRequests.push(req.url())
      else if (![local('html'),local('mp4')].includes(fileURLToPath(req.url()))) result.errors.push('非交付依赖 ' + req.url())
    })
    await pg.goto(pathToFileURL(local('html')).href+'#A4.2', {waitUntil:'domcontentloaded'})
    await pg.waitForFunction(()=>document.querySelector('video').readyState >= 1)
    const media = await pg.locator('video').evaluate(v=>[v.videoWidth,v.videoHeight,v.duration,v.currentSrc])
    assert.equal(fileURLToPath(media[3]),local('mp4'))
    assert(media[0]>0 && media[1]>0 && Math.abs(media[2]-result.seconds)<.03)
    result.dimensions = media.slice(0,2)
    const chapters = pg.locator('nav button')
    assert.equal(await chapters.count(), result.chapters.length)
    const sub = await pg.locator('video').evaluate(v=>v.textTracks[0].cues.length)
    assert.equal(sub,result.cues)
    assert.deepEqual(result.dimensions,[1600,900])
    const previewTime=result.chapters[1].start+.75
    await pg.waitForFunction(t=>{
      const v=document.querySelector('video')
      return v.paused&&!v.seeking&&v.readyState>=2&&Math.abs(v.currentTime-t)<.04
    },previewTime)
    assert.equal(await chapters.nth(1).getAttribute('aria-current'),'true')
    assert.match(await pg.locator('#cue').textContent(),/俯视晶格.*16 列反射波/)
    assert(await pg.locator('#hint').isHidden())
    result.overheadPreviewPaused=true
    result.overheadPreviewSeconds=await pg.locator('video').evaluate(v=>v.currentTime)
    await pg.screenshot({path:path.join(path.dirname(proof),'独立解压-第二幕俯视.png')})
    for (const chapter of result.chapters) {
      const tab = chapters.nth(chapter.id-1)
      await tab.click()
      await pg.waitForFunction(t=>{
        const v=document.querySelector('video')
        return !v.error && !v.paused && !v.seeking && v.readyState>=2 && Math.abs(v.currentTime-t)<1.8
      }, chapter.start)
      const time = await pg.locator('video').evaluate(v => new Promise(resolve=>{
        const timer=setTimeout(()=>resolve(-5),5000)
        v.requestVideoFrameCallback((now, frame)=>{clearTimeout(timer);resolve(frame.mediaTime)})
      }))
      assert(Math.abs(time-chapter.start)<1.8, '未成功解码第 '+chapter.id+' 章，帧时间 '+time)
      assert.equal(await tab.getAttribute('aria-current'),'true')
      assert.equal((await tab.locator('i').textContent())+' '+(await tab.locator('b').textContent()),chapter.name)
      assert.equal(await pg.locator('#hint').isVisible(),false)
      const lines=await pg.locator('video').evaluate(v=>Array.from(v.textTracks[0].cues,c=>[c.startTime,c.text]))
      assert.equal(await pg.locator('#cue').textContent(),lines.find(c=>Math.abs(c[0]-chapter.start)<.001)[1])
      chapter.decodedFrameTime = time
      result.framesDecoded++
    }
    await pg.locator('select').selectOption('0.5')
    assert.equal(await pg.locator('video').evaluate(v=>v.playbackRate),.5)
    // 按当前字幕轨逐条跳转，核对定格时的文字和高亮章节。镜头长度可以随版本调整。
    const cues=await pg.locator('video').evaluate(v=>Array.from(v.textTracks[0].cues,c=>[c.startTime,c.endTime,c.text]))
    const compare=cues.find(r=>r[2].includes('青色和紫色箭头') && r[2].includes('方向相反'))
    assert(compare && compare[0]>result.chapters[2].start && compare[1]<=result.chapters[3].start,'第三幕缺少同截面振动说明')
    result.seeks=0
    for(const [a,b,line] of [...cues.filter(r=>r!==compare),compare]){
      await pg.locator('video').evaluate((v,t)=>{v.pause();v.currentTime=t},(a+b)/2)
      await pg.waitForFunction(txt=>document.getElementById('cue').textContent===txt && !document.querySelector('video').seeking,line)
      const idx=result.chapters.filter(c=>c.start<=a+.001).length-1
      assert.equal(await chapters.nth(idx).getAttribute('aria-current'),'true')
      result.seeks++
    }
    assert.equal(result.seeks,result.cues)
    assert.equal(await chapters.nth(2).getAttribute('aria-current'),'true')
    await pg.screenshot({path:path.join(path.dirname(proof),'独立解压-第三幕.png')})
    for (let width of [390,768,1280,1440]){
      await pg.setViewportSize({width,height:900})
      assert(await pg.evaluate(()=>document.documentElement.scrollWidth<=innerWidth))
    }
    assert.deepEqual(result.externalRequests,[])
    assert.deepEqual(result.errors,[])
  } finally {await browser.close()}
}
async function main(){
  try {
    readMetadata()
    if (mode !== '--metadata-only') await play()
    result.success=true
  } catch (err) {
    result.errors.push(String(err.stack||err))
    console.error(err)
    process.exitCode = 1
  } finally {
    fs.writeFileSync(proof,JSON.stringify(result,null,2)+'\n')
  }
}
main()
