# 界面设计规范（新增功能）

- 版本：1.0
- 生效日期：2026-12-31
- 状态：生效
- 约束对象：AI 后续在本项目中新增的页面、控件、交互、数据和状态展示
- 适用平台：本项目的 iOS SwiftUI 应用（`BlankTabView`）

## 1. 优先级、适用边界

### 1.1 优先级

发生冲突时，按以下顺序执行：

1. **用户本次及后续的明确要求**。用户要求可以覆盖本规范中的任何一条，但只覆盖其明确指定的范围。
2. **本设计规范**（本文件）。
3. 现有代码、旧页面和其它文档的写法。

现有代码不符合本规范时，不能作为“先例”或“例外”引用。新增功能不得复制现有页面中的固定点数字号、自绘控件和自定义颜色。

### 1.2 适用范围

本规范自生效日起约束 **AI 新增的功能**，包括新增页面、新增控件、新增弹窗、新增状态展示、新增数据可视化，以及新增功能中会与用户交互的部分。

以下范围暂不整改，除非用户明确要求：

- 首页（`Pages/ProfilePage.swift`）及其所有子页面。
- 设置页、首页的排行 / 勋章 / 皮肤 / 家族 / 成员等详情页面。
- 其它存量页面：影视、音乐、图片、媒体源管理等。本次只写规范和说明文档，不借机重排、重绘或替换它们已有的界面。

后续如果用户要求在存量页面中新增一部分界面，则**新增的那一部分**必须遵守本规范；未提出修改的既有界面保持原样。用户要求对某个存量页面做整体改造时，以用户要求为准，并在交付说明中记录偏离项。

### 1.3 术语

- **必须 / 不得**：硬性要求。违反即为不符合本规范。
- **默认**：没有用户明确要求时，必须采用。
- **优先**：优先方案；采用替代方案时必须能从原生能力、可访问性或平台限制得到理由。
- **原生控件**：SwiftUI 自带的控件或系统框架提供的标准控件，包括 `Button`、`List`、`Form`、`Picker`、`Section`、`NavigationStack`、`TabView`、`.searchable`、`.sheet`、`.alert` 等，以及 Apple 系统框架提供的标准界面（如 `VideoPlayer`、Swift Charts）。
- **自绘**：用 `Canvas`、`Path`、自定义 `Shape`、位图、`GeometryReader` + 手势等方式，自己画出本应由系统控件显示的按钮、分段控件、播放条、分页器、图表、进度条、导航栏或弹窗。
- **内容画面**：用户媒体内容及其封面、海报、头像、专辑封面、照片、视频画面。内容画面可以包含任意颜色；它不是软件自身的控件配色。

## 2. 必须使用 SwiftUI 原生控件，不得自绘

### 2.1 基本规则

1. 所有可点击、可切换、可输入、可选择、可导航、可拖动的界面元素，必须使用对应领域的 SwiftUI 原生控件或系统框架标准控件。
2. 不得为了视觉统一而重画系统控件；不得用 `onTapGesture`、`DragGesture`、`LongPressGesture` 等挂在普通 `Text` / `Image` / `Shape` 上来冒充按钮、开关、列表选择、分页或播放控制。
3. 不得用 `Canvas`、`Path`、自定义 `Shape`、`GeometryReader` 计算边框、手工绘制图标或自绘图表来替代系统控件或系统图表。新增功能的图表必须使用 Apple 的 Swift Charts（`Chart`、`BarMark`、`LineMark` 等）；不能自绘柱状图、折线图、圆环图或进度指示器。
4. 导航、列表、表单、搜索、筛选、弹窗、确认、分享、媒体选择、播放等交互，必须使用下表列出的原生入口。
5. 标准控件的系统字体、字重、系统配色和动态字体行为必须保留；不得用自绘背景或自定义字体整体覆盖系统控件的外观。
6. 当前项目已有的内置音乐界面（`Vendor/MusicUI`）属于存量集成，不在本次整改范围；但新增功能不得再引入或仿造第三方自绘控件。

### 2.2 控件与用途对照

