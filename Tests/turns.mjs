import {strict as assert} from "node:assert";
import {randomUUID} from "node:crypto";
import {observeTurns} from "../Browser/GeminiBridge/turns.js";

// No module scope survives chrome.scripting.executeScript.
const inject=(0,eval)("("+observeTurns.toString()+")");
const hosts=Object.freeze({"chat.deepseek.com":"deepseek","grok.com":"grok"});
class Element {
  constructor(tag,attr={},children=[]) {
    this.tagName=tag.toUpperCase();
    this.attr=attr;
    this.nodes=[];
    this.append(...children);
  }
  append(...children) {
    for (let child of children) {
      if (typeof child==="string") child={nodeType:3,nodeValue:child};
      child.parentElement=this;
      this.nodes.push(child);
    }
    return this;
  }
  remove(child) {this.nodes=this.nodes.filter(item=>item!==child);}
  getAttribute(name) {
    assert.ok(!["value","href","src"].includes(name));
    return this.attr[name]??null;
  }
  get innerText() {throw Error("flattened content");}
  get textContent() {throw Error("flattened content");}
  get value() {throw Error("input");}
  get childNodes() {
    if (this.secret) throw Error("message or input");
    return this.nodes;
  }
  get firstChild(){return this.childNodes[0];}
  getClientRects() {return this.hidden?[]:[{}];}
  contains(el) {return this===el || this.nodes.some(n=>n instanceof Element && n.contains(el));}
  matches(selector) {
    return selector.split(",").some(s=>{
      const tag=s.split("[")[0];
      if (tag && this.tagName!==tag.toUpperCase()) return false;
      for(const [,key,op,value] of s.matchAll(/\[([a-z-]+)(?:(\*?=)"([^"]*)"(?: i)?)?\]/g)) {
        const a=this.attr[key];
        if (a===undefined || (op==="=" && a!==value) || (op==="*=" && !a.includes(value))) return false;
      }
      return true;
    });
  }
  closest(selector) {return this.matches(selector)?this:this.parentElement?.closest(selector);}
  querySelectorAll(selector) {
    return this.nodes.filter(n=>n instanceof Element).flatMap(n=>[...(n.matches(selector)?[n]:[]),...n.querySelectorAll(selector)]);
  }
}
const el=(...args)=>new Element(...args);
const button=name=>el("button",{"aria-label":name});
const status=name=>el("div",{role:"status"},[name]);
const dialog=(name,...controls)=>el("dialog",{open:"","aria-label":name},controls);
function page() {
  const timers=new Map(), listeners=new Map(), sent=[];
  const field=el("textarea",{placeholder:"输入消息"},["private"]);
  field.secret=true;
  const action=button("Send message");
  const box=el("form",{},[field,action]);
  const hidden=button("停止生成");
  hidden.hidden=true;
  const chat=el("article",{"data-message-id":"private"},[button("Stop generating"),button("允许"),button("拒绝"),status("任务失败")]);
  for(const item of chat.nodes) item.secret=true;
  const root=el("body",{},[chat,box,hidden]);
  root.secret=true;
  let clock=0,serial=0;
  const w={
    field,box,root,action,sent,confirmed:0,accept:true,crypto:{randomUUID},
    document:{documentElement:root,querySelectorAll:root.querySelectorAll.bind(root)},
    location:{protocol:"https:",hostname:"chat.deepseek.com"},
    getComputedStyle(){return {visibility:"visible",display:"inline",opacity:"1"};},
    confirm(message) {assert.match(message,/星轨/);assert.match(message,/Orbit/);this.confirmed++;return this.accept;},
    MutationObserver:class {
      constructor(fn) {this.fn=fn;}
      observe(root,opts) {assert.equal(root,w.root);assert.equal(opts.characterData,undefined);w.change=this.fn;}
      disconnect() {w.change=null;}
    },
    setTimeout(fn,delay) {timers.set(++serial,{ts:clock+delay,fn});return serial;},
    clearTimeout(id){timers.delete(id);},
    advance(amount=220) {
      const to=clock+amount;
      for (;;) {
        const [id,job]=[...timers].sort((a,b)=>a[1].ts-b[1].ts)[0]??[];
        if (!job || job.ts>to) break;
        timers.delete(id);clock=job.ts;job.fn();
      }
      clock=to;
    },
    frames(){w.change();w.advance();},
    changeAction(name) {action.attr["aria-label"]=name;w.frames();},
    addEventListener(name,fn){assert.equal(name,"pagehide");listeners.set(name,fn);},
    removeEventListener(name,fn){assert.equal(listeners.get(name),fn);listeners.delete(name);},
    close(){listeners.get("pagehide")();},
    chrome:{runtime:{async sendMessage(data){sent.push(data);}}}
  };
  w.top=w;
  return w;
}
const run=w=>inject("deepseek",w,hosts);
for (const options of [{protocol:"http:"},{port:"8080"},{hostname:"chat.deepseek.com.evil"},
                      {hostname:"grok.com"},{hostname:"constructor"},{username:"user"},{password:"secret"}]) {
  const w=page();
  Object.assign(w.location,options);
  assert.equal(run(w),false);assert.equal(w.confirmed,0);
}
for (const alter of [w=>w.top={},w=>w.frameElement={},w=>w.field.hidden=true,w=>w.box.remove(w.action),
                     w=>w.field.attr.placeholder="Search",w=>w.root.remove(w.box)]) {
  const w=page();alter(w);
  assert.equal(run(w),false);assert.equal(w.confirmed,0);
}
const declined=page();
declined.accept=false;
const unrelated=el("button",{},["not part of the composer"]);
unrelated.secret=true;
declined.root.append(unrelated);
assert.equal(run(declined),false);assert.equal(declined.confirmed,1);
assert.equal(declined.change,undefined);
const w=page(), events=w.sent;
assert.equal(run(w),true);
assert.equal(w.confirmed,1);
w.advance();
assert.deepEqual(events,[]);
const decoys=[el("div",{},[button("Allow")]),el("div",{},[button("Deny")]),
  dialog("Settings",button("Allow"),button("Cancel")),dialog("Question",button("Submit"),el("input",{type:"text"})),
  el("div",{},["任务执行失败"]),status("Error"),status("Stopped"),status("Response complete")];
w.root.append(...decoys);
w.frames();
assert.deepEqual(events,[]);
w.action.attr["aria-label"]="停止生成";
for(let n=0;n<150;n++) w.change();
assert.equal(events.length,0);
w.advance();
const first=events[0];
assert.deepEqual(first,{op:"turn",provider:"deepseek",key:first.key,state:"running"});
assert.match(first.key,/^[a-f0-9-]{36}$/);
w.frames();
assert.equal(events.length,1);
w.changeAction("Send");
assert.equal(events.length,1); // old status cannot finish a fresh turn
w.changeAction("Stop generating");
for (const item of decoys) w.root.remove(item);
const access=dialog("权限请求",button("允许一次"),button("拒绝"));
w.root.append(access);w.frames();w.frames();
assert.equal(events.length,2);
assert.equal(events[1].state,"permission");assert.match(events[1].request,/^[a-f0-9-]{36}$/);
w.root.remove(access);
const ask=dialog("Waiting for your answer",el("input",{type:"radio"}),button("Submit"));
w.root.append(ask);w.frames();
assert.equal(events[2].state,"question");assert.notEqual(events[1].request,events[2].request);
w.root.remove(ask);w.frames();
const end=status("生成完成。"), count=el("output",{"aria-label":"本轮总用量：1,234 tokens"});
w.root.append(end,count);w.changeAction("发送");w.frames();w.advance(1500);
assert.deepEqual(events.map(e=>e.state),["running","permission","question","running","done"]);
assert.deepEqual(events.at(-1),{op:"turn",provider:"deepseek",key:first.key,state:"done",tokens:1234});
assert.ok(events.every(e=>e.key===first.key && !JSON.stringify(e).includes("private")));
w.root.remove(end);
w.changeAction("停止生成");
assert.notEqual(events.at(-1).key,first.key);
w.changeAction("发送");
w.advance(1500);
assert.equal(events.at(-1).state,"cleared");
w.changeAction("Stop response");
const failure=status("Task failed");
w.root.append(failure);w.changeAction("Send");
assert.equal(events.at(-1).state,"failed");
assert.equal(events.at(-1).tokens,undefined); // stale token counter
w.root.remove(failure);w.root.remove(count);
w.changeAction("Stop generating");
const stopped=status("已停止回答");
w.root.append(stopped,button("Total tokens 123456"),button("This turn total tokens: 2.3"));
w.changeAction("Send");
assert.equal(events.at(-1).state,"cancelled");assert.equal(events.at(-1).tokens,undefined);
w.root.remove(stopped);
w.root.append(ask);w.frames();
assert.equal(events.at(-1).state,"question");
w.root.remove(ask);w.root.append(end);w.frames();w.advance(1400);
assert.equal(events.at(-1).state,"cleared"); // prompt alone is not a running turn
w.changeAction("Stop generating");
assert.equal(run(w),false);
assert.equal(w.change,null);
assert.equal(w.confirmed,1);
assert.equal(events.at(-1).state,"cleared");
const before=events.length;w.advance(2000);assert.equal(before,events.length);
const other=page();
other.field.attr.placeholder="Ask Grok";
other.location.hostname="grok.com";
assert.ok(inject("grok",other,hosts));other.changeAction("Stop generating");
other.close();
assert.deepEqual(other.sent.map(e=>e.state),["running","cleared"]);
assert.equal(other.change,null);
console.log("PASS isolated browser turns, consent, exact hosts, no conversation/input reads, control groups, explicit endings, UUIDs, token scope and cleanup");
