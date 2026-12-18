# iQOO Neo9（标准版 / V2338A）适配状态

## 结论先说

这个仓库对 iQOO Neo9 的适配是**部分支持**，不是完整一键适配：

- 标准版 Neo9（V2338A，骁龙 8 Gen 2 / 双电芯 120W）属于高通机型，模块里的通用温控、vivo PEM job 限制解除、UEPP、fccc 动态限流等逻辑可以按通用路径尝试。
- 仓库中明确提到并修过的机型是 **iQOO Neo9S Pro+（V2403A，骁龙 8 Gen 3）**，不是标准版 Neo9：
   - `921f659` 解决 Neo9S Pro+ 等机型 CPU7 被强制离线；

所以：标准版 Neo9 刷这个模块，通用部分大概率可用；fccc 峰值参数需要按真机节点重新校准。

## 已确认的 Neo9 基础信息

来源：vivo 官网规格页 <https://www.vivo.com.cn/vivo/param/iqooneo9>。

| 项 | 值 |
|---|---|
| 型号 | V2338A |
| 平台 | 第二代骁龙 8（SM8550 系列） |
| 电池 | 双电芯串联，典型 2580mAh×2 / 等效 5160mAh |
| 充电 | 120W，最大输入 20V/6A |
| 系统 | OriginOS 4 / Android 14 起步 |

Neo9S Pro+ 是 V2403A / 骁龙 8 Gen 3，和 Neo9 标准版不是同一个平台；仓库里的 Neo9S Pro+ 修复只能说明“同系列已有人踩过坑”，不能当成标准版已实测。

## 安装期探测会发生什么

`customize.sh` 会做两件关键探测：

1. **fixed_temp 单位探测**：写 `10` 到 `/sys/class/cms_class/fixed_temp`，等 15 秒，看 `dumpsys battery` 是否显示 `temperature: 100` 来判断是否是 0.1℃ 单位；同时看 `main_batt_temp` 是否跟着变，决定 `tpoff_mode=board` 还是 `both`。
2. **电池温度源探测**：必须有 `main_batt_temp` 或 `bat_btb_temp`，否则关闭 tpoff。

Neo9 上真正要确认的是：

- `/sys/class/cms_class/` 是否存在且节点名一致；
- `fixed_temp` 写 10 后 `dumpsys battery` 和 `main_batt_temp` 的实际变化；
- `fchg_fcc_ma` 是否位于 `/sys/class/vfcs_class/fchg_fcc_ma`；
- `pmic-votable` 中真正卡住电流的 votable 名称。

## fccc 需要按 Neo9 校准的点

`src/fccc/fccc.c` 的默认峰值是 `PEAK_MA=15600`、正常上限 `NORMAL_MA=11700`，这些来自新旗舰的 120W/高功率环境。Neo9 标称 120W，双电芯，但具体峰值电流和掉档阶梯可能不同。

启用前建议设置：

```sh
fccc=1
fccc_ht=0
```

然后观察 `fccc.log` 中的：

- `peak_mA`：本次充电实际峰值；
- `temp_mA` / `volt_mA`：到底是哪一路在压流；
- `requested_mA`：实际写进 `fchg_fcc_ma` 的值；
- `voltage_uV` 掉档点。

如果 Neo9 上 `fchg_fcc_ma` 写入不改变 `effective`，说明该节点不控制电荷泵通路，应关闭 `fccc`，退回 tpoff/原厂策略。

## 真机验证流程

1. 手机开启 USB 调试，root，执行：

   ```sh
   adb push tools/probe-neo9.sh /data/local/tmp/probe-neo9.sh
   adb shell su -c 'sh /data/local/tmp/probe-neo9.sh'
   adb pull /sdcard/vivo_cms ./vivo_cms
   ```

2. 先看 `neo9_probe.txt`：
   - `PROPS` 确认型号和平台；
   - `CMS CLASS` 确认关键节点；
   - `VOTABLE` 确认限流者；

3. 充电状态下抓一次掉档：

   ```sh
   adb push tools/chg-trace.sh /data/local/tmp/chg-trace.sh
   adb shell su -c 'sh /data/local/tmp/chg-trace.sh /sdcard/chg_trace.csv'
   # 充一轮后 Ctrl-C，拉回 CSV
   adb pull /sdcard/chg_trace.csv
   ```

4. 判定：
   - `effective` 跟 `11720/9720/7720/5505` 这些阶梯一致：固件侧阶梯限流；
   - `effective=15600` 但实测电流更低：CP/适配器/线材上限；
   - `fchg_fcc_ma` 写入后 `effective` 不变：fccc 不适用，关闭。

## 可直接下的结论

- 只想在 Neo9 上试温控解除和后台任务限制解除：可以刷，出问题卸载即可恢复。
- 想获得 NeoS Pro+ 同款“CPU7 不被强制离线”效果：2.5.0 之后的 `service.sh` 已经包含通用高通 cooling device 归零逻辑，标准版 Neo9 也会执行。
