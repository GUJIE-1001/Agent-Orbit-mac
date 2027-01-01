import {observeTurns} from "./turns.js";
import {planHosts,readVisible} from "./plans.js";
import {readMeter} from "./meter.js";
const selected = new Map();
const host="local.clearlove.agentisland.gemini";
let port=null, outstanding=false, failures=0;
const retry="island-link-reconnect";
function title(text){chrome.action.setTitle({title:"Agent Orbit · "+text}).catch(()=>{});}
function openLink(){
  if(port) return;
  const here=chrome.runtime.connectNative(host);
  port=here;
  here.onMessage.addListener(async packet=>{
    if(here!==port || !["usage","plan","reveal"].includes(packet?.op) || !Number.isSafeInteger(packet.id) || outstanding) return;
    outstanding=true;
    failures=0;
    let message={id:packet.id};
    try {
      if (packet.op==="reveal") {
        message.visible=await reveal(packet.key).catch(()=>false);
      } else if (packet.op==="plan") {
        const link=selected.get(packet.provider);
        const info=link && await readTab(link,packet.provider).catch(()=>null);
        if(info && selected.get(packet.provider)===link) {
          message.provider=packet.provider;
          message.windows=info.windows;
        } else message.error="unavailable";
      } else {
        const meter=await readMeter();
        message={...message,...meter};
        title("本次剩余 "+(meter.session??"—")+"% · 本周剩余 "+(meter.week??"—")+"%");
      }
    } catch(e) {
      message.error=e.code||"network";
      message.retry=e.retry||30;
      title(({signin:"请检查 Gemini 登录",format:"用量数据格式变化",limited:"稍后重试"})[message.error]||"暂时无法刷新");
    } finally {outstanding=false;}
    if(port===here) here.postMessage(message);
  });
  here.onDisconnect.addListener(()=>{
    void chrome.runtime.lastError;
    if(port!==here) return;
    port=null;
    title("等待本机连接");
    chrome.alarms.create(retry,{delayInMinutes:Math.min(15,2**Math.min(4,failures++))});
  });
  title("已启动，等待用量请求");
}
chrome.runtime.onInstalled.addListener(openLink);
chrome.runtime.onStartup.addListener(openLink);
chrome.alarms.onAlarm.addListener(a=>{if(a.name===retry) openLink();});
async function readTab(link,provider) {
  const target={tabId:link.tabId};
  if(link.documentId) target.documentIds=[link.documentId];
  const [frame]=await chrome.scripting.executeScript({target,func:readVisible,args:[provider,null,planHosts]});
  if (!frame?.documentId || frame.result?.provider!==provider || !Array.isArray(frame.result.windows)) return null;
  if (link.documentId && link.documentId!==frame.documentId) return null;
  link.documentId=frame.documentId;
  return frame.result;
}
// A plan click authorizes its usage document only. On a chat document,
// observeTurns asks separately before enabling a control-only observer.
const chatHosts=Object.freeze({
  "grok.com":"grok","chat.deepseek.com":"deepseek","www.kimi.com":"kimi","kimi.com":"kimi",
  "www.kimi.ai":"kimi","kimi.ai":"kimi","www.qianwen.com":"qwen","qianwen.com":"qwen",
  "www.doubao.com":"doubao","doubao.com":"doubao","chatglm.cn":"glm","chat.z.ai":"glm",
  "agent.minimax.cn":"minimax","agent.minimaxi.com":"minimax","agent.minimax.io":"minimax",
  "hunyuan.tencent.com":"tencent","qianfan.cloud.baidu.com":"baidu"
});
const observers=new Map();
const uuid=value=>typeof value==="string" && /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i.test(value);
function post(event) {
  if(!port) openLink();
  try {port?.postMessage(event);} catch {}
}
function stopObservation(tabId) {
  const prior=observers.get(tabId);
  if(!prior) return;
  observers.delete(tabId);
  if(prior.key) post({op:"turn",provider:prior.provider,key:prior.key,state:"cleared"});
}
function forgetTab(tabId) {
  for (const [provider,value] of selected) if(value.tabId===tabId) selected.delete(provider);
  stopObservation(tabId);
}
function source(url) {
  try {
    const u=new URL(url);
    if(u.protocol==="https:" && !u.port && !u.username && !u.password) return u.hostname;
  } catch {}
}
// Only user-initiated activation of a document we are still observing.
// The host sends a random task UUID and cannot specify a URL or tab number.
async function reveal(key) {
  if(!uuid(key)) return false;
  for(const [tabId,link] of observers) {
    if(!link.documentId || (link.key!==key && link.last!==key)) continue;
    const target={tabId,documentIds:[link.documentId]};
    const [frame]=await chrome.scripting.executeScript({target,func:host=>location.hostname===host,args:[link.hostname]});
    if(frame?.documentId!==link.documentId || frame.result!==true || observers.get(tabId)!==link) return false;
    const tab=await chrome.tabs.update(tabId,{active:true});
    await chrome.windows.update(tab.windowId,{focused:true});
    return true;
  }
  return false;
}
function forward(link,event) {
  const ended=["done","failed","cancelled","cleared"].includes(event.state);
  if(ended && event.key!==link.key) return;
  if(!ended && link.key && event.key!==link.key) post({op:"turn",provider:link.provider,key:link.key,state:"cleared"});
  if(ended) link.last=event.key;
  link.key=ended?null:event.key;
  post(event);
}
chrome.runtime.onMessage.addListener((packet,sender)=>{
  const link=observers.get(sender.tab?.id),hostname=source(sender.url);
  if(!link || sender.id!==chrome.runtime.id || sender.frameId!==0 || !sender.documentId ||
     !Object.hasOwn(chatHosts,hostname) || hostname!==link.hostname ||
     packet?.op!=="turn" || packet.provider!==link.provider || !uuid(packet.key) ||
     !["running","permission","question","done","failed","cancelled","cleared"].includes(packet.state)) return;
  const event={op:"turn",provider:link.provider,key:packet.key,state:packet.state};
  if(["permission","question"].includes(event.state) && uuid(packet.request)) event.request=packet.request;
  if(["done","failed","cancelled"].includes(event.state) && Number.isSafeInteger(packet.tokens) &&
     packet.tokens>=0 && packet.tokens<=1e12) event.tokens=packet.tokens;
  // The initial observation can run before executeScript resolves.
  if(!link.documentId) {
    if(link.pending.length<8) link.pending.push([sender.documentId,event]);
  } else if(sender.documentId===link.documentId) forward(link,event);
});
chrome.tabs.onRemoved.addListener(forgetTab);
chrome.tabs.onUpdated.addListener((tabId,changes)=>{
  if(changes.status==="loading") forgetTab(tabId);
});
async function toggleObservation(tabId,hostname) {
  const provider=chatHosts[hostname];
  const link={hostname,provider,pending:[]};
  observers.set(tabId,link);
  const frames=await chrome.scripting.executeScript({target:{tabId},func:observeTurns,args:[provider,null,chatHosts]}).catch(()=>[]);
  const frame=frames[0];
  if(observers.get(tabId)!==link) return false;
  if(!frame?.documentId || frame.result!==true) {observers.delete(tabId);return false;}
  link.documentId=frame.documentId;
  for(const [doc,event] of link.pending) if(doc===link.documentId) forward(link,event);
  link.pending=[];
  return true;
}
chrome.action.onClicked.addListener(async tab=>{
  if(!port){failures=0;openLink();}
  if (!Number.isInteger(tab?.id)) return;
  const hostname=source(tab.url);
  if(!Object.hasOwn(planHosts,hostname) && !Object.hasOwn(chatHosts,hostname)) return;
  const provider=planHosts[hostname],link={tabId:tab.id};
  const monitoring=observers.has(tab.id);
  forgetTab(tab.id);
  const info=!monitoring && provider && await readTab(link,provider).catch(()=>null);
  if(info) selected.set(provider,link);
  const watching=!info && Object.hasOwn(chatHosts,hostname) && await toggleObservation(tab.id,hostname);
  title(info?"已连接 "+provider+" · 保持订阅页打开":watching?"任务提醒已开启 · 再次点击关闭":monitoring?"已停止任务提醒":"未连接 · 请在支持的页面点击");
  await chrome.action.setBadgeText({tabId:tab.id,text:info?"OK":watching?"ON":"—"}).catch(()=>{});
});
openLink();
