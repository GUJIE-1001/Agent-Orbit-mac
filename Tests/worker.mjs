// Load the real worker in a fake Chrome environment. The only permitted
// actions are native messaging, a user-authorized subscription document,
// toolbar updates and a reconnect alarm. No real account data is read.
import {strict as assert} from "node:assert";
const events=()=>{ const listeners=[]; return {
    addListener(fn){listeners.push(fn)},
    async fire(...args){await Promise.all(listeners.map(f=>f(...args)))}
};};
const ports=[],alarms=[],messages=[],injections=[],badges=[];
const page={hostname:"www.kimi.com",protocol:"https:",text:"订阅 剩余额度 80% 下次刷新时间 3 天"};
let documentId="A",watching=false,focused=false;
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
    runtime:{id:"test-extension",onMessage:events(),onInstalled:events(),onStartup:events(),connectNative(name){
        assert.equal(name,"local.clearlove.agentisland.gemini");
        const port={onMessage:events(),onDisconnect:events(),postMessage(msg){messages.push(msg)}};
        ports.push(port);return port;
    }},
    alarms:{onAlarm:events(),create(...args){alarms.push(args)}},
    tabs:{onRemoved:events(),onUpdated:events(),async update(id,options){
        assert.equal(id,8);assert.deepEqual(options,{active:true});return {windowId:42}
    }},
    windows:{async update(id,options){assert.equal(id,42);assert.equal(options.focused,true);focused=true}},
    scripting:{async executeScript({target,func,args}){
        injections.push(target);
        assert.equal(target.tabId,8);
        if(func.name==="observeTurns") return [{result:watching,documentId}];
        if(args.length===1) return [{result:args[0]==="chat.deepseek.com",documentId}];
        assert.equal(args[1],null);
        const result=func(args[0],page,args[2]);
        return [{result,documentId}];
    }},
    action:{onClicked:events(),async setTitle({title}){assert.ok(title.startsWith("Agent Orbit"))},
            async setBadgeText(badge) {badges.push(badge)}}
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


const click=url=>chrome.action.onClicked.fire({id:8,url});
const query=async (provider="kimi")=>{
    await ports[1].onMessage.fire({op:"plan",id:15,provider});
    return messages.at(-1);
};
const unavailable={id:15,error:"unavailable"};
assert.deepEqual(await query(),unavailable);
for(const url of ["https://unrelated.invalid/","http://www.kimi.com/","https://www.kimi.com:8080/","https://www.kimi.com.evil.invalid/"]) {
    await click(url);
}
assert.equal(injections.length,0);
const url="https://www.kimi.com/";
await click(url);
assert.deepEqual(badges.at(-1),{tabId:8,text:"OK"});
assert.deepEqual(injections,[{tabId:8}]);
assert.deepEqual(await query("grok"),unavailable);
assert.equal(injections.length,1);
page.text="订阅 剩余额度 32%";
assert.deepEqual(await query(),{id:15,provider:"kimi",windows:[{minutes:0,usedPercent:68}]});
page.text="订阅 5 小时额度 已使用 3/15 次";
assert.deepEqual(await query(),{id:15,provider:"kimi",windows:[{minutes:300,used:3,total:15,unit:"requests",usedPercent:20}]});
assert.deepEqual(injections.at(-1),{tabId:8,documentIds:["A"]});
documentId="B";
assert.deepEqual(await query(),unavailable);
await click(url);
await chrome.tabs.onUpdated.fire(8,{status:"loading"});
assert.deepEqual(await query(),unavailable);
await click(url);
await chrome.tabs.onRemoved.fire(8);
assert.deepEqual(await query(),unavailable);
assert.equal(queries,3);
console.log("PASS selected tab and document only, no untrusted script injection, disconnect on navigation or close");

watching=true;
const chat="https://chat.deepseek.com/";
const sender={tab:{id:8},frameId:0,id:"test-extension",documentId,url:chat};
const key="44d86022-6377-46b7-9e7a-08cc04ce004a";
const turn={op:"turn",provider:"deepseek",key,state:"running"};
const send=(event,from=sender)=>chrome.runtime.onMessage.fire(event,from);
const before=messages.length;
await send(turn);
await click(chat);
assert.equal(badges.at(-1).text,"ON");
await send(turn,{...sender,frameId:1});
await send(turn,{...sender,documentId:"elsewhere"});
await send(turn,{...sender,url:"https://chat.deepseek.com.example.invalid/"});
await send({...turn,key:"plain text"});
await send({...turn,state:"accepted"});
await send({...turn,provider:"kimi"});
assert.equal(messages.length,before);
await send({...turn,text:"PRIVATE",tokens:99});
assert.deepEqual(messages.at(-1),turn);
const question={...turn,state:"question",request:"e803d057-b9fa-4a2e-8ef5-1153b3089a7a"};
await send({...question,body:"PRIVATE"});
assert.deepEqual(messages.at(-1),question);
await ports[1].onMessage.fire({op:"reveal",id:28,key});
assert.deepEqual(messages.at(-1),{id:28,visible:true});
assert.ok(focused);
await send({...turn,state:"done",tokens:429});
assert.deepEqual(messages.at(-1),{...turn,state:"done",tokens:429});
await send(turn);
await chrome.tabs.onRemoved.fire(8);
assert.deepEqual(messages.at(-1),{...turn,state:"cleared"});
await ports[1].onMessage.fire({op:"reveal",id:29,key});
assert.deepEqual(messages.at(-1),{id:29,visible:false});
assert.equal(queries,3);
console.log("PASS selected chat only, strict sender and event schema, tab reveal, no text forwarding and removal");

// A stale app or a click on the platform cannot initiate a history read.
const seen=[messages.length,injections.length,queries,badges.length];
await click("https://platform.deepseek.com/usage");
await ports[1].onMessage.fire({op:"deep",id:401,start:1672531200,end:1672617600,tz:0});
assert.deepEqual([messages.length,injections.length,queries,badges.length],seen);
console.log("PASS retired platform command and usage-page click do nothing");
