(()=>{const form=document.getElementById('membershipRegisterForm');if(!form)return;
const fields=document.getElementById('membership-fields'),submit=document.getElementById('membership-submit'),status=document.getElementById('membership-register-status');
const msg=(mk,sq,state='info')=>{status.removeAttribute('data-i18n');status.dataset.state=state;status.textContent=window.currentLang==='sq'?sq:mk;};
let widget,token='',busy=false,id=crypto.randomUUID();
function enable(){submit.disabled=!token||busy;}
async function refresh(){
 const r=await fetch('/membership-api',{cache:'no-store'});if(!r.ok)throw Error();const d=await r.json();if(!d.available||!d.siteKey)throw Error();window.zdnpApplyMembershipStats(d);return d;
}
async function start(){try{
 const d=await refresh();
 const unavailable=()=>{fields.disabled=true;token='';enable();msg('Безбедносната проверка е недостапна.','Verifikimi i sigurisë nuk është i disponueshëm.','error');};
 // Register the explicit Turnstile API callback BEFORE loading the asynchronous script.
 const callbackName='zdnpMembershipTurnstileReady';
 window[callbackName]=()=>{try{
  if(widget!==undefined)return;
  msg('','');
  widget=window.turnstile.render('#membership-turnstile',{sitekey:d.siteKey,action:'membership',size:window.matchMedia('(max-width: 420px)').matches?'compact':'normal',callback:t=>{token=t;enable();},'expired-callback':()=>{token='';enable();},'error-callback':()=>{token='';enable();msg('Проверката не успеа. Обиди се подоцна.','Verifikimi dështoi. Provo më vonë.','error');}});
  fields.disabled=false;
 }catch{unavailable();}};
 const script=document.createElement('script');script.src='https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit&onload='+callbackName;script.async=true;
 script.onerror=unavailable;document.head.append(script);
 }catch{/* Until database and Turnstile are configured, leave form disabled. */}
}
form.addEventListener('submit',async e=>{e.preventDefault();if(busy||!token||!form.reportValidity())return;busy=true;enable();const fd=new FormData(form);
 const body={id,first_name:fd.get('first_name'),last_name:fd.get('last_name'),city:fd.get('city'),age:Number(fd.get('age')),region:fd.get('region'),referral:fd.get('referral'),consent:fd.get('consent')==='on',token};
 msg('Се испраќа…','Duke dërguar…');
 try{const r=await fetch('/membership-api',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)});const d=await r.json();if(!r.ok||!d.success)throw Error();window.zdnpApplyMembershipStats(d);form.reset();id=crypto.randomUUID();msg('Успешно се зачленивте. Ви благодариме!','U anëtarësuat me sukses. Faleminderit!','success');}
 catch{msg('Зачленувањето не е потврдено. Проверете ги податоците и обидете се повторно.','Anëtarësimi nuk u konfirmua. Kontrolloni të dhënat dhe provoni përsëri.','error');}
 finally{token='';busy=false;enable();if(widget!==undefined)window.turnstile.reset(widget);}
});
start();})();