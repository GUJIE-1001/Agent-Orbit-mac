// Read-only protocol for Gemini's own usage page. We treat HTML and script
// assets as text, never execute a remote script or ask Chrome for cookies.
const web = "https://gemini.google.com";
const assets = "https://www.gstatic.com/bg3/boq-bard-web/islands/assets/";
const path = "/_/BardChatUi/graphql/schemas/GEMINI_WEB_GRAPHQL/executeQuery";
const requestVariables = {
  includeUsageLimits:true,
  g1Request:{entrypoints:["UPGRADE_BANNER","AI_CREDITS_UPSELL_CARD","UPGRADE_AND_CREDITS_BANNER"].map(s=>"GEMINI_USAGE_SETTINGS_"+s)},
  workspaceRequest:{recommendationsForSurfaceRequests:[{
    maxRecommendationCount:1,
    recommendationSurface:{rpOnramp:"GEMINI_CHAT_USAGE_LIMITS_UPSELL",version:"1"}
  }]}
};

export class MeterProblem extends Error {
  constructor(code,retry=0) {super(code); this.code=code; this.retry=retry;}
}
function invalid(code="format"){throw new MeterProblem(code);}
const unique=list=>Array.from(new Set(list));
function jsNames(s) {
  return unique(Array.from(s.matchAll(/(?:["'\x60]|\/)([A-Za-z0-9_-]+\.js)(?=["'\x60])/g),m=>m[1]));
}
export function identify(s) {
  for (const m of s.matchAll(/\bname\s*:\s*["'\x60]UsagePageQuery["'\x60]/g)){
    const before=s.slice(Math.max(0,m.index-1200),m.index);
    const id=before.match(/\bid\s*:\s*["'\x60]([A-Za-z0-9+=_:/.~-]{4,700})["'\x60]\s*,\s*(?:metadata\s*:\s*\{[^{}]{0,400}\}\s*,\s*)?$/);
    if(id) return id[1];
  }
  return null;
}
// Only active membership metadata from getUsageInfo. The usage page groups
// TIER2 and TIER_NEON under Ultra without disclosing a multiplier.
const tiers=new Map([
  ["TIER1","Pro"],["TIER2","Ultra"],["TIER_NEON","Ultra"],["TIER_HELIUM","Plus"],
  ["FREE","Free"],["PRO","Pro"],["PLUS","Plus"],["ULTRA","Ultra"],
  ["ULTRA_5X","Ultra 5×"],["ULTRA_20X","Ultra 20×"]
]);
export function currentPlan(info) {
  const values=new Set();
  for(const field of [info?.subscriptionTier,info?.currentTier,info?.currentPlan,info?.activePlan]) {
    const raw=typeof field==="string"?field:field?.displayName;
    if(typeof raw!=="string" || raw.length>64) continue;
    const key=raw.trim().toUpperCase().replace(/×/g,"X").replace(/[()\s_-]+/g,"_")
      .replace(/_$/,"").replace(/^GOOGLE_AI_/,"");
    const plan=tiers.get(key);
    if(plan) values.add(plan);
  }
  if(values.has("Ultra 5×") || values.has("Ultra 20×")) values.delete("Ultra");
  return values.size===1?[...values][0]:undefined;
}
export function extract(s,now=Date.now()) {
  let payload;
  try {payload=JSON.parse(s.replace(/^\s*\)\]\}'\s*/,''));} catch {invalid();}
  const stack=[payload];
  let budget=18000, membership;
  while(stack.length && --budget) {
    const node=stack.pop();
    if(!node || typeof node!=="object") continue;
    const pools=node.getUsageInfo?.pools;
    const plan=currentPlan(node.getUsageInfo);
    if(plan) membership=plan;
    if(Array.isArray(pools)){
      const answer={};
      for (const [type,prefix,span] of [["GXU_FIVE_HOURLY","session",6],["GXU_WEEKLY","week",170]]){
        const row=pools.find(v=>v?.poolType===type);
        if(!row) continue;
        const pct=row.percentageUsed, at=Date.parse(row.gxu?.windowRefreshesAt);
        if(typeof pct!=="number" || !Number.isFinite(pct) || pct<0 || pct>1 || !Number.isFinite(at) ||
            at<=now || at>now+span*3600000) continue;
        answer[prefix]=100-Math.round(100*pct);
        answer[prefix+"Reset"]=Math.floor(at/1000);
      }
      if(Object.keys(answer).length) {
        if(plan) answer.plan=plan;
        return answer;
      }
    }
    for (const value of Object.values(node)) if(value && typeof value==="object") stack.push(value);
  }
  if(membership) return {plan:membership};
  invalid();
}

async function body(url,signal) {
  const stat=url.startsWith(assets);
  const api=url.startsWith(web+path+"?");
  if(!stat && !api && url!==web+"/usage") invalid();
  const r=await fetch(url,{
    credentials:stat?"omit":"include",
    redirect:"manual",referrerPolicy:"no-referrer",
    cache:stat?"default":"no-store",signal,
    headers:api?{Accept:"application/json"}:{}
  });
  if(r.type==="opaqueredirect" || r.status===401 || r.status===403) invalid("signin");
  if(r.status===429) {
    const raw=r.headers.get("Retry-After");
    const secs=Number(raw)||Math.ceil((Date.parse(raw)-Date.now())/1000)||120;
    throw new MeterProblem("limited",Math.min(86400,Math.max(60,secs)));
  }
  if(!r.ok) invalid(r.status>=500?"network":"format");
  if(api && (r.headers.get("content-type")||"").includes("text/html")) invalid("signin");
  const cap=api?1024*1024:8*1024*1024;
  if(Number(r.headers.get("content-length"))>cap) invalid();
  const result=await r.text();
  if(result.length>cap) invalid();
  return result;
}

// Bind only the signed-in user from the usage page. Other addresses can
// appear in help links or the account switcher. Rotate the salt per worker.
const salt=crypto.randomUUID();
export async function googleTag(page) {
  const matches=page.matchAll(/"oPEP7c"\s*:\s*"([\w.+-]{1,64}@[\w.-]{1,189})"/g);
  let email;
  for(const [,value] of matches) {
    if(email && value.toLowerCase()!==email) return;
    email=value.toLowerCase();
  }
  if(!email) return;
  const bytes=new TextEncoder().encode(salt+":"+email);
  const digest=await crypto.subtle.digest("SHA-256",bytes);
  return salt+":"+btoa(String.fromCharCode(...new Uint8Array(digest)));
}

export async function discover(signal,page=undefined) {
  page ??= await body(web+"/usage",signal);
  let id=identify(page);
  if(id) return id;
  const seen=new Set(), candidates=[];
  function queue(names,mode) {
    for(const f of names){
      if(!/^[\w-]{2,130}\.js$/.test(f) || seen.has(f)) continue;
      const score=/^UsagePage(Surface|Query)[-_]/.test(f)?0:
        /^UsagePageLoading-/.test(f)?1:
        /^usage-/.test(f)?2:
        /^UsagePage(?!Error)/.test(f)?3:
        /^islands-/.test(f)?4:
        mode==="route" && /^shared-/.test(f)?5: mode==="entry"?6:10;
      if(score>=10) continue;
      candidates.push({name:f,score});
      seen.add(f);
    }
    candidates.sort((a,b)=>a.score-b.score);
  }
  queue(jsNames(page).filter(n=>/^(UsagePage|usage-|islands-)/.test(n)),"page");
  queue(Array.from(page.matchAll(/<script\b[^>]*\bsrc=["']https:\/\/www\.gstatic\.com\/bg3\/boq-bard-web\/islands\/assets\/([\w-]+\.js)["']/gi),m=>m[1]),"entry");
  for(let n=0;n<12 && candidates.length;n++) {
    const candidate=candidates.shift();
    const source=await body(assets+candidate.name,signal);
    id=identify(source);
    if(id) return id;
    queue(jsNames(source),candidate.score<=3?"route":"chunks");
  }
  invalid(/accounts\.google\.com\/(?:ServiceLogin|v3\/signin)/i.test(page)?"signin":"format");
}

// Only a short-lived salted tag is retained in memory. No account address,
// page content or cookie is stored or sent to the native host.
let cachedId="", expires=0, cooldown=0, blockCode="", account;
export async function readMeter(){
  const time=Date.now();
  if(time<cooldown) throw new MeterProblem(blockCode,Math.ceil((cooldown-time)/1000));
  const signal=AbortSignal.timeout(17000);
  try {
    let hadCache=!!cachedId && expires>time;
    for(let i=0;i<2;i++){
      let page;
      if(!cachedId || expires<=time) {
        page=await body(web+"/usage",signal);
        cachedId=await discover(signal,page);
        expires=Date.now()+6*3600000;
      }
      const search=new URLSearchParams({query_signature:cachedId,variables:JSON.stringify(requestVariables)});
      try {
        const result=extract(await body(web+path+"?"+search,signal));
        const key=result.plan+"/"+result.weekReset;
        if(!result.plan) account=undefined;
        else if(page || account?.key!==key || time>=account.until) {
          account={key,until:time+900000};
          try {
            page ??= await body(web+"/usage",AbortSignal.any([signal,AbortSignal.timeout(3500)]));
            account.tag=await googleTag(page);
          } catch { /* Missing identity must never hide valid quota readings. */ }
        }
        if(account?.tag) result.googleTag=account.tag;
        return result;
      } catch(e) {
        if(e.code!=="format") throw e;
        cachedId="";
        if(!hadCache || i===1) throw e;
        hadCache=false;
      }
    }
  } catch(e) {
    account=undefined;
    const code=e instanceof MeterProblem?e.code:"network";
    const delay=e.retry || (code==="signin"?120:code==="format"?180:12);
    cooldown=Date.now()+delay*1000;
    blockCode=code;
    throw new MeterProblem(code,delay);
  }
  invalid();
}
