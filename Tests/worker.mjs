// Load the real worker in a fake Chrome environment. The only permitted
// actions are native messaging, toolbar text updates and a reconnect alarm.
import {strict as assert} from "node:assert";
const events=()=>{ const listeners=[]; return {
    addListener(fn){listeners.push(fn)},
    async fire(...args){await Promise.all(listeners.map(f=>f(...args)))}
};};
const ports=[],alarms=[],messages=[];
let queries=0;
const usage={getUsageInfo:{pools:[{poolType:"GXU_WEEKLY",percentageUsed:.22,
    gxu:{windowRefreshesAt:new Date(Date.now()+4*86400000).toISOString()}}]}};
globalThis.fetch=async (url,options)=>{
    const address=new URL(url);
    assert.equal(address.origin,"https://gemini.google.com");
    assert.equal(options.credentials,"include");
    queries++;
    if(address.pathname==="/usage")return new Response('{id:"fixture",metadata:{},name:"UsagePageQuery"}');
    return Response.json(usage);
};
globalThis.chrome={
    runtime:{onInstalled:events(),onStartup:events(),connectNative(name){
        assert.equal(name,"local.clearlove.agentisland.gemini");
        const port={onMessage:events(),onDisconnect:events(),postMessage(msg){messages.push(msg)}};
        ports.push(port);return port;
    }},
    alarms:{onAlarm:events(),create(...args){alarms.push(args)}},
    action:{onClicked:events(),async setTitle({title}){assert.ok(title.startsWith("Agent Island"))}}
};
await import("../Browser/GeminiBridge/worker.js");
await chrome.runtime.onInstalled.fire();
await chrome.runtime.onStartup.fire();
await chrome.action.onClicked.fire();
assert.equal(ports.length,1);
await ports[0].onMessage.fire({op:"test",id:9});
await ports[0].onMessage.fire({op:"usage",id:"wrong"});
assert.equal(queries,0);
assert.deepEqual(alarms,[]);
await ports[0].onMessage.fire({op:"usage",id:11});
assert.equal(queries,2);
assert.equal(messages[0].week,78);
assert.deepEqual(Object.keys(messages[0]).sort(),["id","week","weekReset"]);
await ports[0].onDisconnect.fire();
assert.equal(alarms.length,1);
assert.deepEqual(alarms[0][1],{delayInMinutes:1});
await chrome.alarms.onAlarm.fire({name:alarms[0][0]});
assert.equal(ports.length,2);
assert.equal(queries,2);
await ports[1].onMessage.fire({op:"usage",id:12});
assert.equal(queries,3);
assert.equal(messages[1].id,12);
console.log("PASS worker idle, one port, requested reads only, reconnect without fetching");

