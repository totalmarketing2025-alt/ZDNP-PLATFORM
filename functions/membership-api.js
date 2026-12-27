const BASE={north:1764,east:480,west:702,south:671};
const SOURCES=new Set(['social','website','friend','media','event','other']);
const REGIONS=new Set(Object.keys(BASE));
const HOSTS=new Set(['zdnp.org','www.zdnp.org']);
const consentVersion='2026-12-27-v1';
const reply=(data,status=200)=>Response.json(data,{status,headers:{'Cache-Control':'no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow'}});
const clean=(x,max)=>typeof x==='string'?x.normalize('NFC').trim().replace(/\s+/gu,' ').slice(0,max+1):'';
const nameOk=x=>x.length>=1&&x.length<=80&&/^[\p{L}\p{M} .’'\-]+$/u.test(x);
const cityOk=x=>x.length>=2&&x.length<=100&&/^[\p{L}\p{M}\p{N} .’'\-]+$/u.test(x);
async function totals(db){
 const counts={...BASE};
 const rows=await db.prepare("SELECT region, COUNT(*) AS n FROM membership_registrations WHERE status='active' GROUP BY region").all();
 for(const row of rows.results||[])if(REGIONS.has(row.region))counts[row.region]+=Number(row.n);
 return {counts,total:Object.values(counts).reduce((a,b)=>a+b,0)};
}
export async function onRequestGet({env}){
 if(!env.MEMBERSHIP_DB||!env.MEMBERSHIP_TURNSTILE_SITE_KEY||!env.MEMBERSHIP_TURNSTILE_SECRET)return reply({available:false},503);
 try{return reply({available:true,siteKey:env.MEMBERSHIP_TURNSTILE_SITE_KEY,...await totals(env.MEMBERSHIP_DB)});}catch{return reply({available:false},503);}
}
export async function onRequestPost({request,env}){
 if(!env.MEMBERSHIP_DB||!env.MEMBERSHIP_TURNSTILE_SECRET||!env.MEMBERSHIP_TURNSTILE_SITE_KEY)return reply({error:'unavailable'},503);
 const url=new URL(request.url);
 if(!HOSTS.has(url.hostname)||request.headers.get('origin')!==url.origin)return reply({error:'origin'},403);
 if(!(request.headers.get('content-type')||'').startsWith('application/json'))return reply({error:'format'},415);
 try{
  const raw=await request.text();if(raw.length>12000)return reply({error:'size'},413);
  let v;try{v=JSON.parse(raw);}catch{return reply({error:'invalid'},400);}
  if(!v||typeof v!=='object')return reply({error:'invalid'},400);
  const first=clean(v.first_name,80),last=clean(v.last_name,80),city=clean(v.city,100);
  if(!nameOk(first)||!nameOk(last)||!cityOk(city)||!REGIONS.has(v.region)||!SOURCES.has(v.referral)||!Number.isInteger(v.age)||v.age<19||v.age>120||v.consent!==true||typeof v.id!=='string'||!/^[0-9a-f-]{36}$/i.test(v.id)||typeof v.token!=='string'||v.token.length<1||v.token.length>2048)return reply({error:'invalid'},400);
  const verify=await fetch('https://challenges.cloudflare.com/turnstile/v0/siteverify',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({secret:env.MEMBERSHIP_TURNSTILE_SECRET,response:v.token})});
  const result=await verify.json();
  if(!result.success||!HOSTS.has(result.hostname)||result.action!=='membership')return reply({error:'verification'},403);
  const saved=await env.MEMBERSHIP_DB.prepare("INSERT INTO membership_registrations(id,first_name,last_name,city,region,age,referral,consent_version) VALUES (?,?,?,?,?,?,?,?) ON CONFLICT(id) DO NOTHING").bind(v.id,first,last,city,v.region,v.age,v.referral,consentVersion).run();
  if(!saved.success)return reply({error:'unavailable'},503);
  return reply({success:true,...await totals(env.MEMBERSHIP_DB)},201);
 }catch{return reply({error:'unavailable'},503);}
}
