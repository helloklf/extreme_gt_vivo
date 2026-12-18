# vivo/iQOO 充电调速工具集（以 V2505A / PD2505 为例）

针对 vivo 新固件（vfcs-cms 充电策略架构）的充电速度控制方案。
充电侧改动全部在内存中，重启即还原；Extreme GT 模块走 Magisk/KernelSU systemless
挂载，不改任何分区。

实测环境：V2505A（iQOO 15），PD2505D_A_16.0.24.7.W10，内核 6.12.23-android16-5，KernelSU root。

> **X300（V2509A，MTK）不一样**：`fixed_temp` 是**电池温度**的替代值，`primary_board_temp`
> 才是主板温度且独立可写；没被识别成 vivo 闪充的第三方头（普通 DCP/PD）走 `chg` 参数集，
> 41°C 以下恒 2700mA，温度伪装没有收益；原装头 / PPS / UFCS 头走 `sp`，用 [tpoff.c](src/tpoff/tpoff.c)
> 只压板温即可（原装头实测 10W → 32W）。详见 [docs/X300充电温控分析.md](docs/X300充电温控分析.md)。

> **iQOO Neo9 标准版（V2338A）**：仓库没有该机的实测记录；明确修过的是 Neo9S Pro+（V2403A）。
> 标准版属于高通双电芯 120W 机型，通用温控/job 限制解除逻辑可尝试。
> 真机探测和判定流程见 [docs/iQOO-Neo9适配.md](docs/iQOO-Neo9适配.md)。

## 能做什么

- **动态限流（fccc）**：按电池温度/电压/电量每秒调节 `fchg_fcc_ma`，温度/电压双上限
  取小、峰值锚定 ratchet，可接管充电控速（模块内默认关闭，`tpoff.conf` 设 `fccc=1`
  与 tpoff 二选一开启）。参数可随时调整，前提是该机型的 `fchg_fcc_ma` 节点能实际
  控制电荷泵通路。
- **温度阈值平移（tpoff）**：常驻程序把 CMS 使用的板温/电池温整体偏移 ±N°C。
- **精细限流**：`debug_chg_cur` 节点可随时限制电池电流（mA 级）。
- **停充/恢复**控制与限流归因观测工具链。
- **解除发热限任务（job_restrict，默认开）**：vivo 在 thermal_status 升档后会通过
  PEM 的 ThermalRestrictionPlugin 禁止后台 JobScheduler 任务（相册云同步、微信备份等
  高温暂停即由此而来），与模块处理的 cooling device / 充电温控是独立链路。模块通过
  PEM 的 unified 配置覆盖层（`/data/bbkcore/pem/uepp/unified/`，本地投放不验签）关闭
  forbid 规则，开机自动生成、无需改系统分区；卸载模块时自动回收还原。

所有手段都保留原厂电池曲线、NTC、过压、超时等保护。

## 快速开始

Magisk/KernelSU 刷入 `ExtremeGT_vivo_<version>.zip`（构建见下文「构建 Extreme GT
模块」）。安装期自动探测机型并生成 `tpoff.conf`：默认启用 tpoff 温度偏移；想让
fccc 接管限流，把模块目录 `tpoff.conf` 里的 `fccc=0` 改为 `1` 后重启（与 tpoff
二选一，详见「fccc 动态限流」）。

## 构建 Extreme GT 模块

在 Linux 构建环境中安装 `zip` 和 `build.sh` 所需的编译工具后，运行：

```bash
bash build-all.sh
```

脚本编译 `tpoff`、`fanctld` 和 `fccc`，然后将 `ExtremeGT_vivo` 目录的内容打包到仓库根目录。
压缩包名为 `ExtremeGT_vivo_<version>.zip`，版本号取自 `ExtremeGT_vivo/module.prop`。

## fccc 动态限流（默认关闭）

