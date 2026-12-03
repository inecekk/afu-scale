# 体衡

一个极简的 iOS App，只做一件事：直连你自己的**蚂蚁阿福 × 沃莱联名体脂秤 A1（带屏）**
（ICOMON FG2508WB，蓝牙名 `AFU-WL-TZ-A1`），测体重并保存在手机本地。
用来替代臃肿的蚂蚁阿福 App —— 不联网、不登录、没有任何多余功能。

> **系统要求：iOS 27 或以上**（v3 起；界面使用 iOS 26+ 的 Liquid Glass，
> 并将最低部署目标定为 iOS 27，低于 iOS 27 的设备无法安装）。

## 功能

- 蓝牙扫描并直连体脂秤（秤平时休眠，轻踩/上秤才会唤醒广播，界面会提示）
- 实时显示体重，数值锁定后自动保存一条记录
- 显示 BMI（用体重 + 档案里的身高在本地计算）
- **身体成分估算**（v3 新增）：体脂率、体水分率、肌肉量、骨骼肌、蛋白质、骨量、
  皮下脂肪 —— 按公开 BIA 经验公式由体重 + 阻抗 + 档案估算，界面明确标注为估算值
- **双协议解析**（v3 新增）：公开资料里这台秤有两套互相冲突的包格式逆向，
  解析器两套都实现并自动判别，真机上哪套对固件都能测
- 历史记录：列表、趋势图（Swift Charts）、最近/最低/最高体重，可滑动删除；
  点任意一条记录进详情页，看完整成分估算、原始阻抗和测量时身高，也能改归属/删除
- **多成员档案**（v3.2 新增）：一台秤全家共用，每人一份档案（姓名/性别/年龄/身高），
  测量页可切换当前成员，历史可按成员筛选，记错人了可以长按记录「改归属」
- **手动输入**（v3.2 新增）：年龄、身高在档案编辑里直接打字输入；没带秤时可在
  历史页右上角手动录入体重（无阻抗，体脂等按无阻抗公式估算）
- 档案页：成员的性别、年龄、身高（存 UserDefaults），用于下发给秤的测量命令和算 BMI
- 全部数据只存在手机本地（Documents 里的 `records.json`），源码里没有任何网络代码

## 蓝牙协议与体重公式

这台秤在公开资料里有**两套互相冲突**的逆向解析，体衡两套都实现（见
`App/ScalePacketParser.swift`），按包内特征自动判别：

**协议 A**（来源：公开逆向文章 <https://www.awen.me/post/bca6fedc.html>）

| 项目 | 值 |
| --- | --- |
| 服务 | `0000ffb0-0000-1000-8000-00805f9b34fb` |
| 写入特征（无响应写） | `0000ffb1-...`（FFB1） |
| 通知特征 | `0000ffb2-...`（FFB2） |
| 触发命令 | 连接并开启通知后，向 FFB1 写入 `[0x10, 0x00, 性别, 年龄, 身高cm]`，性别 1=女、2=男 |

FFB2 通知包（包头 `0xAC`）：

- 包类型在 `data[2]`：`0x00` 实时、`0x80` 已稳定未锁定、`0x02` 最终锁定
  —— 本 App **只有收到锁定包才保存记录**（同一次上秤 3 秒内的重复锁定包会去重）
- 体重在 `bytes[10:13]`，24 位大端整数：

  ```
  weight_kg = (value - 0x680000) / 1000.0
  ```

- `bytes[4:6]` 与 `bytes[6:8]` 为两个阻抗原始值（Ω），以 `bytes[4:6]` 为主阻抗。

**协议 B**（来源：开源项目 <https://github.com/maoziban/smart-body-scale-IOS> 的协议说明）

