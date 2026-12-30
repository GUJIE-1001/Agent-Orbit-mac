import {readMeter} from "./meter.js";
const host="local.clearlove.agentisland.gemini";
let port=null, outstanding=false, failures=0;
const retry="island-link-reconnect";
function title(text){chrome.action.setTitle({title:"Agent Island · "+text}).catch(()=>{});}
function openLink(){
  if(port) return;
  const here=chrome.runtime.connectNative(host);
  port=here;
  here.onMessage.addListener(async packet=>{
    if(here!==port || packet?.op!=="usage" || !Number.isSafeInteger(packet.id) || outstanding) return;
    outstanding=true;
    failures=0;
    let message={id:packet.id};
    try {
      const meter=await readMeter();
      message={...message,...meter};
      title("本次剩余 "+(meter.session??"—")+"% · 本周剩余 "+(meter.week??"—")+"%");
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
chrome.action.onClicked.addListener(()=>{if(!port){failures=0;openLink();}});
openLink();
