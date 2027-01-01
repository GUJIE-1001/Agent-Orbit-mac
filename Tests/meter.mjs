import {strict as assert} from 'node:assert';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {extract,discover,identify,readMeter,currentPlan,googleTag} from '../Browser/GeminiBridge/meter.js';
const manifest=JSON.parse(readFileSync('Browser/GeminiBridge/manifest.json','utf8'));
const id=createHash('sha256').update(Buffer.from(manifest.key,'base64')).digest('hex').slice(0,32).replace(/./g,c=>String.fromCharCode(97+parseInt(c,16)));
assert.equal(id,readFileSync('Browser/Native/extension-id.txt','utf8').trim());
assert.deepEqual(manifest.permissions,['nativeMessaging','alarms','activeTab','scripting']);
assert.deepEqual(manifest.host_permissions,['https://gemini.google.com/*','https://www.gstatic.com/bg3/boq-bard-web/*']);
assert.equal(manifest.optional_host_permissions,undefined);
assert.ok(!manifest.content_security_policy.extension_pages.includes('platform.deepseek.com'));
assert.equal(manifest.content_scripts,undefined);
console.log('PASS stable extension identity and minimal permissions');
const active=JSON.stringify({oPEP7c:"TEST@example.invalid",support:"other@example.invalid"});
const tag=await googleTag(active);
assert.equal(tag.split(":")[1],createHash("sha256").update(tag.split(":")[0]+":test@example.invalid").digest("base64"));
assert.equal(await googleTag('{"oPEP7c":"test@example.invalid"}'),tag);
assert.notEqual(await googleTag('{"oPEP7c":"other@example.invalid"}'),tag);
assert.equal(await googleTag(active+'{"oPEP7c":"other@example.invalid"}'),undefined);
assert.equal(await googleTag('{"email":"test@example.invalid"}'),undefined);
assert.ok(!tag.includes("@"));
console.log("PASS only a unique signed-in account produces a session-specific comparison tag");
const now=Date.now();
const pool=(poolType,percentageUsed,span)=>({poolType,percentageUsed,gxu:{windowRefreshesAt:new Date(now+span).toISOString()}});
const response=(rows)=>")]}'\n"+JSON.stringify([{data:{viewer:{a:{rpcs:{getUsageInfo:{pools:rows,unrelated:'ignored'}}}}}}]);
const valid=response([pool('GXU_WEEKLY',0.02,6*86400000),pool('GXU_FIVE_HOURLY',0.23,600000),pool('OVERAGE_CREDITS',1,5e6)]);
const meter=extract(valid,now);
for(const [id,plan] of [["TIER1","Pro"],["TIER2","Ultra"],["TIER_NEON","Ultra"],["TIER_HELIUM","Plus"],["FREE","Free"]]){
  const getUsageInfo={subscriptionTier:id,pools:[]};
  const payload={data:{viewer:{if_can_see_usage_limits:{rpcs:{getUsageInfo}}}}};
  assert.deepEqual(extract(JSON.stringify(payload),now),{plan});
  getUsageInfo.pools.push(pool("GXU_WEEKLY",0.02,360000));
  assert.equal(extract(JSON.stringify(payload),now).plan,plan);
}
assert.equal(currentPlan({subscriptionTier:"USER_TIER_UNSPECIFIED"}),undefined);
console.log("PASS Gemini web tier enums with and without quota pools");
for(const [name,plan] of [["Google AI Pro","Pro"],["ULTRA_5X","Ultra 5×"],["Ultra (20×)","Ultra 20×"],["Ultra","Ultra"],["Google AI Plus","Plus"],["Free","Free"]]){
  const usage={getUsageInfo:{activePlan:{displayName:name},pools:[pool("GXU_WEEKLY",0.15,360000)]}};
  assert.equal(extract(JSON.stringify(usage),now).plan,plan);
}
assert.equal(currentPlan({currentPlan:"Pro",upgrade:{plan:"Ultra"}}),"Pro");
assert.equal(currentPlan({currentPlan:"Pro",currentTier:"Ultra"}),undefined);
assert.equal(currentPlan({offers:[{plan:"Pro"}],title:"Ultra",model:"Pro",name:"Pro",plan:"Upgrade to Pro"}),undefined);
console.log("PASS Gemini active subscriptions, conflicting labels and upgrade offers");
assert.deepEqual(meter,{week:98,weekReset:Math.floor((now+6*86400000)/1000),session:77,sessionReset:Math.floor((now+600000)/1000)});
assert.equal(extract(response([pool('GXU_FIVE_HOURLY',0,600000)]),now).session,100);
assert.equal(extract(response([pool('GXU_WEEKLY',1,600000)]),now).week,0);
for(const invalid of ['no','{}',response([pool('GXU_FIVE_HOURLY',0.1,-1000)]),response([pool('GXU_WEEKLY',110,400000)])]) {
  assert.throws(()=>extract(invalid,now),/format/);
}
console.log('PASS fraction conversion, field whitelist, expiry, out of range');
assert.equal(identify('{id:"fakeid",metadata:{},name:"Unrelated"}'),null);
const assets='https://www.gstatic.com/bg3/boq-bard-web/islands/assets/';
const files=new Map([['https://gemini.google.com/usage','<script src="'+assets+'islands-entry.js"></script>'],
 [assets+'islands-entry.js','import("./usage-19.js")'],
 [assets+'usage-19.js','import("./UsagePageSurface-x.js")'],
 [assets+'UsagePageSurface-x.js','import("./shared-query.js")'],
 [assets+'shared-query.js','{id:"2/fakeUsageId",metadata:{},name:"UsagePageQuery"}']]);
let stats={data:0,assets:0},limited=false,fixture=valid;
globalThis.fetch=async (url,options)=>{
  if(url.startsWith(assets)) assert.equal(options.credentials,'omit');
  else assert.equal(options.credentials,'include');
  if(files.has(url)){stats.assets++;return new Response(files.get(url));}
  assert.equal(new URL(url).origin,'https://gemini.google.com');
  assert.equal(new URL(url).searchParams.get('query_signature'),'2/fakeUsageId');
  stats.data++;
  return limited ? new Response('',{status:429,headers:{'Retry-After':'75'}}):new Response(fixture);
};
assert.equal(await discover(AbortSignal.timeout(1000)),'2/fakeUsageId');
assert.deepEqual(await readMeter(),meter);
const first=stats.assets;
assert.deepEqual(await readMeter(),meter);
assert.equal(stats.assets,first);
files.set("https://gemini.google.com/usage",active);
fixture=valid.replace('"getUsageInfo":{','"getUsageInfo":{"subscriptionTier":"TIER1",');
assert.deepEqual(await readMeter(),{...meter,plan:"Pro",googleTag:tag});
const reads=stats.assets;
assert.equal((await readMeter()).googleTag,tag);
assert.equal(stats.assets,reads);
files.set("https://gemini.google.com/usage",'{"oPEP7c":"other@example.invalid"}');
fixture=fixture.replace("TIER1","TIER2");
assert.notEqual((await readMeter()).googleTag,tag);
fixture=fixture.replace("TIER2","FREE");
files.set("https://gemini.google.com/usage","no account");
assert.deepEqual(await readMeter(),{...meter,plan:"Free"});
console.log("PASS account recheck after plan changes, reuse and missing identity");
limited=true;
await assert.rejects(readMeter,e=>e.code==='limited' && e.retry===75);
await assert.rejects(readMeter,e=>e.code==='limited' && e.retry>=74);
assert.equal(stats.data,7);
console.log('PASS metadata discovery, cache reuse, no repeated queries during backoff');