| 用途 | 必须使用的原生能力 |
| --- | --- |
| 页面与导航 | `NavigationStack`、`NavigationLink`、`TabView`、`ToolbarItem`、`.navigationTitle`、`.navigationDestination` |
| 列表与分组 | `List`、`Form`、`Section`、`GroupBox`、`DisclosureGroup`、`ContentUnavailableView` |
| 按钮与菜单 | `Button`、`Menu`、`Link`、`ShareLink`、`EditButton`、swipe actions、`.contextMenu`、`.confirmationDialog` |
| 选择与输入 | `Picker`（分段 / 菜单 / 列表）、`Toggle`、`Slider`、`Stepper`、`DatePicker`、`TextField`、`SecureField`、`TextEditor`、`PhotosPicker` |
| 搜索与刷新 | `.searchable`、`.searchScopes`、`.refreshable` |
| 反馈与状态 | `ProgressView`、`Gauge`、`Label`、`ContentUnavailableView`、系统 `alert` / `sheet` / `fullScreenCover` / `popover` |
| 媒体播放与查看 | SwiftUI `VideoPlayer`（AVKit）或系统标准播放界面；系统相册 / 文件选择器；地图、联系人等用对应的系统框架 |
| 图表 | Swift Charts（`Chart` 与 Mark 类型） |
| 图标 | SF Symbols（`Image(systemName:)`）或内容自带图片；不得手画图标 |

允许使用 `VStack`、`HStack`、`ZStack`、`Grid`、`LazyVStack`、`LazyVGrid`、`ScrollView`、`Spacer`、`Divider`、`.padding`、`.background` 等原生布局和容器来承载上述控件。**组合原生控件**是允许的；**仿造原生控件**是不允许的。

### 2.3 禁止清单

新增功能中禁止：

- 自绘分段选择器、Tab 栏、工具栏、搜索栏、迷你播放条、播放进度条、分页器、下拉刷新指示器或手势返回。
- 用 `Shape` / `Canvas` / `Path` 画按钮底板、开关、滑块、评分星星、加载动画，来代替 `Button`、`Toggle`、`Slider`、`ProgressView` 或 SF Symbols。
- 在普通视图上用手势模拟 `Button` / `NavigationLink` / `List` 选择；点击区域必须由原生控件承担。
- 自绘 `sheet`、`alert`、确认框、操作表或自定义键盘。
- 新引入 UIKit 控件并用 `UIViewRepresentable` 包装自绘外观；只有在 SwiftUI 没有对应原生能力、且用户明确同意时才可使用 UIKit 系统控件。
- 用截图、位图或自定义渲染来伪装成原生控件。

### 2.4 内容画面、布局装饰与例外的边界

- 用户媒体内容（海报、缩略图、专辑封面、头像、照片、视频画面）可以用 `Image`、`AsyncImage` 或系统播放器显示；若它们可点击，外层必须使用原生 `Button` / `NavigationLink`。
- 系统 `Shape` / `RoundedRectangle` 可以用作**非交互**的裁切、容器背景或分隔，不得用来承载点击、拖动、选择或状态切换；也不得借此重画系统控件。
- 沉浸式媒体查看（全屏视频、全屏图片）可隐藏系统栏、使用黑色底；仍需使用 `VideoPlayer`、原生 AVKit 播放界面或 `TabView(.page)` 等系统能力承载交互，不另画播放控制条。
- 如果原生控件确实无法满足需求，先向用户说明并请用户决定；不得自行降级为自绘方案。用户明确要求自绘或指定例外时，仅在该明确范围内执行，并在交付说明和代码注释中记录。

## 3. 语义字号与语义字重

### 3.1 基本规则

1. 新增界面中的所有文字，必须使用 SwiftUI 的语义文字样式（`Font.TextStyle`）和语义字重（`Font.Weight`）。
2. 禁止使用固定点数字号：不得出现 `.font(.system(size: ...))`、`Font.system(size: ...)`、`UIFont.systemFont(ofSize: ...)`、`Font.custom(_:size:)`、固定字号的 `AttributedString` / `NSAttributedString` 文本，或自定义字体。
3. 禁止用数值字重代替语义字重；字重只使用 `.regular`、`.medium`、`.semibold`、`.bold` 等 `Font.Weight` 值，并遵守 3.3 的范围。
4. 需要字号变化时，改选语义文字样式，不得临时加一个“差不多大”的固定点数。需要布局尺寸时用 `@ScaledMetric` 等处理间距和图标尺寸，不能用它伪造文字字号。
5. 同一信息层级在同一个功能内应始终使用同一种语义样式和字重；不要因为某个页面空间更窄就临时改用另一个固定字号。
6. 系统控件（导航栏、Tab 栏、系统按钮、`Form` / `List` 行等）的字号由系统自动提供；没有明确需要时，不覆盖系统字体的样式或字重。
7. 导航栏、Tab 栏和系统弹窗采用系统默认字体；不得为了“统一视觉”手动画一个标题栏或自己设置导航标题字重。
8. 动态字体、辅助功能字号必须正常生效。不得强制固定字号或用整体缩放绕过 Dynamic Type。
9. 数字计时、进度和计数可使用 `.monospacedDigit()`；它只稳定数字宽度，不改变字号，允许使用。