`fccc` 每秒读取电池温度（`cms_class/main_batt_temp`，缺失时回退
`power_supply/battery/temp`，同为 0.1°C）、电压（两串电池组机型
直接读 `cms_class/cell1/cell2_voltage` 取较高单节）、电量和充电电流，
向 `vfcs_class/fchg_fcc_ma`
写入限流值（写 0 释放）：温度包络与电压 ratchet 同款思路——以本次充电的峰值电流
为锚点做斜率门控棘轮：按 15 秒滑动窗口的温升斜率驱动，斜率为正时按速率比例压流
（L3 以上双倍增益，L4 一拍压至 2000mA 地板），斜率归零即停；只在 L2 以下且确实
在降温时以 0.5%/周期缓慢恢复，L2 以上只压不升；≤L1 解除限制（带迟滞）。
窗口斜率先于温度峰值归零，配合电池热容的分钟级延迟不再产生过冲振荡；
另有一刀切 turbo 保护：监控 quiet-bot-right-ntc 热区（X300 小板 NTC），超过
70.0°C 即把上限一步砍到 11700mA（BASE 的 75%）且本次充电不再恢复，拔插重置
（复刻 OEM turbo 窗口隐含的小板热预算）；适配器温度（`stm32_debug/adapter_temp`，
仅快充协议握手期间有读数）按其自报的 85°C 上限归一化到电池温度轴，与电池温度取
高者驱动温度包络，提前压流以避免适配器过热触发的功率闪崩（见
[docs/iQOO15充电中后程功率闪崩分析.md](docs/iQOO15充电中后程功率闪崩分析.md)）；
电压接近满电时以本次充电的峰值电流
为锚点逐步下压，回落到安全区再缓慢恢复；两路上限取小，电量高于阈值后，
待温度降到原始 L2（不受 htccc 位移影响）才释放交还系统——高温下直接退出只会让原厂温控压得更狠
（两串电池组机型耐受更好，释放阈值从 70% 放宽到 82%；90% 无论如何都释放）。
若 `cms_class/htccc_enable` 为 0（其它程序已解除原厂 45°C 墙），温度包络
整体自动上移 3°C；该节点只在启动和接上充电器时读取，fccc 自己不写。
具体阈值和曲线系数以 [src/fccc/fccc.c](src/fccc/fccc.c) 文件头的宏定义为准，
本文不复述，避免与代码脱节。

开启方式：模块目录的 `tpoff.conf` 设 `fccc=1`，重启后与 `tpoff` 二选一启动
（默认 `fccc=0`）。也可以 root 手动运行模块目录下的 `fccc`，日志输出到标准错误；
模块自动启动时日志写入模块目录下的 `fccc.log`，持续充电日志会持续增长。

使用边界：

- 该节点能否控制某个机型的电荷泵通路需实机验证；fccc 不改变原厂保护，也
  **不能作为独立安全保护**，阈值来自参考算法而非设备安全规范。
- 与温度伪装工具互斥：`tpoff_mode=board`（如 X300）下 `fixed_temp` 会污染电池
  温度读数，fccc 检测到即罢工；`tpoff_mode=both`（如 iQOO15）则跳过该检查。
- 异常退出可能留下限流值未释放，请检查日志和 `fchg_fcc_ma` 当前值。

## 原理要点

- vivo 新固件的充电策略在 `vfcs-cms-core.ko`（vfcs-cms 驱动），可调属性在
  `/sys/class/cms_class/`（不是 power_supply 下）。
- 限流通过 votable 投票实现：debugfs `pmic-votable/USER_IBAT/status` 的 effective
  行直接显示当前生效的限流者和数值；`debug_chg_cur` 就是其中一类 Min 投票。
- 均衡充电开关（`persist.vivo.enable_equalizing_charge` → `switch_state`）决定用
  eq 还是 sp 策略。`switch_state=0`（运行时写）可切回 sp。

## 风险与边界

- **温度伪装（tpoff）会削弱板温/电池温保护**，实质是把温控曲线阈值平移；
  手机明显发热时不要用。fixed_temp 的假温度会进入 Android 过热关机判定
  （>55°C 有实测关机记录），程序已内置 55°C 硬上限。
- 所有改动均为内存态，重启还原。
- 本仓库的表数据、偏移、哈希均来自 V2505A 当前固件实测，**不是**通用结论；
  其它机型请先按「真机探测和判定流程」验证。

