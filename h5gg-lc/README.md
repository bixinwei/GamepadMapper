# H5GG-LiveContainer v0.3 (diagnostic prototype)

Experimental, in-process local-game memory scanner with an original native iOS UI.
Numeric search types and the basic H5GG scanning model were adapted from H5GG-Revamped (MIT, RootHide copyright; source reference https://github.com/Mods-Center-iOS/H5GG-Revamped/tree/d84028a071ee23d223d29bb332fcbaee00b3b6f7).
This is NOT a full upstream H5GG fork or interchangeable binary. It is a compact, separately named native diagnostic build. No remote process targeting, page-permission escalation, code patching, third-party plugins or network-loaded scripts.

- 新搜：重新枚举当前可读可写的非执行内存区域，按起止地址扫描。同一进程、分钟内地址也可能变化。
- 筛选：按首次搜索的相同类型重新读取所有旧候选地址（并非只读取显示的200条）；按页合并回读，原地保留匹配地址。无结果时使用新搜，不自动混入新地址。
- 刷新：仅回读当前显示的结果（最多显示200条），不删减任何候选地址。标记不可读地址，不显示假零。
- 默认范围 0x0 到 0x800000000000；不会线性扫空洞。不再采用768MiB扫描截止，改为遍历全部可读可写非执行映射区（包括非扫描线程的栈），整数逐字节匹配以覆盖非对齐字段及读取块交界。最多保存4194304个候选地址（32MiB），达到上限或枚举失败会明确提示扫描不完整。较大游戏可能需缩小范围。
- 逐条写入和批量写入（最多512项）只允许普通可写非执行内存，立即回读校验，不能保证值持久或属于游戏权威状态。修改前请备份存档。
- 自检只对插件临时分配的一页内存做验证，不涉及游戏数据。
- 核心同步 JavaScript API: searchNumber(value,type,start,end), searchFresh, clearResults, getResults, getResultsCount, getValue, setValue, editAll, setFloatTolerance, getDiagnostics via locally pasted trusted scripts. Not compatible with all existing H5GG scripts or HTML frontends.
- 独立高层浮窗，同场景每3秒置顶，菜单打开时暂时取得 key window 键盘输入权限，关闭还给游戏。
- No device test. Local pure C++ tests cover parsing, floats, ranges and moved result; GitHub Actions compiles true arm64 iPhoneOS dylib. Runtime self-test must be run on device.

## v0.2 回归测试

- 纯 C++ 回归测试复现整数100→刷新→125，非对齐地址、跨块匹配、超过旧10万地址限制、八种整数类型、失败回读、原浮点匹配。
- 真机自检复现100→刷新→125，使用插件独立分配的测试页，保留唯一发生变化的非对齐地址。
- 诊断显示新搜实际读取/目标大小、扫描区域、跳过页及筛选回读数量；没有匹配时不会伪造新搜结果。游戏真实数值可能换址、为其他整数宽度、仅为显示缓存或以其他方式存储，不能保证所有游戏。


## v0.3 原版 H5GG 兼容读取及区段诊断

- 依据公开 MIT H5GG 源码的 [MemScan.h](https://github.com/H5GG/H5GG/blob/b47b56676c89124362bd11aa3aaf95b02c07ca22/MemScan.h) 中 loadRegion/FirstScan/ScanAgain 的内存读取策略实现独立的同进程兼容后端。兼容读优先使用短生命周期、有限大小的 vm_remap 别名，普通复制后端用 vm_read_overwrite；失败按页继续，不变更内存权限，不跨进程，不进行代码补丁。原版针对 NANO 使用原地址的直接读取，此处保守使用复制读取，不直接解引用游戏原指针。
- 默认保持全地址范围 0x0 至 0x800000000000；原版内置表单的默认上限是 0x200000000（8 GiB 地址）。诊断显示原版默认范围外的映射区字节数和当前候选数。原版范围外有候选不等于确认游戏真实值在该处；应进一步筛选验证。默认仅可写非执行区，可选择包含只读非执行区的诊断扫描；只读地址不允许写入。
- 顶部「兼容读 / 复制读」切换读取后端，分别新搜对比；「可写区 / 可读区」切换区域范围（清除旧候选）。诊断区显示初搜映射/复制次数、失败次数、跳过页、覆盖区间、筛选回读数量。
- 自检使用插件自行分配的测试页分别执行两种后端的 100→125，并明确显示是否真正使用映射。核心 test_core 验证后端选择、映射失败回退、两者均失败、NANO 复制与既有整数测试；未在 iOS 真机验证。
- 原版对某些游戏无效的实际原因仍须在具体游戏验证；可能是值位于默认上限外、部分区段不可读、值储存形式/地址变化，或数值并不在当前进程。不能承诺任意游戏均可修改。