允许的写法示例：

```swift
Text("分区标题")
    .font(.headline)
    .fontWeight(.semibold)

Text("辅助说明")
    .font(.footnote)
    .foregroundStyle(.secondary)

Text("125")
    .font(.title3)
    .fontWeight(.semibold)
    .monospacedDigit()
```

禁止的写法示例：

```swift
.font(.system(size: 16, weight: .semibold))
.font(.system(size: 13))
Text("标题").font(.system(.title2, design: .rounded, weight: .bold))
UIFont.systemFont(ofSize: 14)
```

> `.font(.system(.headline))` 虽然可能使用语义样式，但容易与 `.system(size:)` 混用；新增代码统一写成 `.font(.headline)`，需要强调时再使用 `.fontWeight(...)`。

### 3.2 语义字号使用范围

下表规定每个 `Font.TextStyle` 的使用场景。字号层级按“页面标题 → 区块标题 → 行标题 → 正文 → 辅助信息”递减，不得随意跳级或把大标题用于小区域。

| 语义字号 | 使用范围 | 字重范围和说明 |
| --- | --- | --- |
| `.extraLargeTitle`、`.extraLargeTitle2` | 仅用于用户明确要求的全屏引导页、欢迎页或强视觉主标题；每个场景最多一处。不得用于列表、卡片、普通导航、弹窗或按钮。 | `.bold` 或 `.semibold`；没有明确需求时不用。 |
| `.largeTitle` | 顶层页面的系统大标题或一个页面唯一的主标题。优先直接使用系统大标题；只有在页面没有系统导航大标题时才手工应用。不得用于卡片、列表行、分区或弹窗。 | `.bold` 或 `.semibold`。 |
| `.title` | 一级页面的内容主标题、详情页顶部的主名称，或需要压过普通分区标题的一处重点标题。每屏最多一处，不与 `.largeTitle` 同时用于同一页面。 | `.bold` 或 `.semibold`。 |
| `.title2` | 二级标题：弹窗标题、重要卡片或大区块的标题、详情页中的次级标题。不要用于普通列表行文字。 | `.semibold` 或 `.bold`。 |
| `.title3` | 主要分区标题、分组标题、数值摘要卡的主数值。可用于多个并列分区，但同一层级的标题必须一致。 | `.semibold` 或 `.bold`；数值可配合 `.monospacedDigit()`。 |
| `.headline` | 列表行的主标题、表单行的主要标签、主要按钮文案、需要第一眼看到的字段或状态标题。 | `.semibold` 或 `.bold`；原始系统 `.headline` 未改字重时优先保持默认。 |
| `.subheadline` | 列表行副标题、次级字段值、主标题下方的一行说明、紧凑卡片内的标签。 | `.regular` 或 `.medium`。 |
| `.body` | 默认正文、长段说明、输入内容、普通字段值。没有明确理由时，新页面的普通文字以 `.body` 为基线。 | `.regular`；需要强调所在行的短标签时可用 `.medium`，不要整段加粗。 |
| `.callout` | 与控件相邻的简短说明、摘要、辅助引导或引用型提示；不用于长正文或列表主标题。 | `.regular` 或 `.medium`。 |
| `.footnote` | `Form` / `Section` 的 footer、时间、来源、单位、校验提示、表单帮助文字。 | `.regular` 或 `.medium`；错误信息可用系统语义色，但仍用语义字号。 |
| `.caption` | 图片说明、标签、徽章、元数据、图表的简短轴标签、列表行的附加信息。 | `.regular`、`.medium` 或 `.semibold`；不要用来承载大段正文。 |
| `.caption2` | 极短的计数、状态微标签、图标旁的行内计数。只用于非必要的小信息，每个屏幕少量使用。 | `.regular` 或 `.medium`；不得作为必要正文。 |

