# SkyWatch

中文 iPhone App 与小、中号主屏组件，最低 iOS 17。个人设备使用。无账号、后台或第三方依赖。

- [需求基准](REQUIREMENTS.md) · [UI 参考索引](UI/README.md)
- [打开本地设计稿、编号入口、交互说明及流程图](UI/index.html) · [页面与组件清单](UI/Components.md)
- [Xcode 工程](SkyWatch.xcodeproj) · [共享模型](Shared/Core.swift) · [网络适配](Shared/Feed.swift)
- [应用入口](App/WeatherApp.swift) · [组件入口](Widget/SkyWidget.swift)

## 运行

1. 在装有完整 Xcode 的 Mac 上打开 SkyWatch.xcodeproj，选 **SkyWatch** 共享方案和 iOS 17 或更新版本的 iPhone 模拟器。建议 Xcode 16 以上。使用 iOS 26 SDK 在兼容系统运行时由系统工具栏提供原生 Liquid Glass 外观。
2. 真机安装前在 Project → Build Settings → User-Defined 将 **SKY_BASE** 改为自己的唯一反向域名，例如 com.yourname.SkyWatch。两个 Target 的 Bundle ID 分别由 SKY_BASE 和 SKY_BASE.Widget 展开。**SKY_GROUP** 默认展开为 group. 加上 SKY_BASE。若用已有组，可直接修改 SKY_GROUP。
3. 两个 Target 的 Signing & Capabilities 选择同一开发团队并开启自动签名。在 Apple Developer 注册对应 App Group，将两个 App ID 都关联该组。核对两个 Target 的 App Groups 勾选同一实际组名，Info.plist 的 SkyGroup 与 entitlements 的组值需一致。若 Xcode 写入了字面组名，检查与 SKY_GROUP 展开值相同。团队需要支持该能力。没有共享容器时会提示存储错误，不会静默改用两套数据。
4. 运行一次 App，默认进入山茶。主屏长按添加「天气」组件，选小号或中号。长按组件 → 编辑小组件 → 地点，可以选「使用默认」或某个简称。同尺寸组件可由系统堆叠。时间按钮请求单项更新，点其他区域通过 skywatch://place/UUID 进入对应页。系统调度可能延后，滑动堆叠不触发联网保证。
5. 修改组名相当于切换数据容器。旧组数据不会自动迁移。已配套晴空与月白图标，外观由系统主屏图标设置决定。未配置商店发布。

在完整 Xcode 环境可用以下命令检查模拟器构建。

```sh
cd SkyWatch
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project SkyWatch.xcodeproj -scheme SkyWatch -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

## 数据与隐私

- 首次仅写入上证指数、恒生指数、纳斯达克综合指数，对应山茶、远山、白露。列表保存 UUID 和顺序，主动删空仍写入空数组。更名不影响已选组件。成本与数量可以独立留空。使用中性别名，输入校验只能拦截部分真实名称和代码。天气外观不能作为安全保护。
- 共享组内 weather.json 保存本机配置、真实标的、可选填写值和最后成功的报价。通过独立文件锁及原子替换避免组件与 App 相互覆盖，尝试标记为不备份。文件没有额外应用层加密。主屏可能显示成本。无持仓上传、分析 SDK 或自建服务。联网时腾讯行情 会收到查询词、所请求的代码及常规网络元数据，供应方能推知关注标的。
- 当前使用腾讯行情非正式 HTTPS 接口，报价及分时来自 web.ifzq.gtimg.cn，搜索来自 smartbox.gtimg.cn。原 Yahoo 适配器停用。接口可能延迟、限流、变更或缺少部分市场与代码。仅供个人查看。
- 现价、昨收、最高、最低分别取 qt 数组的 3、4、33、34 项。第 30 项是服务方更新时间，可能晚于收盘。按交易所时区解析后转为设备时间。休市不保证实时。请求失败保留上次数据，缺分时则隐藏走势。
- 分时过滤空值、越界与乱序点，横轴包含午休，缺点间直接连接。交易所同日收盘后公布的最后数值落在右端。圆滑模式的两个控制点均在相邻端点构成的矩形中。零线仅使用昨收。百分比按两位小数显示，温度保留两至六位小数。
- 进入详情或回前台按上次请求间隔 60 秒判断，进入列表及下拉请求全部，点时间强制请求该项，同项进行中不重复。组件通过 WidgetKit 请求约每十五分钟重新加载并按需取数，具体执行由系统决定，不保证亮屏即刷新。App 更新后通知 WidgetKit，手动点时间可请求网络。中号组件的左右按钮切换并请求该项行情。没有后台持续轮询。

## 验证

在本目录执行离线测试，依赖 Swift、plutil 与 Python 3。虚构报价只存在于 Tests 与 UI，均不加入构建。

```sh
sh Tests/check.sh
```

使用真实网络复测三个预置项和一次美股搜索。

```sh
swiftc Shared/Core.swift Shared/Feed.swift Tests/Live.swift -o /tmp/skywatch-live
/tmp/skywatch-live
```

本机 Swift 6.1.2 已通过核心编译执行、两端语法解析、配置文件与工程引用检查。2026-12-12 的联网复测解析出 12 月 11 日三个指数的报价，走势点含末值依次为 240、346、391，AAPL 美股搜索 1 条。另一次命令行公开请求遇到限流。未覆盖全部市场的真实搜索。

### 2026-12-12 模拟器实测

Xcode 26.3（17C529），iOS 26.2 SDK，iPhone 17 Pro 模拟器，iOS 26.3.1（23D8133）。通用模拟器与无签名 iOS 设备 Debug 构建通过，均嵌入 SkyWidget.appex。修复了范围条尺寸参数和独立 PNG 云纹加载，复测冷启动时进程保持运行，测试期间未观察到崩溃。

- 冷启动与列表 显示当前可用报价。点时间停留在列表，点白露卡片回到对应详情。
- 系统已注册扩展。小号与中号 在主屏实际显示，均读到 App Group 中的数据。点击中号时间后仅山茶的请求记录更新，报价时间保持供应方原值。点击主体返回山茶详情。
- 截图为模拟器实际画面，未填持仓。尚未验证真机签名和安装、实例覆盖与系统堆叠交互、透明与着色外观、极大字号以及全部编辑和断网路径。后续可按 [验收路径](UI/Components.md) 继续。