## 目录

| 路径 | 说明 |
|---|---|
| `src/tpoff/tpoff.c` | 统一版温度偏移守护程序：伪装模式（只写板温 X300 / 板温+电池温 iQOO15）与 `fixed_temp` 写入单位全部由安装期探测决定（`tpoff.conf` → `service.sh` 传参），运行时不探测；写入限幅 15–55°C 且回读校验 |
| `src/fccc/fccc.c` | 按电池/适配器温度、电压、电量附加限流的守护程序，默认关闭 |
| `src/fccc_turbo/fccc_turbo.c` | fccc 同包络算法的功率制变体：DCHG_FCC votable force 后端，启动时关 `htccc_enable` 解除 45°C 墙、温控包络上探 48°C，退出时恢复；独立测试工具，不进模块（原理见 `analysis/fchg-45c-cutoff.md`） |
| `src/fanctld/` | 独立风扇控制器：`fanctld.c`（`pop`（ddr tsens，PoP 封装温度）+ 电池两路曲线取最大值，C 静态实现，含起转脉冲/最小占空比/死区）+ `fan.conf` |
| `build.sh` / `build-all.sh` | aarch64 静态程序编译脚本 / Extreme GT 模块一键构建打包 |
| `tools/watch-charge.py` | 充电状态只读采样 |
| `tools/chg-trace.sh` | 设备端每秒采样 vbat/ibat/SOC/温度/投票，自动标出掉档点，用来定位 A 表哪一档在限流 |
| `tools/collect-root.py` | 设备快照采集 |
| `tools/probe-neo9.sh` | iQOO Neo9 适配探测：CMS/vfcs/votable/DT 表和模块提取 |
| `tools/annotate-disassembly.py` | 反汇编+重定位注释工具 |
| `test/sim_fanctld.c` | fanctld 主机端模拟测试（syscall 层换成模拟文件系统） |
| `ExtremeGT_vivo/` | Magisk 模块模板（含版本日志 `changes.log`），`build-all.sh` 打包为 `ExtremeGT_vivo_<version>.zip` |
| `analysis/` | 驱动字符串/符号表/关键函数摘录/设备树 json |
| `docs/X300充电温控分析.md` | X300 充电温控实现、参数集机制与提速突破口 |
| `docs/iQOO-Neo9适配.md` | iQOO Neo9 标准版适配状态、真机探测与 fccc 判定 |
| `docs/X300电压阶梯分析.md` | X300 "电压阶梯"（vbat→ibat 阶梯 / CV 浮充 / CP 退出阈值）的可行性、改写面与收益评估 |
| `docs/风扇控制.md` | fanctld 的两条曲线、配置格式、与 tpoff 的配合 |
| `docs/iQOO15无线反充功率限制分析.md` | iQOO 15 无线反充（CPS4021 TRX 30W）五层功率限制机制与节点速查 |
| `docs/iQOO15有线反充功率限制分析.md` | iQOO 15 有线反充（USB OTG 对外供电）供电路径、boost 限流与互斥门 |
| `docs/iQOO15低电量快充触发失败分析.md` | ≤5% 插电快充需插拔问题：一次性准入状态机、vbat 门限实测值与析锂原理 |
| `docs/iQOO15充电中后程功率闪崩分析.md` | 充电中功率归零~9.5s自动恢复事件：适配器过热（85℃贴顶）触发的保护性重启，含市电伪影甄别 |
| `docs/iQOO15适配器观测向导.md` | stm32_debug 实时观测窗全节点速查、温度→降额→保护链实测数字、闪崩诊断流程 |
| `docs/iQOO15充电芯片档案.md` | bq27426(电量计非电荷泵)参数辨析、iQOO 15 实际充电链路用料与 SC8550V 实测参数 |

已删除的废弃路线：自制内核模块（内核模块嫁接方案在本机加载即 panic）、
`chgpat`/`chgtbl` 原型、`cmsboost`（FCC votable 强制，从未实测到提速，由 fccc 取代）、
以及一次性探测脚本。原因见相关分析文档。
