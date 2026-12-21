#Requires -Version 7.4
param(
    [Parameter(Mandatory)][string[]]$Project,
    [string]$Database=(Join-Path $env:LOCALAPPDATA 'PMS/database/memory.sqlite3'),
    [string]$Exe=(Join-Path $PSScriptRoot 'pms.exe')
)
$ErrorActionPreference='Stop'
$rows=@(foreach($scope in ($Project | Select-Object -Unique)){
    $raw=& $Exe manage --project $scope --db $Database
    if($LASTEXITCODE){throw "Cannot read project"}
    $page=$raw | ConvertFrom-Json -Depth 30
    foreach($item in $page.records){
        $item | Add-Member -NotePropertyName project -NotePropertyValue $page.project -PassThru
    }
})
# Keep untrusted quotes out of markup and script contexts.
$data=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $rows -Depth 30 -Compress)))
$template=@'
<!doctype html><html lang="zh-CN"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'">
<title>PMS · 个人记忆</title>
<style>
*{box-sizing:border-box}body{background:#f4f5f1;color:#223831;margin:0;font:15px/1.7 system-ui,"Microsoft YaHei",sans-serif}
main{max-width:940px;margin:auto;padding:42px 20px 80px}header{border-top:3px solid #24634d;padding-top:16px}small,summary,#count{color:#52665f;font-size:13px}h1{margin:12px 0 0;font-size:32px}p{margin:8px 0}
nav,section{display:flex;flex-wrap:wrap;gap:10px;align-items:center}nav{padding:20px 0 12px}input,select,textarea,button{font:inherit;color:inherit;border:1px solid #ccd5ce;background:white;padding:8px 12px;border-radius:8px}input{flex:1;min-width:180px}
button,summary,select{cursor:pointer}button{font-size:13px}article{padding:20px 22px;background:white;border:1px solid #dce2dc;border-radius:12px;margin-top:12px;overflow-wrap:anywhere}
b{background:#e3f3ea;color:#196045;font-size:13px;padding:2px 9px;border-radius:6px}b.other{background:#f6efdf;color:#835914}details{margin-top:12px;border-top:1px solid #e8ebe8;padding-top:10px}textarea{width:100%;margin-top:10px}#count{margin-bottom:16px}
</style>
<main><header><small>PMS　 /　 本机私密快照　 ·　 __DATE__</small><h1>个人记忆</h1>
<p id="overview"></p><small>无需逐条审核。展开记录可查看依据、生成纠正或遗忘请求。此页不联网，操作不会直接改库。</small></header>
<nav><input type="search" id="find" aria-label="搜索" placeholder="搜索正文、来源或编号">
<select id="project" aria-label="项目"><option value="">全部项目</option></select>
<select id="use" aria-label="用途"><option value="">当前记录</option></select></nav>
<div id="count" aria-live="polite"></div><div id="list"></div></main>
<script>
const rows=JSON.parse(new TextDecoder().decode(Uint8Array.from(atob('__DATA__'),c=>c.charCodeAt(0))));
const by=id=>document.getElementById(id), el=(name,text)=>{const n=document.createElement(name);n.textContent=text;return n};
const use={eligible:'可调用',restricted:'限制调用',conflict:'存在分歧',expired:'已过期',outdated:'已失效',manual:'旧候选',history:'历史版本'};
const why={inference:'模型推测或摘要，缺少直接证据',user_statement:'用户原话',user_message_summary:'用户消息整理',reported_document:'用户材料自述，未独立核实',reported_correction:'用户纠正记录',user_correction:'用户直接纠正',project_snapshot:'阶段快照，可能过时',unverified:'来源待核实'};
const options=(id,v,t)=>{const o=el('option',t);o.value=v;by(id).append(o)};
for(const p of new Set(rows.map(x=>x.project)))options('project',p,p);
for(const [k,t] of Object.entries(use))if(rows.some(x=>x.use===k))options('use',k,t);
const total=k=>rows.filter(x=>x.use===k).length;
by('overview').textContent=Object.keys(use).filter(total).map(k=>use[k]+' '+total(k)).join('　·　');
function display(){
 const query=by('find').value.trim().toLowerCase(),p=by('project').value,u=by('use').value;
 const matches=rows.filter(x=>(!p||x.project===p)&&(u?x.use===u:x.use!=='history')&&[x.id,x.text,x.source,x.source_ref].some(v=>v.toLowerCase().includes(query)));
 by('list').replaceChildren();by('count').textContent='共 '+matches.length+' 条';
 for(const x of matches){
  const card=el('article',''),top=el('section',''),tag=el('b',use[x.use]),d=x.metadata;
  if(x.use!=='eligible')tag.className='other';
  const key=x.project+' / '+x.id+'@'+x.revision;
  top.append(tag,el('small',x.project+'　·　'+(x.id.length>20?x.id.slice(0,10)+'…':x.id)+'　·　第 '+x.revision+' 版'));
  card.append(top,el('p',x.text),el('small',(why[d.basis]||x.confirmed_by||x.source)+(d.valid_until?'　·　有效至 '+d.valid_until:'')));
  const more=el('details','');more.append(el('summary','依据与管理'),el('p',key),el('p',x.source+'　'+x.source_ref));
  if(d.confidence)more.append(el('p','规则分 '+d.confidence+'，仅用于调用决策，不代表事实正确率。'));
  if(d.evidence&&d.evidence!==x.text)more.append(el('p','原文　'+d.evidence));
  if(x.use!=='history'){
   const actions=el('section',''),out=el('textarea','');out.rows=3;out.hidden=true;out.setAttribute('aria-label','复制后发给助手');
   for(const action of ['纠正','遗忘']){
    const b=el('button','生成'+action+'请求');b.onclick=()=>{out.hidden=false;out.value=action==='纠正'?'请将 PMS 记忆 '+key+' 纠正为「'+x.text+'」':'请遗忘 PMS 记忆 '+key+' 及其全部版本。';out.focus();out.select()};actions.append(b);
   }
   more.append(actions,out,el('small','按需修改请求后复制给助手。数据库变更后需重新生成快照。'));
  }
  card.append(more);by('list').append(card);
 }
}
for(const id of ['find','project','use'])by(id).oninput=display;display();
</script></html>
'@
$template.Replace('__DATA__',$data).Replace('__DATE__',(Get-Date -Format 'yyyy-MM-dd HH:mm'))
