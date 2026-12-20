# H5GG-LiveContainer v0.1 (diagnostic prototype)

Experimental, in-process local-game memory scanner with an original native iOS UI.
Numeric search types and the basic H5GG scanning model were adapted from H5GG-Revamped (MIT, RootHide copyright; source reference https://github.com/Mods-Center-iOS/H5GG-Revamped/tree/d84028a071ee23d223d29bb332fcbaee00b3b6f7).
This is NOT a full upstream H5GG fork or interchangeable binary. It is a compact, separately named native diagnostic build. No remote process targeting, page-permission escalation, code patching, third-party plugins or network-loaded scripts.

- 新搜：重新枚举当前可读可写的非执行内存区域，按起止地址扫描。同一进程、分钟内地址也可能变化。
- 筛选：逐个重新读取旧候选地址；无结果时使用新搜，不自动混入新地址。
- 刷新：仅回读当前结果（最多显示200条），标记不可读地址，不显示假零。
- 默认范围 0x0 到 0x800000000000；不会线性扫空洞。最多每次读取768MiB或100000命中，到限明确提示结果不完整。较大游戏可能需缩小范围。
- 逐条写入和批量写入（最多512项）只允许普通可写非执行内存，立即回读校验，不能保证值持久或属于游戏权威状态。修改前请备份存档。
- 自检只对插件临时分配的一页内存做验证，不涉及游戏数据。
- 核心同步 JavaScript API: searchNumber(value,type,start,end), searchFresh, clearResults, getResults, getResultsCount, getValue, setValue, editAll, setFloatTolerance, getDiagnostics via locally pasted trusted scripts. Not compatible with all existing H5GG scripts or HTML frontends.
- 独立高层浮窗，同场景每3秒置顶，菜单打开时暂时取得 key window 键盘输入权限，关闭还给游戏。
- No device test. Local pure C++ tests cover parsing, floats, ranges and moved result; GitHub Actions compiles true arm64 iPhoneOS dylib. Runtime self-test must be run on device.
