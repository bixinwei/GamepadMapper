"""Replace native select with inline touch buttons for LiveContainer WKWebView."""
from pathlib import Path
import sys
root=Path(sys.argv[1])
p=root/"version.h";s=p.read_text();assert "H5GG_VERSION 8.6" in s;p.write_text(s.replace("H5GG_VERSION 8.6","H5GG_VERSION 8.7"))
p=root/"h5gg.h";s=p.read_text();p.write_text(s.replace("[H5GG-LC 8.6]","[H5GG-LC 8.7]"))
for name,cn in [('Index.html',True),('Index-en.html',False)]:
    p=root/name
    s=p.read_text()
    anchor='function h5ggType(type)\n'
    assert s.count(anchor)==1
    # Button state is in ordinary JS, not a UIKit-backed picker.
    s=s.replace(anchor,'''var lcByteOrder="le";
function lcSetByteOrder(order, userAction) {
    if(order!=="le" && order!=="be") return;
    var changed=lcByteOrder!==order;
    lcByteOrder=order;
    ["le","be"].forEach(function(mode) {
        var button=document.getElementById("byteorder_"+mode);
        if(button) button.setAttribute("aria-pressed",mode===order?"true":"false");
    });
    // A mode change starts a new search rather than refining old candidates.
    // Programmatic row editing updates selection without clearing results.
    // Explicit value locks live separately and are intentionally retained.
    if(changed && userAction && typeof h5gg!=="undefined" && h5gg.getResultsCount()>0)
        onClickClearResults();
}
'''+anchor,1)
    a='if($("#byteorder").val()==="be" && !/[IU]8$/.test(type))'
    assert s.count(a)==1
    s=s.replace(a,'if(lcByteOrder==="be" && !/[IU]8$/.test(type))',1)
    a='$("#byteorder").val(/BE$/.test(type)?"be":"le");'
    assert s.count(a)==1
    s=s.replace(a,'lcSetByteOrder(/BE$/.test(type)?"be":"le",false);',1)
    a=s.index('字节序:<select id="byteorder"' if cn else 'Byte order:<select id="byteorder"')
    b=s.index('<br/>',a)+len('<br/>')
    le='小端 iOS' if cn else 'LE iOS'
    be='大端 360' if cn else 'BE Xbox'
    label='字节序' if cn else 'Byte order'
    s=s[:a]+f'''<div id="byteorder" role="group" aria-label="{label}" style="display:flex;gap:2px;width:100%;max-width:128px;box-sizing:border-box">
<button type="button" id="byteorder_le" class="lc-byteorder" aria-pressed="true" onclick="lcSetByteOrder('le',true)">{le}</button>
<button type="button" id="byteorder_be" class="lc-byteorder" aria-pressed="false" onclick="lcSetByteOrder('be',true)">{be}</button>
</div>'''+s[b:]
    css='''.lc-byteorder {
    flex:1 1 0; min-width:0; height:27px; margin:1px 0; padding:0 2px;
    font-size:11px; white-space:nowrap; touch-action:manipulation;
    border:1px solid #b5b5b5; color:#333; background:#f2f2f2;
}
.lc-byteorder[aria-pressed="true"] {
    background:#3393EF; border-color:#3393EF; color:#fff; font-weight:bold;
}
'''
    assert s.count('</style>')==1
    s=s.replace('</style>',css+'</style>')
    p.write_text(s)
print("PASS: v8.7 inline endian buttons; no native picker, selected state, clear stale results on user mode change")
