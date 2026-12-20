const fs=require('fs'),vm=require('vm'),assert=require('assert');
for(const path of process.argv.slice(2)){
 const html=fs.readFileSync(path,'utf8');
 assert(html.includes('type="text" inputmode="decimal" id="datavalue"'));
 assert(!html.includes('input.attr("type","number")'));
 assert(html.includes('Number(h5gg_internel_version).toFixed(1)'));
 const start=html.indexOf('function moveValueCaretToEnd(input)');
 const end=html.indexOf('//弹出搜索或修改窗口',start);
 assert(start>=0&&end>start);
 let queue=[];
 const doc={activeElement:null,getElementById:()=>field};
 const field={type:'text',value:'',selectionStart:0,selectionEnd:0,
  focus(){doc.activeElement=this;this.selectionStart=this.selectionEnd=0;},
  setSelectionRange(a,b){assert.equal(this.type,'text');this.selectionStart=a;this.selectionEnd=b;}
 };
 const ctx=vm.createContext({document:doc,setTimeout:fn=>queue.push(fn)});
 vm.runInContext(html.slice(start,end),ctx);
 for(const value of ['100','-125','0','1234567890','']){
  field.value=value;
  ctx.focusDataValueEnd();
  assert.equal(field.selectionStart,value.length);
  assert.equal(field.selectionEnd,value.length);
  field.selectionStart=field.selectionEnd=0;
  queue.splice(0).forEach(f=>f());
  assert.equal(field.selectionStart,value.length);
  assert.equal(field.selectionEnd,value.length);
 }
 field.value='123';ctx.focusDataValueEnd();field.value='1234';field.selectionStart=field.selectionEnd=2;
 queue.splice(0).forEach(f=>f());assert.equal(field.selectionStart,2);
 field.value='123';ctx.focusDataValueEnd();doc.activeElement=null;field.selectionStart=field.selectionEnd=0;
 queue.splice(0).forEach(f=>f());assert.equal(field.selectionStart,0);
 assert(html.includes('focusDataValueEnd();'));
 console.log('PASS: '+path+' caret helper ends at last character; stale callback does not move new edits; UI version decimal formatting');
}
