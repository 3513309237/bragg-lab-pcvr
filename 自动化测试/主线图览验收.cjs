// 直接从正式发布记录检查图览与截图的一一对应，使用离线 Edge 验证操作。
const fs=require("node:fs"),path=require("node:path"),assert=require("node:assert/strict")
const crypto=require("node:crypto")
const {pathToFileURL}=require("node:url")
const {chromium}=require("playwright")
const root=path.resolve(__dirname,"../电脑验收")
const folder=path.resolve(process.argv[2]||path.join(root,"主线图览"))
const pageFile=path.resolve(process.argv[3]||path.join(folder,"index.html"))
const proof=path.join(folder,"图览验收.json")
const meta=JSON.parse(fs.readFileSync(path.join(folder,"截图清单.json"),"utf8"))
const sha=f=>crypto.createHash("sha256").update(fs.readFileSync(f)).digest("hex")
const overhead=[
 ["A4.2","亮峰","Godot-18a-俯视亮峰.png"],
 ["A4.2a","半程","Godot-18-俯视半程.png"],
 ["A4.2b","暗点","Godot-18b-暗点定格.png"]
]
const result={success:false,offline:true,version:meta.version,chapters:meta.chapters,overheadSwitches:0,images:0,external:[],errors:[],viewports:[],sha256:sha(pageFile)}
async function verify(){
 assert.equal(result.sha256,meta.htmlSHA256)
 assert.equal(meta.images,meta.sources.length)
 assert.equal(meta.images,59)
 assert.equal(meta.chapters,7)
 assert.equal(meta.version,"1.9")
 assert.equal(meta.sources.at(-1).id, "R")
 const stages=meta.sources.filter(r=>r.id.startsWith("A4.2"))
 assert.deepEqual(stages.map(r=>[r.id,r.file]),overhead.map(([id,,file])=>[id,file]))
 assert.equal(new Set(stages.map(r=>r.sha256)).size,3,"第二幕三个时刻须来自不同截图")
 const src=path.resolve(root,meta.source)
 assert(src.startsWith(root+path.sep))
 for(const item of meta.sources)assert.equal(sha(path.join(src,item.file)),item.sha256)
 const browser=await chromium.launch({channel:"msedge",headless:true,args:["--disable-gpu","--disable-background-networking"]})
 try{
  const context=await browser.newContext({offline:true,serviceWorkers:"block",viewport:{width:1440,height:900}})
  const pg=await context.newPage()
  pg.setDefaultTimeout(6500)
  pg.on("pageerror",e=>result.errors.push(e.message))
  pg.on("request",r=>{if(!r.url().startsWith("file:")&&!r.url().startsWith("data:"))result.external.push(r.url())})
  await pg.goto(pathToFileURL(pageFile).href+"#A4.3b")
  const read=async id=>{
   await pg.waitForFunction(id=>document.getElementById("code").textContent===id,id)
   const size=await pg.locator("#screen").evaluate(async e=>{await e.decode();return [e.naturalWidth,e.naturalHeight]})
   assert.deepEqual(size,[1280,800])
   assert.equal(await pg.locator("nav [aria-current=true]").count(),1)
   assert(await pg.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1))
  }
  await read("A4.3b")
  assert.match(await pg.title(),/晶面之间 V1\.9$/)
  assert(await pg.locator("#moments").isHidden())
  assert.equal(await pg.locator("option").count(),meta.images)
  assert.equal(await pg.locator("nav button").count(),meta.chapters)
  await pg.locator("#focus").click()
  await pg.locator("#original").evaluate(e=>e.decode())
  assert(await pg.locator("dialog").isVisible())
  await pg.keyboard.press("Escape")
  assert(await pg.locator("dialog").isHidden())
  await pg.keyboard.press("ArrowRight");await read("A4.3c")
  await pg.keyboard.press("ArrowLeft");await read("A4.3b")
  for(const tab of await pg.locator("nav button").all()){
   await tab.click();assert.equal(await tab.getAttribute("aria-current"),"true")
  }
  for(let i=0;i<meta.images;i++){
   const id=meta.sources[i].id
   await pg.locator("#jump").selectOption(String(i))
   await read(id)
   assert.equal((await pg.locator("#count").textContent()),(i+1)+" / "+meta.images)
   if(id==="B5")assert.match(await pg.locator("#next").textContent(),/查看提交结果/)
   result.images++
  }
  await pg.locator("#next").click();await read("S")
  assert(await pg.locator("#back").isDisabled())
  await pg.locator("#next").click();await read("S.2")
  await pg.locator("#back").click();await read("S")
  for(const [width,height] of [[1440,900],[1280,720],[1024,768],[768,1000],[390,844],[320,660]]){
   await pg.setViewportSize({width,height})
   await pg.locator("#jump").selectOption(String(meta.sources.findIndex(s=>s.id==="A4.2b")))
   await read("A4.2b")
   const buttons=pg.locator("#moments button")
   assert.deepEqual(await buttons.allTextContents(),overhead.map(([,label])=>label))
   for(const [id] of overhead){
    const button=pg.locator('#moments button[data-id="'+id+'"]')
    assert(await button.isVisible())
    const box=await button.boundingBox()
    assert(box&&box.x>=-1&&box.x+box.width<=width+1&&box.height>=36,id+" "+width+" 切换按钮")
    await button.click()
    await read(id)
    assert.equal(await pg.locator("#moments [aria-pressed=true]").count(),1)
    assert.equal(await button.getAttribute("aria-pressed"),"true")
    assert.equal(new URL(pg.url()).hash,"#"+id)
    result.overheadSwitches++
   }
   if(width===1440)await pg.screenshot({path:path.join(folder,"A4.2b-1440.png"),fullPage:true})
   await pg.locator("#next").click();await read("A4.3")
   assert(await pg.locator("#moments").isHidden(),"第三幕不应显示第二幕切换按钮")
   for (const id of ["S","A3.3b","A4.3b","B4","B5","B5.2","R"]){
    await pg.locator("#jump").selectOption(String(meta.sources.findIndex(x=>x.id===id)))
    await read(id)
    const ok=await pg.evaluate(()=>["screen","title","note","jump","controls"].every(id=>{
     const r=document.getElementById(id).getBoundingClientRect();return r.left>=-1&&r.right<=innerWidth+1&&r.height>2
    }))
    assert(ok,id+" "+width)
    if((width===1440&&id==="A4.3b")||(width===390&&id==="B4")||(width===1280&&id==="A3.3b")){
     await pg.screenshot({path:path.join(folder,id+"-"+width+".png"),fullPage:true})
    }
   }
   result.viewports.push([width,height])
  }
  assert.deepEqual(result.external,[])
  assert.deepEqual(result.errors,[])
  assert.equal(result.overheadSwitches,18)
  result.success=true
 }finally{await browser.close()}
}
verify().catch(e=>{result.errors.push(String(e.stack||e));console.error(e);process.exitCode=1}).finally(()=>{
 fs.writeFileSync(proof,JSON.stringify(result,null,2)+"\n");console.log(JSON.stringify(result))
})
