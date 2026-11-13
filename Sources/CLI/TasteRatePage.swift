extension TasteCommand {
    /// The rating page. `__DATA__` is replaced with the cards, tags and rater.
    /// Neutral grey surround so photos are judged without a coloured backdrop; the rating mark is
    /// drawn as a grease-pencil ring, the way proof sheets are marked.
    static let ratePage = #"""
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Rate carousels</title>
<style>
:root{color-scheme:dark;--surround:#4a4a48;--raised:#565654;--line:#6b6b68;--ink:#f2f1ec;--muted:#bdbcb5;--yes:#a3d977;--almost:#f4c542;--no:#ff7f63}
*{box-sizing:border-box}
body{margin:0;background:var(--surround);color:var(--ink);font:15px/1.45 "Avenir Next","Segoe UI",system-ui,sans-serif}
header{display:flex;gap:14px 20px;align-items:center;flex-wrap:wrap;padding:16px 28px 12px}
h1{font-size:18px;font-weight:600;margin:0 auto 0 0;letter-spacing:.01em}
label.name{display:flex;gap:8px;align-items:center;color:var(--muted)}
input,textarea{font:inherit;color:var(--ink);background:var(--raised);border:1px solid var(--line);border-radius:6px;padding:6px 10px}
input{width:9em}
#count{color:var(--muted);font-variant-numeric:tabular-nums}
button{font:inherit;color:var(--ink);cursor:pointer}
.plain{background:none;border:1px solid var(--line);border-radius:6px;padding:6px 12px}
.plain:hover{border-color:var(--muted)}
.primary{background:var(--ink);color:#2b2b2a;border:0;border-radius:6px;padding:7px 14px;font-weight:600}
button:focus-visible,input:focus-visible,textarea:focus-visible{outline:2px solid var(--almost);outline-offset:3px}
.strip{display:flex;gap:3px;padding:0 28px}
.strip button{flex:1;height:9px;border:0;border-radius:2px;background:var(--line);padding:0}
.strip button.yes{background:var(--yes)}.strip button.almost{background:var(--almost)}.strip button.no{background:var(--no)}
.strip button.current{outline:2px solid var(--ink);outline-offset:2px}
.sheet{overflow-x:auto;padding:22px 28px 10px}
.sheet img{display:block;height:min(60vh,480px);width:auto;max-width:none;border-radius:3px}
.where{padding:0 28px;color:var(--muted)}
.reveal{display:none;margin:10px 28px 0;padding:12px 16px;border-left:3px solid var(--line);color:var(--muted);max-width:72ch}
.revealed .reveal{display:block}
.reveal p{margin:0 0 4px}.reveal ul{margin:4px 0 0;padding-left:18px}
.marks{display:flex;gap:30px;padding:18px 22px 6px;flex-wrap:wrap}
.mark{position:relative;background:none;border:0;padding:10px 18px;font-size:28px;font-weight:600;line-height:1}
.mark kbd{font:500 12px/1 inherit;color:var(--muted);margin-left:8px;vertical-align:middle}
.mark::after{content:"";position:absolute;inset:-3px -8px;border:3px solid currentColor;border-radius:255px 18px 225px 18px/18px 225px 18px 255px;transform:rotate(-3deg) scale(.85);opacity:0;transition:opacity .16s,transform .16s}
.mark.on::after{opacity:1;transform:rotate(-3deg) scale(1)}
.mark.yes.on{color:var(--yes)}.mark.almost.on{color:var(--almost)}.mark.no.on{color:var(--no)}
.tags{display:flex;flex-wrap:wrap;gap:8px;padding:10px 28px}
.tag{background:none;border:1px solid var(--line);border-radius:999px;padding:5px 13px;color:var(--muted);font-size:14px}
.tag.on{border-color:var(--ink);color:var(--ink);background:rgba(255,255,255,.08)}
.off{display:flex;flex-wrap:wrap;gap:6px;align-items:center;padding:10px 28px 0;color:var(--muted);font-size:14px}
.off button{min-width:34px;background:none;border:1px solid var(--line);border-radius:6px;padding:4px 8px;color:var(--muted)}
.off button.on{border-color:var(--no);color:var(--ink)}
.note{padding:4px 28px}
textarea{width:min(100%,72ch);min-height:2.6em;resize:vertical}
nav{display:flex;gap:12px;align-items:center;padding:14px 28px 36px;flex-wrap:wrap}
.hint{color:var(--muted);font-size:13px;margin-left:8px}
@media (prefers-reduced-motion:reduce){.mark::after{transition:none}}
@media (max-width:600px){header,.strip,.sheet,.where,.tags,.note,nav{padding-left:16px;padding-right:16px}.mark{font-size:22px}}
</style>
</head>
<body>
<header>
  <h1>Would you post this carousel?</h1>
  <label class="name">Your name <input id="rater" autocomplete="off"></label>
  <span id="count"></span>
  <button class="plain" id="revealButton"></button>
  <button class="primary" id="download">Download ratings</button>
</header>
<div class="strip" id="strip" aria-label="Sheets"></div>
<div class="sheet"><img id="sheet" alt=""></div>
<div class="where" id="where"></div>
<div class="reveal" id="reveal"></div>
<div class="marks" role="group" aria-label="Rating">
  <button class="mark yes" data-rating="yes">Yes<kbd>1</kbd></button>
  <button class="mark almost" data-rating="almost">Almost<kbd>2</kbd></button>
  <button class="mark no" data-rating="no">No<kbd>3</kbd></button>
</div>
<div class="off" id="off" role="group" aria-label="Which slides are off"></div>
<div class="tags" id="tags" aria-label="What is wrong"></div>
<div class="note"><textarea id="note" placeholder="Anything else (optional)"></textarea></div>
<nav>
  <button class="plain" id="prev">Previous</button>
  <button class="plain" id="next">Next</button>
  <span class="hint">Keys: 1 yes, 2 almost, 3 no, left and right arrows to move. Marks save in this browser.</span>
</nav>
<script>
const DATA=__DATA__;
const key='ak14-taste-'+DATA.id;
const cards=DATA.cards;
let st=JSON.parse(localStorage.getItem(key)||'null')||{rater:DATA.rater,marks:{},i:0,revealed:false};
const $=s=>document.querySelector(s);
const ck=c=>c.runID+'|'+c.option+'|'+c.stage;
const save=()=>localStorage.setItem(key,JSON.stringify(st));
const iso=()=>new Date().toISOString().replace(/\.\d{3}Z$/,'Z');
const markOf=c=>st.marks[ck(c)]||(st.marks[ck(c)]={tags:[],note:''});
function drawOff(c,m){const box=$('#off');box.textContent='Slides that are off:';
  for(let n=1;n<=c.slides;n++){const b=document.createElement('button');b.textContent=n;const on=(m.off||[]).includes(n);b.className=on?'on':'';b.setAttribute('aria-pressed',on);
    b.addEventListener('click',()=>{const k=markOf(cards[st.i]);const o=k.off||[];k.off=o.includes(n)?o.filter(x=>x!==n):[...o,n].sort((x,y)=>x-y);save();render()});box.append(b)}}
const esc=s=>s.replace(/[&<>"]/g,ch=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[ch]));

for(const [i] of cards.entries()){const b=document.createElement('button');b.title='Sheet '+(i+1);b.addEventListener('click',()=>go(i-st.i));$('#strip').append(b)}
for(const [slug,words] of DATA.tags){const b=document.createElement('button');b.className='tag';b.dataset.tag=slug;b.textContent=words;b.setAttribute('aria-pressed','false');
  b.addEventListener('click',()=>{const m=markOf(cards[st.i]);m.tags=m.tags.includes(slug)?m.tags.filter(t=>t!==slug):[...m.tags,slug];save();render()});$('#tags').append(b)}

function render(){
  const c=cards[st.i],m=st.marks[ck(c)]||{tags:[],note:''};
  $('#sheet').src=st.revealed?c.criticSheet:c.sheet;$('#sheet').alt='Carousel '+(st.i+1)+', all slides in a row';
  $('#where').textContent='Run '+c.run+' of '+DATA.runs+', sheet '+(st.i+1)+' of '+cards.length+'.'+(st.revealed?' Red bars mark slides the critic flagged.':'');
  const findings=c.findings.length?'<ul>'+c.findings.map(f=>'<li>'+esc(f)+'</li>').join('')+'</ul>':'<p>No critic findings.</p>';
  const others=c.others.length?c.others.map(o=>'<p>'+esc(o)+'</p>').join(''):'<p>No other ratings.</p>';
  $('#reveal').innerHTML='<p>'+(c.stage==='before'?'Before':'After')+' the taste loop, option '+esc(c.option)+', run '+esc(c.runID)+'. Critic cost '+c.cost.toFixed(1)+'.</p>'+findings+'<p style="margin-top:8px"></p>'+others;
  document.body.classList.toggle('revealed',st.revealed);
  $('#revealButton').textContent=st.revealed?'Hide critic and other ratings':'Show critic and other ratings';
  for(const b of document.querySelectorAll('.mark')){const on=m.rating===b.dataset.rating;b.classList.toggle('on',on);b.setAttribute('aria-pressed',on)}
  drawOff(c,m);
  for(const b of document.querySelectorAll('.tag')){const on=m.tags.includes(b.dataset.tag);b.classList.toggle('on',on);b.setAttribute('aria-pressed',on)}
  if(document.activeElement!==$('#note'))$('#note').value=m.note||'';
  [...$('#strip').children].forEach((b,i)=>{const r=(st.marks[ck(cards[i])]||{}).rating;b.className=(r||'')+(i===st.i?' current':'')});
  const done=cards.filter(x=>(st.marks[ck(x)]||{}).rating).length;
  $('#count').textContent=done+' of '+cards.length+' rated';
  $('#prev').disabled=st.i===0;$('#next').disabled=st.i===cards.length-1;
}
function go(d){st.i=Math.max(0,Math.min(cards.length-1,st.i+d));save();render();window.scrollTo({top:0})}
function rate(r){const m=markOf(cards[st.i]);m.rating=r;m.decidedAt=iso();save();render()}
document.querySelectorAll('.mark').forEach(b=>b.addEventListener('click',()=>rate(b.dataset.rating)));
$('#note').addEventListener('input',e=>{markOf(cards[st.i]).note=e.target.value;save()});
$('#rater').value=st.rater;$('#rater').addEventListener('input',e=>{st.rater=e.target.value;save()});
$('#prev').addEventListener('click',()=>go(-1));$('#next').addEventListener('click',()=>go(1));
$('#revealButton').addEventListener('click',()=>{st.revealed=!st.revealed;save();render()});
$('#download').addEventListener('click',()=>{
  const rater=(st.rater||'').trim().replace(/[^A-Za-z0-9_-]/g,'')||'owner';
  const out=cards.filter(c=>(st.marks[ck(c)]||{}).rating).map(c=>{const m=st.marks[ck(c)];
    return {runID:c.runID,option:c.option,stage:c.stage,rating:m.rating,tags:m.tags,note:(m.note||'').trim()||null,rater,decidedAt:m.decidedAt||iso(),criticCost:c.cost,offSlides:m.off||[]}});
  const a=document.createElement('a');a.href=URL.createObjectURL(new Blob([JSON.stringify(out,null,2)],{type:'application/json'}));
  a.download='verdicts-'+rater+'.json';a.click();URL.revokeObjectURL(a.href)});
document.addEventListener('keydown',e=>{
  if(e.target.matches('input,textarea')||e.metaKey||e.ctrlKey||e.altKey)return;
  if(e.key==='1')rate('yes');else if(e.key==='2')rate('almost');else if(e.key==='3')rate('no');
  else if(e.key==='ArrowRight')go(1);else if(e.key==='ArrowLeft')go(-1)});
render();
</script>
</body>
</html>
"""#
}
