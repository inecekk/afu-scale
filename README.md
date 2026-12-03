# 简秤

一个极简的 iOS App，只做一件事：直连你自己的**蚂蚁阿福 × 沃莱联名体脂秤 A1（带屏）**
（ICOMON FG2508WB，蓝牙名 `AFU-WL-TZ-A1`），测体重并保存在手机本地。
用来替代臃肿的蚂蚁阿福 App —— 不联网、不登录、没有任何多余功能。

## 功能

- 蓝牙扫描并直连体脂秤（秤平时休眠，轻踩/上秤才会唤醒广播，界面会提示）
- 实时显示体重，数值锁定后自动保存一条记录
- 显示 BMI（用体重 + 档案里的身高在本地计算）
- 历史记录：列表、趋势图（Swift Charts）、最近/最低/最高体重，可滑动删除
- 档案页：性别、年龄、身高（存 UserDefaults），用于下发给秤的测量命令和算 BMI
- 全部数据只存在手机本地（Documents 里的 `records.json`），源码里没有任何网络代码

## 蓝牙协议与体重公式

协议来自公开逆向文章：<https://www.awen.me/post/bca6fedc.html>

| 项目 | 值 |
| --- | --- |
| 服务 | `0000ffb0-0000-1000-8000-00805f9b34fb` |
| 写入特征（无响应写） | `0000ffb1-...`（FFB1） |
| 通知特征 | `0000ffb2-...`（FFB2） |
| 触发命令 | 连接并开启通知后，向 FFB1 写入 `[0x10, 0x00, 性别, 年龄, 身高cm]`，性别 1=女、2=男 |

FFB2 通知包（包头 `0xAC`，常见 20 字节）：

- 包类型在 `data[2]`：`0x00` 实时、`0x80` 已稳定未锁定、`0x02` 最终锁定
  —— 本 App **只有收到 `0x02` 锁定包才保存记录**（同一次上秤 3 秒内的重复锁定包会去重）
- 体重在 `bytes[10:13]`，24 位大端整数：

  ```
  weight_kg = (value - 0x680000) / 1000.0
  ```

  该公式在原文中实测验证，误差在秤的标称分度 0.05 kg 以内。
- `bytes[4:6]` 与 `bytes[6:8]` 疑似两个频率下的阻抗原始值（Ω），本 App 只以
  “原始阻抗”标注展示，不做任何推算。

解析逻辑有一份 Python 复刻在 `tools/parse_check.py`，用原文的两个样例验证：

```bash
python3 tools/parse_check.py   # 牛奶样例 13.75 kg；完整锁定包 67.25 kg、阻抗 575/519 -> PASS
```

## v2：苹果健康中转（尝试同步进阿福）

v2 新增一个可选的苹果健康（HealthKit）中转桥，思路是：简秤称完 → 写入 iPhone
「健康」App → 阿福绑定苹果健康作为数据源时，有可能把这条体重读进去。

- **默认关闭、纯写入**：在「档案」页打开「同步到苹果健康」开关后才会写；
  只写体重（bodyMass）和 BMI（bodyMassIndex）两个类型，**不申请任何读取权限**。
- 写入失败、未授权或设备不支持 HealthKit 时静默跳过，本地记录照常保存，
  App 行为与 v1 完全一致。HealthKit 是系统本地框架，全程不联网。
- 使用步骤：
  1. 简秤「档案」页打开「同步到苹果健康」，在系统弹窗里允许写入体重/BMI；
  2. 打开蚂蚁阿福 App，按它的流程绑定「苹果健康」作为数据来源；
  3. 用简秤正常称一次；
  4. 回阿福检查这条体重是否出现。

> **未验证事项（实话）**：阿福官方材料明确列出的苹果健康数据类型是步数、
> 心率、睡眠等，**没有明说会导入体重（bodyMass）**，所以这条中转路能不能通
> 只能装上实测。另外，HealthKit 需要 `com.apple.developer.healthkit`
> entitlement（已包含在 `App/AfuScale.entitlements`），它在 SideStore
> 免费账号自签下能否顺利签入，也要等第一次安装时确认；签不进去的表现通常是
> App 装不上或健康开关无效，届时把现象反馈回来再调整。

## 已知限制：为什么不显示体脂率

体脂率、肌肉量、水分等指标**不在秤的蓝牙数据包里**。它们是蚂蚁阿福在 App 端用
体重 + 阻抗 + 身高/年龄/性别，套自家未公开的 BIA 算法系数算出来的。公开公式算出的
结果与阿福的数值有明显偏差，所以简秤**不显示体脂率等推算指标**，只显示能保证准确的
体重、BMI 和原始阻抗，不编造数据。日后若能拿到多组「阿福数值 vs 原始阻抗」对照，
可以再做校准估算（并会明确标注为估算）。

## 构建未签名 IPA（GitHub Actions，无需自己的 Mac）

1. 把本目录推到一个 GitHub 仓库。
2. 打开仓库的 **Actions** 页，运行 **Build unsigned IPA** 工作流
   （push 时也会自动运行）。它会在 `macos-latest` 上：
   - `brew install xcodegen` 并 `xcodegen generate` 生成 Xcode 工程
     （工程定义在 `project.yml`，源码在 `App/`，部署目标 iOS 16）
   - 用 `CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO` 编译出 `.app`
   - 打包成 `Payload/` 结构的 `AfuScale-unsigned.ipa`
3. 在该次运行的 **Artifacts** 里下载 `AfuScale-unsigned-ipa`，里面就是未签名 IPA。

> 本地有 Mac 的话也可以：装 XcodeGen → `xcodegen generate` → 打开
> `AfuScale.xcodeproj` 构建，效果相同。

## 用 SideStore 安装

1. 把 `AfuScale-unsigned.ipa` 传到 iPhone（隔空投送、文件 App、网盘均可）。
2. 在 SideStore 里点 `+`，选择这个 IPA，用你的 Apple ID 自签安装。
3. 简秤没有任何扩展/小组件，**只占 1 个 App ID**；免费证书 7 天到期前在
   SideStore 里刷新即可。
4. 第一次打开会请求蓝牙权限 —— 允许后，先在「档案」页填好性别/年龄/身高，
   再到「测量」页轻踩唤醒秤、点「开始测量」。

## 目录结构

```
App/
  AfuScaleApp.swift        入口
  ContentView.swift        三个 Tab + 锁定记录保存/去重
  MeasureView.swift        测量页（大字体重、状态、开始按钮）
  HistoryView.swift        历史页（统计、趋势图、记录列表）
  SettingsView.swift       档案页（性别/年龄/身高）
  BluetoothManager.swift   CoreBluetooth 扫描/连接/通知
  ScalePacketParser.swift  数据包解析 + 触发命令
  Models.swift             档案、记录、本地 JSON 存储
  HealthKitManager.swift   v2 苹果健康中转（只写体重/BMI，默认关）
  AfuScale.entitlements    HealthKit entitlement
  Info.plist               蓝牙/健康用途说明（中文）等
project.yml                XcodeGen 工程定义（bundle id: com.kcv.afuscale）
.github/workflows/build-ipa.yml
tools/parse_check.py       解析逻辑验证脚本
```
