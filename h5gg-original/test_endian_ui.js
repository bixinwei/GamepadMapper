const fs=require('fs'),vm=require('vm'),assert=require('assert');
for(const path of process.argv.slice(2)){
 const html=fs.readFileSync(path,'utf8');
 const start=html.indexOf('var lcByteOrder='), end=html.indexOf('//页面显示完毕事件',start);
 let signed="signed",resultCount=0,clearCalls=0;
 const buttons={};
 for(const id of ["byteorder_le","byteorder_be"]){
   const tag=html.match(new RegExp('<button[^>]+id="'+id+'"[^>]*>[^<]+</button>'))[0];
   const attrs={};
   for(const key of ["aria-pressed","onclick"])attrs[key]=tag.match(new RegExp(key+'="([^"]+)"'))[1];
   buttons[id]={attrs,setAttribute(k,v){this.attrs[k]=v;}};
 }
 const $=sel=>({
   val(){return signed;},
   prop(k,v){if(v&&sel.includes('value=unsigned'))signed='unsigned';if(v&&sel.includes('value=signed'))signed='signed';}
 });
 const c=vm.createContext({$,document:{getElementById:id=>buttons[id]},h5gg:{getResultsCount:()=>resultCount},
   onClickClearResults(){clearCalls++;resultCount=0;}});
 vm.runInContext(html.slice(start,end),c);
 const click=id=>vm.runInContext(buttons[id].attrs.onclick,c);
 assert(!/<select[^>]*id="byteorder"/.test(html));
 assert.equal(buttons.byteorder_le.attrs["aria-pressed"],"true");
 assert.equal(buttons.byteorder_be.attrs["aria-pressed"],"false");
 assert.equal(c.h5ggType('I32'),'I32');resultCount=5;click('byteorder_be');
 assert.equal(clearCalls,1);assert.equal(resultCount,0);assert.equal(buttons.byteorder_be.attrs['aria-pressed'],'true');assert.equal(buttons.byteorder_le.attrs['aria-pressed'],'false');
 resultCount=3;click('byteorder_be');assert.equal(clearCalls,1);assert.equal(resultCount,3);
 assert.equal(c.h5ggType('I32'),'I32BE');assert.equal(c.h5ggType('F32'),'F32BE');
 assert.equal(c.h5ggType('I8'),'I8');signed='unsigned';
 assert.equal(c.h5ggType('I16'),'U16BE');
 assert.equal(c.selectResultType('I32'),'I32');assert.equal(c.h5ggType('I32'),'I32');assert.equal(clearCalls,1);assert.equal(resultCount,3);
 assert.equal(buttons.byteorder_le.attrs['aria-pressed'],'true');
 assert.equal(c.selectResultType('U64BE'),'I64');assert.equal(c.h5ggType('I64'),'U64BE');
 assert.equal(c.selectResultType('F32BE'),'F32');assert.equal(c.h5ggType('F32'),'F32BE');
 click('byteorder_le');assert.equal(c.h5ggType('F32'),'F32');assert.equal(clearCalls,2);
 click('byteorder_be');assert.equal(c.h5ggType('F32'),'F32BE');assert.equal(clearCalls,2);
 assert(html.includes('h5gg.getValue(address, datatype)'));
 assert(html.includes('h5gg.getLockedValue(lockAddress,type)'));
 assert(html.includes('id="byteorder"'));
 let rows=[];
 const d=vm.createContext({h5gg:{getResults:()=>[{address:"0x1234",type:"F32BE",value:"25.5",lockType:"",lockLive:"",lockTarget:""},{address:"0x4567",type:"I32BE",value:"100",lockType:"I32BE",lockLive:"99",lockTarget:"100"}]},$:()=>({append:row=>rows.push(row)})});
 vm.runInContext(html.slice(html.indexOf('function loadResults(from, count)'),html.indexOf('function onClickRefreshResults')),d);
 d.loadResults(0,2);
 assert(rows[0].includes('datatype="F32BE"')&&rows[0].includes('(25.5)')&&rows[0].includes('<small>BE</small>'));
 assert(rows[1].includes('datatype="I32BE"')&&rows[1].includes('datavalue="99"')&&rows[1].includes('100'));
 console.log("PASS: "+path+" direct click buttons, selected state, mode change resets only search, explicit typed row refresh/edit/lock and BE badges");
}
