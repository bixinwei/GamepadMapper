const fs=require('fs'),vm=require('vm'),assert=require('assert');
for(const path of process.argv.slice(2)){
 const html=fs.readFileSync(path,'utf8');
 const start=html.indexOf('function loadResults(from, count)');
 const end=html.indexOf('function onClickRefreshResults',start);
 let rows=[];
 const h5gg={getResults:()=>[
     {address:'0x1000',type:'I32',value:'1234',lockType:'I16',lockLive:'125',lockTarget:'999'},
     {address:'0x2000',type:'I32',value:'456',lockType:'',lockLive:'',lockTarget:''}
 ]};
 const c=vm.createContext({h5gg,$:()=>({append:row=>rows.push(row)})});
 vm.runInContext(html.slice(start,end),c);
 c.loadResults(0,2);
 assert.equal(rows.length,2);
 assert(rows[0].includes('datatype="I16"') && rows[0].includes('datavalue="125"'));
 assert(rows[0].includes('<font>125</font>') && rows[0].includes('999') && rows[0].includes('🔒'));
 assert(rows[1].includes('<font>456</font>') && !rows[1].includes('🔒'));
 assert(html.includes('getLockDiagnostics()') && html.includes('d.mismatches') && html.includes('d.dropped'));
 console.log('PASS: '+path+' lock row presents actual read-back and separate target; diagnostic interface');
}