补充约束：

- 一个页面里不要为了“层级多”而同时使用超过约 4 个主要字号层级；优先通过间距、分组和分隔建立层级。
- 可点击控件的默认文字样式由原生控件决定。只有当控件需要比默认更明显的层级时，才按上表选择 `.headline` 等语义样式；不要为了变大变小自行指定点数。
- 文字过长时优先换行、增加行数、精简文案或调整布局，不要把文字缩小到不可读；`caption2` 以下没有更小的法定语义字号，因此不能用固定字号继续缩小。
- 图标与文字并排时，图标用 `.imageScale(...)` 或与相邻文字相同的语义 `.font(...)` 对齐；不得为图标写固定点数。

### 3.3 语义字重使用范围

| 字重 | 使用范围 |
| --- | --- |
| `.regular` | `.body`、`.callout`、`.footnote`、普通说明和输入内容的默认字重。 |
| `.medium` | 次级标签、短字段值、徽章文字、需要轻度强调的控件/副标题。 |
| `.semibold` | 行标题、分区标题、主要按钮文案、选中状态或关键数据的默认强调字重。 |
| `.bold` | 页面主标题、空状态标题、极少数关键数值或一级主标题。不要给长段正文、整列表或多处正文同时加粗。 |
| `.light`、`.thin`、`.ultraLight` | 新增功能中不使用。 |
| `.heavy`、`.black` | 新增功能中不使用；确有强视觉需求时先按“用户明确要求”处理。 |

字重也要符合“用户要求优先”的规则；如果用户指定了某个强调，则只在用户指定的范围内偏离上表。

## 4. 页面背景与黑白墨阶配色

### 4.1 页面背景

1. 新增页面的页面级背景默认使用 iOS 的系统灰色分组背景：

   ```swift
   Color(uiColor: .systemGroupedBackground)
   ```

2. 使用 `List` / `Form` 时，优先采用系统的分组列表样式和系统提供的背景；不要再叠一层自绘背景。使用自定义 `ScrollView` 页面时，页面背景必须铺到安全区域：

   ```swift
   .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
   ```

3. 内容卡片、分组表面使用系统提供的表面色 `Color(uiColor: .secondarySystemGroupedBackground)`；需要更浅或更深的嵌套层时使用 `Color(uiColor: .tertiarySystemGroupedBackground)` 或系统的 `GroupBox`。不得使用白色/黑色自定义色块来伪造分组。
4. 导航栏、工具栏和 Tab 栏使用系统默认材质和颜色；不要手画背景条或强制改成自定义颜色。
5. `sheet` / `fullScreenCover` 中的新页面如果没有使用系统 `Form` / `List`，同样以 `systemGroupedBackground` 为默认底色。
6. 沉浸式媒体查看是背景例外：全屏视频、全屏图片可以用黑色作为内容底；这是影像内容区域，不是普通页面的默认底色。退出沉浸模式后回到系统灰色页面背景。

### 4.2 黑白墨阶

软件自身的配色只用黑、白、灰组成的墨阶；不使用彩色品牌色、彩色渐变和装饰性彩色。

| 角色 | 系统语义色 | 用途 |
| --- | --- | --- |
| 主墨色 | `Color.primary`（或 `.label`） | 主要文字、主要图标、需要强调的标题和关键数值。 |
| 次墨色 | `Color.secondary`（或 `.secondaryLabel`） | 次级说明、来源、副标题。 |
| 辅助墨色 | `.tertiary` | 更弱的辅助信息、占位提示。 |
| 禁用 / 最低对比墨色 | `.quaternary` | 禁用状态、极弱装饰分隔。 |
| 选中 / 强调控件色 | `.primary` | 新功能的控件 tint 使用单色墨阶。优先对根容器使用 `.tint(Color.primary)`，让按钮、滑块、进度指示器等原生控件保持单色。 |
| 分割线 | `Divider()` 或系统 `separator` | 分区、行间分隔。 |
| 页面底色 | `systemGroupedBackground` | 页面和滚动内容默认背景。 |
| 卡片 / 分组表面 | `secondarySystemGroupedBackground` | 分组卡片、内容表面。 |

