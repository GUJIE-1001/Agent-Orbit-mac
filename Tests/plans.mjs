import {strict as assert} from "node:assert";
import {planHosts,readVisible} from "../Browser/GeminiBridge/plans.js";
const now=+new Date(2026,11,30,11,30);
const site=(hostname,text,options={})=>({hostname,text,protocol:"https:",now,...options});
const parse=(host,text)=>readVisible(null,site(host,text));
const weekly="Usage Weekly SuperGrok Limit 10% of total Resets Friday, January 1 at 9:00 AM Chat 5%";
assert.deepEqual(parse("grok.com",weekly),{provider:"grok",windows:[
  {minutes:10080,usedPercent:10,reset:+new Date(2027,0,1,9)}
]});
const cn="我的订阅 5 小时额度 已使用 15.5％ 重置时间 2026年12月30日 15:00 "+
         "7 天用量 剩余 68% 2天后刷新 月度额度 消耗 41% 下次重置于 01月08日 03:00";
assert.deepEqual(parse("www.qianwen.com",cn),{provider:"qwen",windows:[
  {minutes:300,usedPercent:15.5,reset:+new Date(2026,11,30,15)},
  {minutes:10080,usedPercent:32,reset:now+2*86400000},
  {minutes:43200,usedPercent:41,reset:+new Date(2027,0,8,3)}
]});
assert.deepEqual(parse("www.kimi.com","订阅 剩余额度 82% 下次刷新时间 01/01 13:15"),{
  provider:"kimi",windows:[{minutes:0,usedPercent:18,reset:+new Date(2027,0,1,13,15)}]
});
assert.deepEqual(parse("www.doubao.com","额度 本周已使用 12/60 次"),{provider:"doubao",windows:[
  {minutes:10080,usedPercent:20,used:12,total:60,unit:"requests"}
]});
assert.deepEqual(parse("grok.com","Usage Weekly remaining 1,000 of 4,000 tokens"),{provider:"grok",windows:[
  {minutes:10080,usedPercent:75,used:3000,total:4000,unit:"tokens"}
]});
for (const text of ["额度 本周已用 50/0 次","额度 本周已用 101/100 次","额度 本月已用 8/12 12:00","订阅 每周 8/32 次","Weekly usage 15% off"]) {
  assert.equal(parse("www.kimi.com",text),null,text);
}
assert.deepEqual(parse("www.doubao.com","订阅与额度管理 本月消耗比例 7.5% 下次重置日期 01月03日"),{
  provider:"doubao",windows:[{minutes:43200,usedPercent:7.5}]
});
const source = "Usage 5-hour limit 13% used Resets in 2 hours, 30 minutes Weekly usage 86% remaining Resets in 5 hours";
for (const [host,provider] of Object.entries(planHosts)) {
  assert.deepEqual(parse(host,source),{provider,windows:[
    {minutes:300,usedPercent:13,reset:now+150*60000},
    {minutes:10080,usedPercent:14,reset:now+300*60000}
  ]});
}
assert.equal(parse("www.bigmodel.cn","用量 每日额度 已使用 0% 3 小时后重置").windows[0].reset,now+180*60000);
assert.equal(parse("grok.com","Weekly usage 25% Resets 2027-01-01 02:05 UTC+08:00").windows[0].reset,Date.UTC(2026,11,31,18,5));
assert.equal(parse("grok.com","Weekly usage 99% Resets in 30 days").windows[0].reset,undefined);
assert.equal(parse("grok.com","Weekly usage 99% Resets 2026-12-34 11:15").windows[0].reset,undefined);
assert.equal(parse("grok.com","Weekly usage 99% Resets 2026-12-31 13:98").windows[0].reset,undefined);
for (const host of ["grok.com.attacker.invalid","constructor","chat.deepseek.com","localhost","google.com"]) {
  assert.equal(parse(host,weekly),null);
}
for (const text of ["50% off","Weekly offer 30% off","Weekly usage 100.01%","Weekly usage -1%",
                    "Weekly subscription Save 25%","Weekly usage cache hit rate 90%","Weekly 5%","15小时额度 已使用 80%"]) {
  assert.equal(parse("grok.com",text),null,text);
}
assert.equal(readVisible("kimi",site("grok.com",weekly)),null);
assert.equal(readVisible("grok",site("grok.com",weekly,{protocol:"http:"})),null);
assert.equal(readVisible("grok",site("grok.com",weekly,{port:"445"})),null);
console.log("PASS selected subscription pages, multilingual quota directions and resets, strict hosts and invalid fields");
