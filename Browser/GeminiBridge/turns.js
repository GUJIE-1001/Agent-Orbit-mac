// Serialized by chrome.scripting.executeScript into the user-selected
// document's isolated world. No module bindings or page-world bridge.
export function observeTurns(expected, fixture, sources) {
  const w=fixture || window, page=w.location, doc=w.document;
  const authorized=()=>!!page && w.top===w && !w.frameElement && page.protocol==="https:" &&
    !page.port && !page.username && !page.password && typeof expected==="string" && expected.length>0 &&
    !!sources && Object.hasOwn(sources,page.hostname) && sources[page.hostname]===expected;
  if (!authorized() || !doc?.documentElement || !w.chrome?.runtime?.sendMessage) return false;
  const slot=Symbol.for("agent-orbit.turns");
  if (w[slot]) {w[slot]();return false;}

  const editor='textarea,[contenteditable="true"],[contenteditable=""],[contenteditable="plaintext-only"],input[role="textbox"]';
  const actions='button,[role="button"]';
  const statuses='[role="status"],[role="alert"],[data-testid="generation-status"],[data-testid="task-status"]';
  const panel='dialog[open],[role="dialog"],[role="alertdialog"],[role="group"],form';
  const excluded='article,nav,aside,pre,code,[hidden],[inert],[aria-hidden="true"],[role="log"],'+
    '[data-message-id],[data-message-author-role],[data-message-role],[data-role="assistant"],'+
    '[data-role="user"],[data-testid="conversation-turn"],[class*="markdown" i]';
  const visible=(item,field=false)=>{
    if (item.closest(excluded) || (!field && item.closest('textarea,input,select,[contenteditable],[role="textbox"]')) ||
        !item.getClientRects().length) return false;
    const style=w.getComputedStyle(item);
    return style.visibility==="visible" && style.display!=="none" && style.opacity!=="0";
  };
  function* elements(root,selector,max,field=false) {
    const list=root.querySelectorAll(selector);
    for (let i=list.length-1;i>=Math.max(0,list.length-max);i--) {
      if (visible(list[i],field)) yield list[i];
    }
  }
  const clean=s=>s && s.length<=120 ? s.trim().replace(/[.。!?！？:：]+$/,"").toLowerCase().replaceAll("’","'"):"";
  // Only short, direct UI labels. Never flatten a container, read an editor
  // value, resolve arbitrary aria-labelledby references, or inspect messages.
  function label(item) {
    for (const attr of ["aria-label","title"]) {
      const value=clean(item.getAttribute(attr));
      if (value) return value;
    }
    const nodes=item.childNodes;
    if (nodes.length>4) return "";
    let text="";
    for (const node of nodes) {
      if (node.nodeType===3) text+=node.nodeValue;
      else if (node.tagName==="SPAN" && node.childNodes.length===1 && node.firstChild.nodeType===3 && visible(node)) {
        text+=node.firstChild.nodeValue;
      }
    }
    return clean(text);
  }
  const words=new Map();
  function controls(key,labels) {for (const name of labels.split("|")) words.set(name,key);}
  controls("running","停止生成|停止回答|停止输出|停止回复|停止响应|停止执行|停止推理|停止任务|stop generating|stop streaming|stop generating response|stop response|stop reply|stop responding|stop execution|stop task");
  controls("send","发送|发送消息|发送提示|send|send message|send prompt");
  controls("allow","允许|批准|授权|allow|approve|authorize");
  controls("once","允许一次|仅允许一次|允许本次操作|允许此操作|允许执行|本次允许|仅本次允许|始终允许|同意执行|本次授权|允许本次会话|allow once|allow this action|approve once|allow for this session|allow this time|always allow|allow execution");
  controls("deny","拒绝|拒绝执行|不允许|不同意|拒绝授权|deny|decline|reject|don't allow|do not allow");
  controls("cancel","取消|cancel");
  controls("answer","提交回答|提交答案|提交选择|submit answer|submit answers|submit response");
  controls("submit","提交|继续|submit|continue");
  controls("skipQuestion","跳过此问题|跳过问题|skip question|skip this question");
  controls("skip","跳过|skip");
  const headings=new Map();
  for (const name of ["权限请求","需要授权","请求授权","请求权限","授权确认","需要你确认权限","等待授权","permission required","permission requested","approval required","permission request"]) headings.set(name,"permission");
  for (const name of ["需要你回答","需要你的回答","等待你的回答","等待用户回答","请回答以下问题","请回答问题","请补充信息","需要你选择","等待用户输入","请回答","waiting for your answer","answer required","user input required","please answer the following questions","question for you"]) headings.set(name,"question");
  const ends=new Map();
  for (const name of ["回复已完成","已完成回复","回答完成","生成完成","已生成完毕","任务已完成","任务执行完成","generation complete","response complete","response completed","finished responding","task completed"]) ends.set(name,"done");
  for (const name of ["生成失败","回复失败","回复生成失败","回答生成失败","任务执行失败","任务失败","执行任务失败","generation failed","response failed","response generation failed","task failed","task execution failed"]) ends.set(name,"failed");
  for (const name of ["已停止生成","已停止回答","已停止回复","已取消生成","已取消任务","任务已取消","任务已停止","response stopped","generation stopped","generation cancelled","generation canceled","task cancelled","task canceled","task stopped"]) ends.set(name,"cancelled");

  function total(text) {
    const match=text.match(/^(?:本次|本轮|本条)(?:回复|回答|任务)?(?:总用量|共计|总计|总消耗)\s*[:：]?\s*(\d{1,3}(?:,\d{3})+|\d+)\s*tokens?$/) ||
      text.match(/^(?:this (?:turn|response|reply|task)\s+total tokens|total tokens (?:for )?this (?:turn|response|reply|task))\s*:?\s*(\d{1,3}(?:,\d{3})+|\d+)$/);
    if (!match) return;
    const n=Number(match[1].replaceAll(",",""));
    if (Number.isSafeInteger(n) && n>0 && n<=1e12) return n;
  }
  function button(item) {
    let key=words.get(label(item));
    if (!key) {
      const id=item.getAttribute("data-testid");
      if (id==="stop-generating-button" || id==="stop-response-button") key="running";
      if (id==="send-button" || id==="send-message-button") key="send";
    }
    if ((item.disabled || item.getAttribute("aria-disabled")==="true") && !["send","submit","answer"].includes(key)) return;
    return key;
  }
  function composer(buttons) {
    for (const field of elements(doc,editor,12,true)) {
      if (field.closest('dialog,[role="dialog"],[role="alertdialog"]')) continue;
      const chat=["aria-label","placeholder","data-placeholder","data-testid","id"].some(attr=>
        /发(?:送)?消息|输入消息|输入(?:你的|您的)?问题|提问|问问|问一下|问我|聊一聊|对话|\b(?:chat|message|ask|prompt|composer)\b/i.test(field.getAttribute(attr)||""));
      if (!chat) continue;
      let group=field.parentElement;
      for (let depth=0;group && depth<6;depth++,group=group.parentElement) {
        if (["MAIN","BODY","HTML"].includes(group.tagName)) break;
        const nearby=buttons ?? [...elements(group,actions,16)].map(el=>[el,button(el)]);
        const hits=nearby.filter(([el,key])=>(key==="send" || key==="running") && group.contains(el));
        if (hits.length) return {running:hits.some(([,key])=>key==="running"),ready:hits.some(([,key])=>key==="send")};
      }
    }
    return null;
  }
  function prompt(buttons) {
    const groups=new Map();
    for (const [el,key] of buttons) {
      if (!key || key==="running" || key==="send") continue;
      const group=el.parentElement;
      if (!group || ["MAIN","BODY","HTML"].includes(group.tagName)) continue;
      if (!groups.has(group)) groups.set(group,new Set());
      groups.get(group).add(key);
    }
    let question=false;
    for (const [group,keys] of groups) {
      const has=k=>keys.has(k);
      const box=group.closest(panel);
      let title=headings.get(clean(box?.getAttribute("aria-label")));
      if (box && !title) {
        for (const el of elements(box,'[role="heading"],h1,h2,h3',4)) {
          if (el.closest(panel)===box && (title=headings.get(label(el)))) break;
        }
      }
      if ((has("deny") && (has("allow") || has("once"))) ||
          (has("cancel") && (has("once") || (has("allow") && title==="permission")))) return "permission";
      if (has("answer") && has("skipQuestion")) question=true;
      if (title==="question" && (has("submit") || has("answer"))) {
        const input='textarea,[contenteditable="true"],[role="textbox"],input[type="text"],input[type="radio"],input[type="checkbox"]';
        if (has("skip") || has("skipQuestion") || [...elements(box,input,8,true)].some(el=>el.closest(panel)===box)) question=true;
      }
    }
    return question?"question":null;
  }
  const buttons=()=>[...elements(doc,actions,120)].map(el=>[el,button(el)]);
  // Do not prompt on generic websites, settings pages, search boxes, or
  // dialogs without a recognizable composer and a nearby send/stop control.
  if (!composer(null)) return false;
  if (!w.confirm("允许星轨在此页识别任务提醒？仅向本机发送状态、随机编号及明确标注的单次 Token 总量，不读取对话或输入内容。再次点击扩展可关闭。\n\nEnable Orbit task alerts on this page? Only status, random IDs and explicit per-turn token counts go to this Mac. Chat and input text stay unread. Click the extension again to stop.")) return false;
  if (!authorized()) return false;

  let key=null,state=null,ran=false,stale=null,baseline=null;
  let timer=null,settle=null,closed=false;
  function post(next,tokens) {
    if (next===state || (!key && next==="cleared")) return;
    key??=w.crypto.randomUUID();
    const message={op:"turn",provider:expected,key,state:next};
    if (next==="permission" || next==="question") message.request=w.crypto.randomUUID();
    if (tokens!==undefined && ["done","failed","cancelled"].includes(next)) message.tokens=tokens;
    state=next;
    if (next==="running") ran=true;
    if (!["running","permission","question"].includes(next)) {key=null;state=null;ran=false;baseline=null;stale=null;}
    try {w.chrome.runtime.sendMessage(message)?.catch(()=>stop(false));} catch {stop(false);}
  }
  function scan(final=false) {
    if (closed) return;
    if (!authorized()) {stop(false);return;}
    const keys=buttons(), editorState=composer(keys);
    if (!editorState && !key) return;
    const waiting=prompt(keys);
    const outcomes=new Set(), totals=[];
    for (const el of elements(doc,statuses,16)) {
      const text=label(el);
      if (ends.has(text)) outcomes.add(ends.get(text));
      const count=total(text);
      if (count!==undefined) totals.push({el,count});
    }
    for (const el of elements(doc,'output[aria-label],button[aria-label],[role="button"][aria-label]',80)) {
      const count=total(clean(el.getAttribute("aria-label")));
      if (count!==undefined) totals.push({el,count});
    }
    const end=outcomes.size===1?[...outcomes][0]:null, amount=totals.length===1?totals[0]:null;
    const next=waiting || (editorState?.running?"running":null);
    if (next) {
      if (settle!==null) {w.clearTimeout(settle);settle=null;}
      if (!key) {stale=end;baseline=amount;}
      if (!end) stale=null;
      if (!amount) baseline=null;
      post(next);
    } else if (key && ran && end && end!==stale) {
      const fresh=amount && (amount.el!==baseline?.el || amount.count!==baseline?.count);
      post(end,fresh?amount.count:undefined);
    } else if (key) {
      // A returning send button or vanished editor does not prove success.
      if (final) post("cleared");
      else if (settle===null) settle=w.setTimeout(()=>{settle=null;scan(true);},1200);
    }
  }
  function schedule() {
    if (!closed && timer===null) timer=w.setTimeout(()=>{timer=null;scan();},200);
  }
  const observer=new w.MutationObserver(schedule);
  function stop(send=true) {
    if (closed) return;
    closed=true;
    observer.disconnect();
    if (timer!==null) w.clearTimeout(timer);
    if (settle!==null) w.clearTimeout(settle);
    w.removeEventListener("pagehide",close);
    delete w[slot];
    if (send && authorized()) post("cleared");
  }
  function close() {stop();}
  w[slot]=close;
  w.addEventListener("pagehide",close,{once:true});
  observer.observe(doc.documentElement,{subtree:true,childList:true,attributes:true,
    attributeFilter:["aria-label","title","disabled","aria-disabled","aria-hidden","role","hidden","data-testid","class","style","open"]});
  schedule();
  return true;
}