使用规则：

1. 浅色外观下，主墨色呈黑色，向次级和辅助层级逐步变浅；深色外观下由系统的 `primary` / `secondary` / `tertiary` / `quaternary` 自动反相，禁止为了“必须是黑色”而在深色背景上硬写黑字。
2. 新功能不得使用 `Color(hex:)`、`Color(red:green:blue:)`、自定义 Assets 色板或未列入上表的颜色。除非用户明确要求，否则不新增彩色品牌色。
3. 图片、海报、专辑封面、头像和用户照片属于内容画面，保留原始颜色，不做黑白滤镜，也不受墨阶限制。
4. **系统语义色例外**：系统为错误、危险操作和平台状态提供的颜色（例如 `role: .destructive`、错误文本的系统红色）只在表达该语义时保留系统原生表现；不得把它用作装饰色、品牌色或普通选中色。能用墨阶和系统控件表达清楚的，不使用彩色。
5. 不使用自绘渐变、发光、装饰性阴影来制造层次；层级默认用系统背景、分组、分隔线、字体层级和间距表达。系统控件自带的材质和阴影保留。
6. 需要支持浅色与深色外观；不得强制 `lightColorScheme` 来规避配色问题。

### 4.3 背景与配色的落地顺序

新增页面时按以下顺序实现：

1. 先选择原生容器：`NavigationStack`、`List` / `Form`、`Section`、`GroupBox` 或 `ScrollView`。
2. 确定页面背景为 `systemGroupedBackground`（或让系统分组容器提供）。
3. 用系统表面色表达卡片和分组，用 `Divider()`、间距和分组建立层次。
4. 用 `.primary` / `.secondary` / `.tertiary` / `.quaternary` 表达文字和图标层级。
5. 最后只对需要强调的原生控件设置 `.tint(Color.primary)`；不要逐个手写按钮背景色。

## 5. 交付前检查清单

每新增一个功能，提交和交付前逐条检查：

- [ ] 所有按钮、切换、输入、选择、导航、搜索、弹窗和媒体控制均使用 SwiftUI / 系统原生控件。
- [ ] 新增代码中没有用 `Canvas`、`Path`、自定义 `Shape`、位图或手势仿造控件。
- [ ] 新增图表使用 Swift Charts 或系统原生图表能力，没有自绘图表。
- [ ] 新增代码没有 `.font(.system(size: ...))`、`Font.custom`、`UIFont.systemFont(ofSize:)` 或固定字号文本。
- [ ] 所有字号均为 `.largeTitle` / `.title` / `.title2` / `.title3` / `.headline` / `.subheadline` / `.body` / `.callout` / `.footnote` / `.caption` / `.caption2` 等语义样式，且符合 3.2 的使用范围。
- [ ] 所有字重均为 `.regular` / `.medium` / `.semibold` / `.bold` 等 `Font.Weight`，且符合 3.3 的范围。
- [ ] 页面默认背景为 `systemGroupedBackground`，卡片表面使用系统 secondary / tertiary background；没有自定义白底或彩色底。
- [ ] 控件 tint 为单色墨阶；没有自定义彩色品牌色、渐变或装饰色；系统语义色只用于错误 / 危险 / 平台状态。
- [ ] 图片、图标、按钮和文字在浅色 / 深色外观及动态字体下均可读。
- [ ] 如用户要求覆盖了本规范，交付说明中写明覆盖范围。

如检查中发现现有页面不符合上述规则，但用户没有要求整改，不要顺手修改；在交付说明中单独注明即可。

## 6. 与现有页面的关系

目前项目中的首页及首页详情页大量使用固定点数字号、自绘卡片轮廓、自绘图表和自绘头图；影视、音乐、图片等页面也有类似存量实现。这些属于**规范生效前的存量代码**：

- 本次不修改首页及其子页面。
- 本次不为其它存量页面单独做视觉整改。
- 新功能不得复制这些写法作为“项目常见做法”。
- 以后若用户要求整改存量页面，先按用户要求确定范围，再按本规范执行；未明确的前置约束和例外记录在交付说明中。