- 包头 `0xAC`、长度 ≥ 19，操作码在 `data[18]`：`0xD5` 体重包、`0xD6` 阻抗包
- 体重包：体重在 `bytes[3:6]`，
  `weight_kg = ((data[3]-0x68)<<16 | data[4]<<8 | data[5]) / 1000.0`；
  `data[6] == 0x02` 为已锁定；阻抗在 `bytes[8:10]` 大端，≥1500 时 ×0.88 校正
- 阻抗包：阻抗在 `bytes[2:4]` 小端，同样有 ≥1500 时 ×0.88 的校正

判别顺序为先 B 后 A，并要求体重落在 2–300 kg 才采信，避免误解。

解析与估算逻辑有一份 Python 复刻在 `tools/parse_check.py`，用两套协议的样例
和公式样例验证：

```bash
python3 tools/parse_check.py   # A: 13.75 kg / 67.25 kg 锁定；B: 82.05 kg 锁定、阻抗 1344 -> PASS
```

## v3：Liquid Glass 界面 + 最低 iOS 27 + 身体成分估算

v3 在 v2（蓝牙直连沃莱 A1、体重/BMI/本地历史、可选写入苹果健康）之上新增：

- **身体成分估算**：锁定后按公开 BIA 经验公式估算体脂率、体水分率、肌肉量、
  骨骼肌、蛋白质、骨量、皮下脂肪（实现见 `App/BodyComposition.swift`），
  测量页以玻璃卡展示、历史记录同步保存。**是估算，不是阿福官方算法**，见下节。
  开启苹果健康同步时，体脂率也会一并写入（仍是估算值）。
- **双协议解析**：见上节，两套公开逆向都实现并自动判别。
- **Liquid Glass（液态玻璃）界面**：测量页的大字体重读数改放在玻璃卡片上，
  连接状态是可交互的玻璃胶囊，开始/停止按钮改用玻璃按钮样式；历史页的
  概览统计改成列表上方的一张玻璃卡。底部 Tab 栏在 iOS 26+ 上自动采用
  Liquid Glass，无需额外代码。
- **最低系统 iOS 27**：工程部署目标已改为 iOS 27.0，**低于 iOS 27 的设备
  无法安装这一版**；还装不了 iOS 27 的设备请继续用 v2 的 IPA。
- 因系统下限提高，移除了 iOS 16 时代的兼容代码（如自制的
  ContentUnavailableView 占位实现、旧版单参数 `onChange` 闭包）。

## v2：苹果健康中转（尝试同步进阿福）

v2 新增一个可选的苹果健康（HealthKit）中转桥，思路是：体衡称完 → 写入 iPhone
「健康」App → 阿福绑定苹果健康作为数据源时，有可能把这条体重读进去。

- **默认关闭、纯写入**：在「档案」页打开「同步到苹果健康」开关后才会写；
  只写体重（bodyMass）和 BMI（bodyMassIndex）两个类型，**不申请任何读取权限**。
- 写入失败、未授权或设备不支持 HealthKit 时静默跳过，本地记录照常保存，
  App 行为与 v1 完全一致。HealthKit 是系统本地框架，全程不联网。
- 使用步骤：
  1. 体衡「档案」页打开「同步到苹果健康」，在系统弹窗里允许写入体重/BMI；
  2. 打开蚂蚁阿福 App，按它的流程绑定「苹果健康」作为数据来源；
  3. 用体衡正常称一次；
  4. 回阿福检查这条体重是否出现。

> **未验证事项（实话）**：阿福官方材料明确列出的苹果健康数据类型是步数、
> 心率、睡眠等，**没有明说会导入体重（bodyMass）**，所以这条中转路能不能通
> 只能装上实测。另外，HealthKit 需要 `com.apple.developer.healthkit`
> entitlement（已包含在 `App/AfuScale.entitlements`），它在 SideStore
> 免费账号自签下能否顺利签入，也要等第一次安装时确认；签不进去的表现通常是
> App 装不上或健康开关无效，届时把现象反馈回来再调整。

## 身体成分估算的口径（原「已知限制」的更新）

