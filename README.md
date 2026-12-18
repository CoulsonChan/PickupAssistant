# 取件助手

按驿站整理待取包裹的 iPhone App。支持粘贴短信、通过快捷指令自动导入、到站提醒和取件归档。记录通过 SwiftData 保存在本机。

<p>
  <img src="取件助手%20iOS%20原生预览/浅色/01%20首页.png" alt="浅色首页" width="220">
  <img src="取件助手%20iOS%20原生预览/深色/09%20首页单件左滑.png" alt="深色首页左滑取件" width="220">
  <img src="取件助手%20iOS%20原生预览/浅色/02%20驿站详情.png" alt="驿站详情" width="220">
</p>

## 在 Xcode 中运行

使用 Xcode 27.3 打开 [PickupAssistant.xcodeproj](PickupAssistant/PickupAssistant.xcodeproj)，选择 iPhone 模拟器并按 ⌘R。最低部署版本为 iOS 17，原生工程无第三方依赖。

- **PickupAssistant Demo** 使用独立内存库，提供示例包裹。首页单件驿站可左滑标记已取，多个包裹可进入详情逐件处理或批量确认。
- **PickupAssistant** 使用正常数据库。真机运行时在 Signing & Capabilities 中选择自己的开发团队。已有用户升级前请保留原应用，核实签名和 App 标识。

在 Xcode 选择正常方案并按 ⌘U 运行单元测试和界面测试。更多细节见[开发与运行说明](PickupAssistant/开发与运行说明.txt)。

## 短信自动导入

先安装 App。iOS 27 用户可从 App 的“导入 → 自动导入”添加[配套快捷指令](https://www.icloud.com/shortcuts/a4bf6d91da344793b3117465cab169ee)。该链接仅安装快捷指令。iOS 17 至 26 的设置见[自动导入速查](Docs/取件助手%20自动导入速查.txt)。

启用后，快捷指令会把含“取”的新信息正文交给 App。App 在本机排除验证码、取餐等无关信息，提取取件码，并按驿站、取件码和日期去重。系统自动化写入正常数据库，演示模式也不例外。测试请使用虚构样本。

内嵌模板关联签名团队及 App 标识。变更后请参考[自动化制作与分享](Docs/取件助手%20iOS%2027%20自动化制作与分享.txt)重新导出并验证。可在仓库根目录执行 `python3 -B PickupAssistant/Tools/test_automation.py` 检查模板规则。

## 设计与原型

- [产品需求](取件助手%20PRD%20V1.0（修订版）.md) · [核心流程](Docs/取件助手%20V1.0%20产品梳理与核心流程.txt)
- [信息架构与线框图](取件助手%20V1.0%20信息架构与线框图) · [高保真视觉方案](取件助手%20V1.0%20高保真%20UI%20方案) · [原生界面预览](取件助手%20iOS%20原生预览)
- [交互原型](pickup-prototype) 使用 React 和 Vite。在该目录使用 Node.js 22.22 或兼容版本运行 `npm ci` 和 `npm run dev`。
- [历史资料](Docs/Archive) 保留早期版本的导入规则、备选方案和测试记录。当前自动化以 App 内嵌的单字“取”规则为准。
