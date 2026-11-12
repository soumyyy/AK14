extension TasteCommand {
    /// The A/B page. `__DATA__` is replaced with the pairs and rater. Two versions of one option are
    /// stacked with their sides shuffled; the rater picks the one they would post and can tap any
    /// slide to mark it for cutting. Same neutral surround and grease-pencil marks as the rate page.
    static let abPage = #"""
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Which would you post?</title>
<style>
:root{color-scheme:dark;--surround:#4a4a48;--raised:#565654;--line:#6b6b68;--ink:#f2f1ec;--muted:#bdbcb5;--pick:#a3d977;--same:#f4c542;--cut:#ff7f63}
*{box-sizing:border-box}
body{margin:0;background:var(--surround);color:var(--ink);font:15px/1.45 "Avenir Next","Segoe UI",system-ui,sans-serif}
header{display:flex;gap:14px 20px;align-items:center;flex-wrap:wrap;padding:16px 28px 12px}
h1{font-size:18px;font-weight:600;margin:0 auto 0 0}
label.name{display:flex;gap:8px;align-items:center;color:var(--muted)}
input,textarea{font:inherit;color:var(--ink);background:var(--raised);border:1px solid var(--line);border-radius:6px;padding:6px 10px}
input{width:9em}
#count{color:var(--muted);font-variant-numeric:tabular-nums}
button{font:inherit;color:var(--ink);cursor:pointer}
.plain{background:none;border:1px solid var(--line);border-radius:6px;padding:6px 12px}
.primary{background:var(--ink);color:#2b2b2a;border:0;border-radius:6px;padding:7px 14px;font-weight:600}
button:focus-visible,input:focus-visible,textarea:focus-visible{outline:2px solid var(--same);outline-offset:3px}
.strip{display:flex;gap:3px;padding:0 28px}
.strip button{flex:1;height:9px;border:0;border-radius:2px;background:var(--line);padding:0}
.strip button.done{background:var(--pick)}.strip button.current{outline:2px solid var(--ink);outline-offset:2px}
.version{display:flex;gap:16px;align-items:center;padding:14px 28px 0}
.version .mark{flex:none;width:5.2em}
.frame{position:relative;overflow-x:auto}
.frame .inner{position:relative;display:inline-block}
.frame img{display:block;height:min(30vh,250px);width:auto;max-width:none;border-radius:3px;cursor:crosshair}
.cutmark{position:absolute;top:0;bottom:0;pointer-events:none;border:3px solid var(--cut);border-radius:4px;background:rgba(255,127,99,.18)}
.cutmark::after{content:"cut";position:absolute;top:6px;left:8px;font-weight:700;color:var(--cut);font-size:13px}
.mark{position:relative;background:none;border:0;padding:10px 14px;font-size:24px;font-weight:600;line-height:1}
.mark kbd{font:500 12px/1 inherit;color:var(--muted);margin-left:6px;vertical-align:middle}
.mark::after{content:"";position:absolute;inset:-3px -6px;border:3px solid currentColor;border-radius:255px 18px 225px 18px/18px 225px 18px 255px;transform:rotate(-3deg) scale(.85);opacity:0;transition:opacity .16s,transform .16s}
.mark.on::after{opacity:1;transform:rotate(-3deg) scale(1)}
.mark.on{color:var(--pick)}.mark.same.on{color:var(--same)}
.row{display:flex;gap:24px;align-items:center;padding:16px 28px 0;flex-wrap:wrap}
.where{color:var(--muted)}
.note{padding:10px 28px}
textarea{width:min(100%,72ch);min-height:2.6em;resize:vertical}
nav{display:flex;gap:12px;align-items:center;padding:8px 28px 36px;flex-wrap:wrap}
.hint{color:var(--muted);font-size:13px;margin-left:8px}
@media (prefers-reduced-motion:reduce){.mark::after{transition:none}}
@media (max-width:600px){header,.strip,.version,.row,.note,nav{padding-left:16px;padding-right:16px}}
</style>
</head>
<body>
<header>
  <h1>Which would you post?</h1>
  <label class="name">Your name <input id="rater" autocomplete="off"></label>
  <span id="count"></span>
  <button class="primary" id="download">Download ratings</button>
</header>
<div class="strip" id="strip" aria-label="Pairs"></div>
<div class="version"><button class="mark" data-pick="top">Top<kbd>1</kbd></button><div class="frame"><div class="inner" id="topInner"><img id="top" alt=""></div></div></div>
<div class="version"><button class="mark" data-pick="bottom">Bottom<kbd>2</kbd></button><div class="frame"><div class="inner" id="bottomInner"><img id="bottom" alt=""></div></div></div>
<div class="row"><button class="mark same" data-pick="same">Same<kbd>3</kbd></button><span class="where" id="where"></span></div>
<div class="note"><textarea id="note" placeholder="Why (optional)"></textarea></div>
<nav>
  <button class="plain" id="prev">Previous</button>
  <button class="plain" id="next">Next</button>
  <span class="hint">Tap a slide to mark it for cutting. Keys: 1 top, 2 bottom, 3 same, arrows to move. Marks save in this browser.</span>
</nav>
<script>
const DATA=__DATA__;
const key='ak14-ab-'+DATA.id;
const pairs=DATA.pairs;
let st;try{st=JSON.parse(localStorage.getItem(key)||'null')}catch(e){st=null}
st=st||{rater:DATA.rater,marks:{},i:0};
const $=s=>document.querySelector(s);
const pk=p=>p.runID+'|'+p.option;
const save=()=>{try{localStorage.setItem(key,JSON.stringify(st))}catch(e){}};
const iso=()=>new Date().toISOString().replace(/\.\d{3}Z$/,'Z');
const markOf=p=>st.marks[pk(p)]||(st.marks[pk(p)]={cutsA:[],cutsB:[],note:''});
// Sheets are one row of 360 px slides with 12 px gaps.
const slideAt=(img,n,clientX)=>{const r=img.getBoundingClientRect(),x=(clientX-r.left)/r.width*(n*372+12);return Math.max(0,Math.min(n-1,Math.floor((x-6)/372)))};
for(const [i] of pairs.entries()){const b=document.createElement('button');b.title='Pair '+(i+1);b.addEventListener('click',()=>go(i-st.i));$('#strip').append(b)}

function side(p,pos){return (pos==='top')===(p.top==='a')?'a':'b'}
function drawCuts(pos){
  const p=pairs[st.i],m=st.marks[pk(p)]||{cutsA:[],cutsB:[]},s=side(p,pos),n=s==='a'?p.slidesA:p.slidesB,w=n*372+12;
  const inner=$('#'+pos+'Inner');inner.querySelectorAll('.cutmark').forEach(e=>e.remove());
  for(const i of (s==='a'?m.cutsA:m.cutsB)){const d=document.createElement('div');d.className='cutmark';d.style.left=((12+i*372)/w*100)+'%';d.style.width=(360/w*100)+'%';inner.append(d)}
}
function render(){
  const p=pairs[st.i],m=st.marks[pk(p)]||{};
  for(const pos of ['top','bottom']){const s=side(p,pos);$('#'+pos).src=s==='a'?p.sheetA:p.sheetB;$('#'+pos).alt=pos+' version, all slides in a row';drawCuts(pos)}
  for(const b of document.querySelectorAll('.mark')){const pos=b.dataset.pick,on=pos==='same'?m.winner==='same':m.winner&&m.winner===side(p,pos);b.classList.toggle('on',!!on);b.setAttribute('aria-pressed',!!on)}
  $('#where').textContent='Run '+p.run+' of '+DATA.runs+', pair '+(st.i+1)+' of '+pairs.length+'.';
  if(document.activeElement!==$('#note'))$('#note').value=m.note||'';
  [...$('#strip').children].forEach((b,i)=>{b.className=((st.marks[pk(pairs[i])]||{}).winner?'done':'')+(i===st.i?' current':'')});
  $('#count').textContent=pairs.filter(x=>(st.marks[pk(x)]||{}).winner).length+' of '+pairs.length+' picked';
  $('#prev').disabled=st.i===0;$('#next').disabled=st.i===pairs.length-1;
}
function go(d){st.i=Math.max(0,Math.min(pairs.length-1,st.i+d));save();render();window.scrollTo({top:0})}
function pick(pos){const p=pairs[st.i],m=markOf(p);m.winner=pos==='same'?'same':side(p,pos);m.decidedAt=iso();save();render()}
document.querySelectorAll('.mark').forEach(b=>b.addEventListener('click',()=>pick(b.dataset.pick)));
for(const pos of ['top','bottom'])$('#'+pos).addEventListener('click',e=>{
  const p=pairs[st.i],s=side(p,pos),m=markOf(p),k=s==='a'?'cutsA':'cutsB',i=slideAt(e.target,s==='a'?p.slidesA:p.slidesB,e.clientX);
  m[k]=m[k].includes(i)?m[k].filter(x=>x!==i):[...m[k],i].sort((x,y)=>x-y);save();render()});
$('#note').addEventListener('input',e=>{markOf(pairs[st.i]).note=e.target.value;save()});
$('#rater').value=st.rater;$('#rater').addEventListener('input',e=>{st.rater=e.target.value;save()});
$('#prev').addEventListener('click',()=>go(-1));$('#next').addEventListener('click',()=>go(1));
$('#download').addEventListener('click',()=>{
  const rater=(st.rater||'').trim().replace(/[^A-Za-z0-9_-]/g,'')||'owner';
  const out=pairs.filter(p=>(st.marks[pk(p)]||{}).winner).map(p=>{const m=st.marks[pk(p)];
    return {runID:p.runID,option:p.option,a:DATA.a,b:DATA.b,winner:m.winner,cutsA:m.cutsA,cutsB:m.cutsB,note:(m.note||'').trim()||null,rater,decidedAt:m.decidedAt||iso()}});
  const a=document.createElement('a');a.href=URL.createObjectURL(new Blob([JSON.stringify(out,null,2)],{type:'application/json'}));
  a.download='preferences-'+rater+'.json';a.click();URL.revokeObjectURL(a.href)});
document.addEventListener('keydown',e=>{
  if(e.target.matches('input,textarea')||e.metaKey||e.ctrlKey||e.altKey)return;
  if(e.key==='1')pick('top');else if(e.key==='2')pick('bottom');else if(e.key==='3')pick('same');
  else if(e.key==='ArrowRight')go(1);else if(e.key==='ArrowLeft')go(-1)});
render();
</script>
</body>
</html>
"""#
}
