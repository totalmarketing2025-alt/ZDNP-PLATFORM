// Run only in a temporary workspace against the in-memory version of the same Worker.
import {createServer} from 'node:http';
import {readFileSync,writeFileSync,rmSync,mkdtempSync,mkdirSync} from 'node:fs';
import {spawn,execFileSync} from 'node:child_process';
import {once} from 'node:events';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import assert from 'node:assert/strict';
const root=new URL('../../',import.meta.url);
const backend=new URL('cloudflare-e-podnesoci-app/',root);
const fixture=readFileSync(new URL('test/user-creation.test.mjs',backend),'utf8').split('async function send(')[0].replace('../src/worker.js', new URL('src/worker.js',backend).href);
const {makeStore}=await import('data:text/javascript;base64,'+Buffer.from(fixture+'\nexport {makeStore};').toString('base64'));
const store=makeStore();
const tmp=mkdtempSync(join(tmpdir(),'zdnp-'));
const kids=[];
const server=createServer(async(req,res)=>{
 const body=[];for await(const b of req)body.push(b);
 const r=await store.fetch(new Request('http://'+req.headers.host+req.url,{method:req.method,headers:req.headers,body:body.length?Buffer.concat(body):undefined}));
 res.writeHead(r.status,Object.fromEntries(r.headers));res.end(Buffer.from(await r.arrayBuffer()));
});
server.listen(0,'127.0.0.1');await once(server,'listening');
try {
 const address='http://127.0.0.1:'+server.address().port;
 const code=readFileSync(new URL('compat/dual/main.go',root),'utf8').replace(/const api = "https:[^"]+"/,'const api = "'+address+'"');
 assert(code.includes('const api = "'+address+'"'));assert(!code.includes('workers.dev'));
 writeFileSync(join(tmp,'main.go'),code);
 writeFileSync(join(tmp,'stub.go'),'package main;import "fmt";func openBrowser(s string){fmt.Println(s)}');
 mkdirSync(join(tmp,'web'));writeFileSync(join(tmp,'web/index.html'),'test');
 if(process.env.ZDNP_BROWSER_TEST==='yes'){
   const url=readFileSync('qa-url.txt','utf8').trim();
   assert(/^http:\/\/127\.0\.0\.1:\d+\/[a-f0-9]{64}\/$/.test(url));
   for(const dir of ['assets','assets/assets','assets/fonts','assets/shaders'])mkdirSync(join(tmp,'web',dir));
   for(const f of ['','main.dart.js','assets/AssetManifest.bin.json','assets/AssetManifest.json','assets/AssetManifest.bin','assets/FontManifest.json','assets/fonts/MaterialIcons-Regular.otf','assets/assets/epodnesoci-logo.png','assets/assets/zdnp-idrizovo-emblem.png','assets/assets/Roboto-Regular.ttf','assets/assets/Roboto-Bold.ttf']){
     const res=await fetch(url+f);
     assert(res.ok,'missing '+f);writeFileSync(join(tmp,'web',f||'index.html'),Buffer.from(await res.arrayBuffer()));
   }
 }
 const arch=process.env.GOARCH||'amd64';
 const bin=process.platform==='win32'?'client.exe':'client';
 execFileSync('go',['build','-o',bin,'main.go','stub.go'],{cwd:tmp,env:{...process.env,GOARCH:arch},stdio:'inherit'});
 let count=0;
 async function client(browser=false){
   const ch=spawn(join(tmp,bin),[],{cwd:tmp,env:{SystemRoot:process.env.SystemRoot,PATH:process.env.PATH},stdio:['ignore','pipe','inherit']});kids.push(ch);
   const endpoint=(await Promise.race([once(ch.stdout,'data'),once(ch,'exit').then(()=>{throw Error('gateway exited early')})]))[0].toString().trim();
   assert(endpoint.startsWith('http://127.0.0.1:'));
   if(browser)return endpoint;
   return async (path,body,expected=200,method=body?'POST':'GET')=>{
     const h={'Origin':new URL(endpoint).origin};
     const form=body instanceof FormData;
     if(body&&!form)h['Content-Type']='application/json';
     const r=await fetch(endpoint+path,{method,headers:h,body:form?body:JSON.stringify(body)});
     assert(!r.headers.has('set-cookie'));count++;
     if(!r.headers.get('content-type')?.includes('json')){assert.equal(r.status,expected);return Buffer.from(await r.arrayBuffer());}
     const j=await r.json();assert.equal(r.status,expected,path+' '+JSON.stringify(j).slice(0,160));return j;
   };
 }
 const admin=await client();
 await admin('api/login',{username:'NGAD',password:'simulation-admin-password-123456'});
 assert.equal((await admin('state')).active,true);
 const clients={},ids={};
 for(const role of ['closed_unit','director','main_gate','visitation','prison_police']){
    const username='qa.'+role,password='simulation-initial-12345';
    const u=await admin('api/users',{username,displayName:'QA '+role,role,password},201);
    const c=await client();clients[role]=c;ids[role]=u.id;
    await c('api/login',{username,password});
    await c('api/change-password',{oldPassword:password,newPassword:'test-only-updated-9876'});
    assert.equal((await c('state')).active,false);
    await c('api/login',{username,password:'test-only-updated-9876'});
    assert.equal((await c('api/me')).role,role);
    await c('api/profile');
 }
 console.log('PASS',arch,'six independent sessions, role profiles and password changes');
 const {closed_unit:staff,director,main_gate:gate,visitation,prison_police:observer}=clients;
 const request={requestType:'molba',applicantName:'Пробен Подносител',applicantId:'000123456',applicantSector:'Зграда (затворено)',applicantWing:'1',rightToRequest:'yes',reportOrSanction:'no',activeBan:'unknown',body:'Ова е доволно долго образложение за симулацискиот тест.'};
 for(const purpose of ['one_time_visit','item_entry']){
   const visit=purpose==='one_time_visit';
   const payload={...request,purpose,oneTimeVisit:visit,...(visit?{noPreviousOneTimeVisit:true}:{itemName:'Книга',itemQuantity:2})};
   const {id}=await staff('api/requests',payload,201);
   const path='api/requests/'+id;
   assert((await director('api/requests?q='+encodeURIComponent('Пробен'))).requests.some(x=>x.id===id));
   await director(path+'/decision',{decision:'approve',note:'Одобрено'});
   await staff(path+'/forward',{recipients:[visit?'main_gate':'visitation']});
   await (visit?gate:visitation)(path+'/realize',{});
 }
 await director('api/request-analytics');await observer('api/requests');await observer('api/visits',undefined,403);
 assert((await staff('api/notifications?after=0')).events.length>0);
 console.log('PASS two request routes, realization, search, analytics, notifications and observer restrictions');
 const date=new Date(Date.now()+2*86400000);while(date.getUTCDay()!==6)date.setUTCDate(date.getUTCDate()+1);
 const day=date.toISOString().slice(0,10);
 const {booking}=await visitation('api/visit-bookings',{date:day,groupNumber:2,bookingName:'QA Visitor',bookingIdNumber:'000123456',visitedPersonName:'QA Person',sector:'Зграда (затворено)',wing:'1',oneTimeVisit:true},201);
 assert.equal(booking.tableNumber,1);
 assert((await staff('api/visit-bookings?from='+day+'&to='+day)).bookings.some(b=>b.id===booking.id));
 await visitation('api/visit-bookings/'+booking.id,{},200,'DELETE');
 console.log('PASS shared visits create/read/delete');
 const group=await staff('api/chat/conversations',{type:'group',title:'QA Група'},201);
 const path='api/chat/conversations/'+group.id;
 await director(path+'/join',{});
 await staff(path+'/messages',{body:'Тест Çështje'},201);
 assert((await director(path+'/messages')).messages.some(m=>m.body==='Тест Çështje'));
 const form=new FormData();form.append('caption','QA');form.append('file',new Blob(['local file only'],{type:'text/plain'}),'qa.txt');
 const sent=await staff(path+'/attachments',form,201);
 const rows=(await director(path+'/messages')).messages;
 const found=rows.find(m=>m.attachmentId||m.attachment?.id);
 assert(found,JSON.stringify(rows).slice(0,450));
 const file=await director(path+'/attachments/'+(found.attachmentId||found.attachment.id));
 assert.equal(file.toString(),'local file only');
 await director(path+'/leave',{});
 await staff(path,{},200,'DELETE');
 console.log('PASS group chat, UTF-8, attachment bytes, leave and delete');
 if(process.env.ZDNP_BROWSER_TEST==='yes'){
   const {chromium}=await import('playwright-core');
   const b=await chromium.launch({channel:'chrome'});
   const page=await b.newPage({viewport:{width:1120,height:800}});
   const endpoint=await client(true);
   const seen=new Set();
   page.on('response',r=>{if(r.status()===200 && r.url().startsWith(endpoint+'api/'))seen.add(r.url().slice(endpoint.length).split('?')[0]);});
   page.on('pageerror',e=>console.log('page exception',e.name));
   try{
     await page.goto(endpoint);await page.waitForTimeout(5500);
     await page.mouse.click(530,370);await page.keyboard.type('qa.closed_unit');
     await page.mouse.click(530,447);await page.keyboard.type('test-only-updated-9876');
     await page.mouse.click(538,520);await page.waitForTimeout(6000);
     await page.screenshot({path:arch+'-view.png'});
     for(const path of ['api/login','api/me','api/requests','api/profile','api/notifications'])assert(seen.has(path),'missing '+path);
     seen.clear();
     await page.reload();await page.waitForTimeout(5500);
     assert(seen.has('api/me')&&seen.has('api/requests'),'session did not survive refresh');
     await page.mouse.click(1096,27);await page.waitForTimeout(2200);
     assert(seen.has('api/logout'),'logout click');
     assert.equal((await (await fetch(endpoint+'state')).json()).active,false);
     console.log('PASS browser UI',arch,'login, dashboard, notifications, refresh and logout');
   }finally{await b.close()}
 }
 await admin('api/system/backup');
 await admin('api/logout',{});assert.equal((await admin('state')).active,false);await admin('api/me',undefined,401);
 console.log('PASS backup status and logout;',count,'requests');
} finally { await Promise.all(kids.map(async k=>{if(k.exitCode===null&&k.signalCode===null){const gone=once(k,'exit');k.kill();await gone;}}));server.closeAllConnections();server.close();rmSync(tmp,{recursive:true,force:true,maxRetries:5}); }