体脂率、肌肉量、水分等指标**不在秤的蓝牙数据包里**。它们是 App 端用
体重 + 阻抗 + 身高/年龄/性别套公式算出来的；蚂蚁阿福用的是自家未公开的
BIA 系数，任何第三方实现都只能估算。v1/v2 因此只显示体重、BMI 和原始阻抗；
v3 应使用者要求加入估算，采用公开的 BIA 经验公式（Deurenberg 体脂公式族，
公式思路参考公开资料与同类开源实现，本仓库为独立实现）：

- 有阻抗体脂率：男 `0.18×BMI + 0.012×年龄 + 0.018×阻抗 − 3.2`；
  女 `0.26×BMI + 0.011×年龄 + 0.020×阻抗 − 2.5`；无阻抗时回退
  `1.20×BMI + 0.23×年龄 − 5.4（男再 −10.8）`；结果钳制在 5%–55%
- 水分率 `69.7 − 体脂率×0.55`；骨量 `体重×4.7%（男）/4.0%（女）`；
  肌肉量 = 去脂体重 − 骨量；骨骼肌 = 肌肉量×0.526；皮下脂肪 = 体脂率×0.72

估算值在界面上明确标注「估算」，与阿福显示有出入属正常，**仅供看趋势，
不作医疗用途**。若日后积累多组「阿福数值 vs 原始阻抗」对照数据，可再校准系数。

## 构建未签名 IPA（GitHub Actions，无需自己的 Mac）

1. 把本目录推到一个 GitHub 仓库。
2. 打开仓库的 **Actions** 页，运行 **Build unsigned IPA** 工作流
   （push 时也会自动运行）。它会在 `macos-latest` 上：
   - `brew install xcodegen` 并 `xcodegen generate` 生成 Xcode 工程
     （工程定义在 `project.yml`，源码在 `App/`，部署目标 iOS 27）
   - 用 `CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO` 编译出 `.app`
   - 打包成 `Payload/` 结构的 `AfuScale-unsigned.ipa`
3. 在该次运行的 **Artifacts** 里下载 `AfuScale-unsigned-ipa`，里面就是未签名 IPA。

> 本地有 Mac 的话也可以：装 XcodeGen → `xcodegen generate` → 打开
> `AfuScale.xcodeproj` 构建，效果相同。

## 用 SideStore 安装

1. 把 `AfuScale-unsigned.ipa` 传到 iPhone（隔空投送、文件 App、网盘均可）。
2. 在 SideStore 里点 `+`，选择这个 IPA，用你的 Apple ID 自签安装。
3. 体衡没有任何扩展/小组件，**只占 1 个 App ID**；免费证书 7 天到期前在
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
  ScalePacketParser.swift  数据包解析（双协议） + 触发命令
  BodyComposition.swift    身体成分估算（公开 BIA 经验公式）
  Models.swift             档案、记录、本地 JSON 存储
  HealthKitManager.swift   苹果健康中转（只写体重/BMI/体脂率，默认关）
  AfuScale.entitlements    HealthKit entitlement
  Info.plist               蓝牙/健康用途说明（中文）等
project.yml                XcodeGen 工程定义（bundle id: com.kcv.afuscale）
.github/workflows/build-ipa.yml
tools/parse_check.py       解析与估算逻辑验证脚本
```

## 开源许可与资料来源

- 本项目以 **MIT License** 开源（见 `LICENSE`）。
- 协议 A 来源：awen.me 逆向文章 <https://www.awen.me/post/bca6fedc.html>
- 协议 B 与公式思路来源：<https://github.com/maoziban/smart-body-scale-IOS>
  （该仓库未附许可证，本项目未复制其代码，仅按其公开的协议说明与公式思路独立实现）
- 「蚂蚁阿福」「沃莱」「ICOMON」为各自权利方的商标，本项目与之无隶属关系，
  仅为个人设备互操作目的。
