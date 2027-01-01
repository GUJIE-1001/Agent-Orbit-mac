// activeTab grants access only after a click. Check this allowlist both before
// injection and inside the selected document in case the tab navigated.
export const planHosts = Object.freeze({
  "grok.com":"grok", "www.kimi.com":"kimi", "kimi.com":"kimi", "www.kimi.ai":"kimi", "kimi.ai":"kimi",
  "www.qianwen.com":"qwen", "qianwen.com":"qwen", "www.doubao.com":"doubao", "doubao.com":"doubao",
  "www.bigmodel.cn":"glm", "bigmodel.cn":"glm", "zcode.z.ai":"glm",
  "platform.minimax.cn":"minimax", "platform.minimaxi.com":"minimax", "platform.minimax.io":"minimax",
  "console.bce.baidu.com":"baidu", "console.cloud.tencent.com":"tencent"
});

// Chrome serializes this function into an isolated world, without module
// bindings. The worker passes planHosts explicitly and never passes a fixture.
export function readVisible(expected, fixture, sources = planHosts) {
  const page = fixture || location;
  if (page.protocol !== "https:" || page.port || !Object.hasOwn(sources,page.hostname)) return null;
  const provider = sources[page.hostname];
  if (expected && provider !== expected) return null;
  const now=fixture?.now??Date.now();
  let text=fixture?.text;
  if (!fixture) {
    const visible=el=>el.getClientRects().length && getComputedStyle(el).visibility==="visible";
    const dialogs=Array.from(document.querySelectorAll('dialog[open],[role="dialog"],[aria-modal="true"]')).filter(visible);
    const root=dialogs.at(-1) || document.querySelector("main") || document.body;
    if (!root || !visible(root)) return null;
    const chat='[data-message-id], [data-message-author-role], [data-testid="conversation-turn"], [data-role="assistant"], [contenteditable="true"], textarea';
    if (Array.from(root.querySelectorAll(chat)).some(visible)) return null;
    text=root.innerText;
  }
  if (!text || text.length>40000 || !/订阅|额度|套餐|用量|weekly (?:supergrok )?limit|usage|subscription|配额|quota|limit/i.test(text)) return null;
  const s=text.replace(/\s+/g," ").replace(/％/g,"%");
  const pattern=/(?<!\d)5\s*[- ]?\s*(?:小时|h(?:ours?)?\b)|本周|每周|周(?:额度|用量|限额)|(?<!\d)7\s*(?:天|days?)|weekly(?: supergrok)?|本月|月度|当月|每月|订阅月|monthly|本期|当期|每日|daily/gi;
  const resetLabel=/(?:重置|刷新|恢复|resets?|refresh(?:es)?)(?:时间|日期|于| in| on| at)?\s*[:：]?\s*/i;
  const matches=[...s.matchAll(pattern)].filter(m=>{
    // A countdown such as "resets in 5 hours" is not another budget window.
    if (!/^[57]/.test(m[0])) return true;
    const prior=s.slice(Math.max(0,m.index-24),m.index);
    return !/(?:重置|刷新|恢复|resets?|refresh(?:es)?)(?:时间|于| in)?\s*[:：]?\s*$/i.test(prior)
        && !/^\s*后(?:重置|刷新|恢复)/.test(s.slice(m.index+m[0].length));
  });
  if (!matches.length && ["kimi","doubao","baidu","tencent"].includes(provider)) matches.push({index:0,0:"本期"});
  const windows=[];
  const minutesOf=str=>/^5/.test(str)?300:/每日|daily/i.test(str)?1440:/周|^7|weekly/i.test(str)?10080:/本期|当期/.test(str)?0:43200;
  function resetTime(tail, minutes) {
    const label=tail.match(resetLabel);
    if (!label) return;
    const before=tail.slice(0,label.index);
    const after=tail.slice(label.index+label[0].length).trim();
    // Support both "刷新时间 3 小时" and "3 小时后刷新".
    const prior=before.match(/((?:\d+\s*(?:天|小时|分钟|分)\s*)+)后\s*$/);
    const t=prior?.[1] || after;
    const offset=t.match(/^(?:(\d{1,3})\s*(?:天|d(?:ays?)?)\s*,?\s*)?(?:(\d{1,3})\s*(?:小时|h(?:ours?)?)\s*,?\s*)?(?:(\d{1,3})\s*(?:分钟|分|m(?:in(?:utes?)?)?))?/i);
    const delta=offset.slice(1).reduce((sum,n,i)=>sum+(Number(n)||0)*[1440,60,1][i],0);
    const local=new Date(now);
    let end=0;
    if (delta>0) end=now+delta*60000;
    else {
      const date=t.match(/^(?:(\d{4})[年\/.\-])?(\d{1,2})[月\/.\-](\d{1,2})日?(?:\s+|T)(\d{1,2}):(\d{2})(?::\d{2})?/);
      const en=t.match(/^(?:(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun)\w*,?\s+)?([A-Za-z]+)\s+(\d{1,2})(?:,? (\d{4}))?,? (?:at )?(\d{1,2}):(\d{2})\s*(AM|PM)?/i);
      const clock=t.match(/^(今天|明天|today|tomorrow)?\s*(?:at )?(\d{1,2}):(\d{2})\s*(AM|PM)?/i);
      if (date || en || (clock && minutes<=1440)) {
        const year=date?.[1] || en?.[3];
        const names=["jan","feb","mar","apr","may","jun","jul","aug","sep","oct","nov","dec"];
        const month=date?+date[2]-1:en?names.indexOf(en[1].slice(0,3).toLowerCase()):local.getMonth();
        const day=date?+date[3]:en?+en[2]:local.getDate();
        let hour=+(date?.[4]??en?.[4]??clock[2]);
        const minute=+(date?.[5]??en?.[5]??clock[3]);
        const ampm=en?.[6] || clock?.[4];
        if (month<0 || month>11 || hour>23 || minute>59 || (ampm && (hour<1 || hour>12))) return;
        if (ampm) hour=hour%12+(/^pm$/i.test(ampm)?12:0);
        const d=new Date(+(year||local.getFullYear()),month,day,hour,minute);
        if (d.getDate()!==day || d.getMonth()!==month) return;
        const suffix=t.slice((date||en||clock)[0].length);
        const zone=suffix.match(/^\s*(?:\(\s*)?(?:北京时间|Z\b|(?:UTC|GMT)?([+-])(\d\d?)(?::?(\d{2}))?\b|UTC\b|GMT\b)/i);
        if (zone) {
          const shift=zone[0].includes("北京时间")?480:(zone[1]==="-"?-1:1)*((+zone[2]||0)*60+(+zone[3]||0));
          end=Date.UTC(d.getFullYear(),month,day,hour,minute)-shift*60000;
        } else end=+d;
        if (clock && (/明天|tomorrow/i.test(clock[1]) || (!clock[1] && end<=now))) end+=86400000;
        else if (end<=now && !year && !clock) {
          const next=new Date(end);
          next.setFullYear(next.getFullYear()+1);
          end=+next;
        }
      }
    }
    if (end>now && end-now<=(minutes+(minutes===43200?2880:120))*60000) return end;
  }
  for (let i=0; i<matches.length; i++) {
    const m=matches[i], minutes=minutesOf(m[0]);
    if (windows.some(w=>w.minutes===minutes)) continue;
    const tail=s.slice(m.index, Math.min(m.index+190,matches[i+1]?.index??Infinity));
    const pct=tail.match(/(?<![\d.+-])(\d{1,3}(?:\.\d+)?)\s*%/);
    // A unit and an explicit used/remaining label distinguish counts from
    // dates, prices, context lengths, and an unlabelled fraction.
    const pair=tail.match(/(?<![\d.,+\-])(\d{1,3}(?:,\d{3})+|\d{1,12})\s*(?:\/|／|of)\s*(\d{1,3}(?:,\d{3})+|\d{1,12})\s*(次|条|点|积分|requests?\b|messages?\b|credits?\b|tokens?\b)/i);
    const field=pair && (!pct || pair.index<pct.index) ? pair : pct;
    if (!field || field.index>65) continue;
    const context=tail.slice(0,field.index);
    if (/cache|缓存|命中|折扣|discount|\boff\b/i.test(context)) continue;
    const suffix=tail.slice(field.index+field[0].length);
    if (/^\s*(?:off\b|折扣|优惠)/i.test(suffix)) continue;
    const left=/剩余|可用|remaining|\bleft\b/i.test(context) || /^\s*(?:left|remaining|剩余|可用)/i.test(suffix);
    const used=/已用|消耗|已使用|使用了|\bused\b/i.test(context) || /^\s*(?:used|已用|已使用)/i.test(suffix);
    if (left && used) continue;
    if (!left && !used && !/usage|用量|使用率|使用比例/i.test(context) &&
        !(provider==="grok" && /weekly (?:supergrok )?limit/i.test(context))) continue;
    const window={minutes};
    if (field===pair) {
      if (!left && !used) continue;
      const count=Number(pair[1].replaceAll(",","")),total=Number(pair[2].replaceAll(",",""));
      if (count>total || !total || total>1e12) continue;
      window.used=left ? total-count : count;
      window.total=total;
      window.unit=/^token/i.test(pair[3])?"tokens":/^(?:积分|点|credit)/i.test(pair[3])?"credits":/^(?:条|message)/i.test(pair[3])?"messages":"requests";
      window.usedPercent=100*(window.used/total);
    } else {
      if (+pct[1]>100) continue;
      window.usedPercent=left?100-Number(pct[1]):Number(pct[1]);
    }
    const reset=resetTime(tail,minutes||43200);
    if (reset) window.reset=reset;
    windows.push(window);
  }
  return windows.length?{provider,windows:windows.slice(0,4)}:null;
}
