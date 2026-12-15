# MiPix 下载/保存到手机后相册名显示为 mipix —— 问题定位与方案选项

- 排查对象：MiPix / 米影相册（Flutter Android，纯本地 + SMB2 备份），仓库当前快照 `83855bd`
- 排查方式：只读代码与依赖源码核对（未修改任何业务代码）
- 结论性质：已定位到确定性的代码原因；个别 ROM 的相册名大小写呈现需真机确认（见 2.4）
- 关联版本：`app/pubspec.lock` 中 `photo_manager 3.9.0`；`compileSdk 36 / targetSdk 35`

---

## 1. 结论摘要

1. **直接原因：下载目标目录是写死的。** 所有“保存到手机”的图片都被写入 `Pictures/MiPix`，视频写入 `Movies/MiPix`，代码从未使用来源相册名。用户看到的 `mipix` 相册就是这个硬编码目录对应的媒体库 bucket。
2. **不是 MediaStore 阻止归类，而是写入目录决定了相册。** MediaStore 没有“原始相册”这一概念，`BUCKET_ID / BUCKET_DISPLAY_NAME` 由文件父目录推导：写到哪个目录，就归到哪个相册。
3. **备份端是扁平结构，原始相对路径已经丢失。** NAS 上只保存 `<rootPath>/<相册显示名>/<文件名>`（如 `相机/IMG_0001.jpg`），本地原始的 `DCIM/Camera`、`Pictures/Gallery/owner/生活` 等路径信息没有落盘，因此下载时最多只能拿到“相册显示名”。
4. **改动可行且不需要新增权限（Android 10+）。** 只要把 `relativePath` 从固定值改为“来源相册名”，MediaStore 会自动建立/复用对应 bucket；MiPix 本地相册页也会自动出现该相册。难点不在技术，而在产品取舍：**相册重名、旧文件迁移、Android 9 及以下不生效**。
5. **附带发现几处相关缺陷**（与命名问题同链路，建议一起修；详见 11.1 / 11.2）：
   - 相册网格多选下载不区分图片/视频，视频也会走 `saveImage`（`Images` 集合），可能失败或产生异常记录；
   - 该路径用 `readFile` 把视频整段读入内存，大视频有 OOM 风险（查看器单张下载已经改为流式落盘）。
   - 设置页展示的“下载目录 `/storage/emulated/0/Download/MiPix`”与实际写入位置不一致，属过期文案。

---

## 2. 当前实现路径（入口、写入方式、目录名）

### 2.1 两个下载入口

| 场景 | 入口 | 写入 API | 目标目录（硬编码） |
|---|---|---|---|
| SMB 查看器，单张图片 | `_downloadRemote`，`app/lib/screens/photo_viewer_screen.dart:719` | `PhotoService.saveBytesToGallery`（`photo_service.dart:409`）→ `PhotoManager.editor.saveImage` | `Pictures/MiPix`（`photo_viewer_screen.dart:760`） |
| SMB 查看器，单个视频 | 同上，`photo_viewer_screen.dart:723-750` | `PhotoManager.editor.saveVideo` | `Movies/MiPix`（`photo_viewer_screen.dart:740`） |
| SMB 相册网格，多选下载 | `_downloadSelected`，`app/lib/screens/photo_grid_screen.dart:636` | `PhotoService.saveBytesToGallery`（不区分视频） | `Pictures/MiPix`（`photo_grid_screen.dart:655`） |

补充：

- 查看器的“下载”按钮只在 `isRemote == true` 时出现（`photo_viewer_screen.dart:554-568`），本地照片不走这条链路。
- `PhotoService.saveFileToGallery`（`photo_service.dart:395-404`，基于 `saveImageWithPath`）目前**没有任何调用方**，属于预留/死代码。
- 原生层没有自己的保存实现：`MainActivity.kt` 只注册了 `mipix/keepalive`、`mipix/permission`、`mipix/video_thumbnail` 三个通道（`MainActivity.kt:33-35`），不存在原生 MediaStore 写入代码。

### 2.2 写入方式：photo_manager → MediaStore

- Dart 侧：`PhotoManager.editor.saveImage(bytes, filename, relativePath)` / `saveVideo(file, relativePath)`。
- Android 侧（photo_manager 3.9.0 的 `IDBUtils`）：
  - **Android 10（API 29）及以上**：把 `relativePath` 原样写入 `MediaStore.MediaColumns.RELATIVE_PATH`，`MediaProvider` 据此创建目录并计算 bucket；
  - **Android 9（API 28）及以下**：`relativePath` 被忽略。
    - 图片：`saveImage(bytes)` 不设置 `DATA`，而旧版 `MediaProvider` 要求插入时必须带路径（`no path was provided when inserting new file`），因此**图片下载在 Android 9 及以下会直接失败**；
    - 视频：走 `else` 分支，落到 `Movies/<时间戳>.<扩展名>`。
  - 即：**“按相册归类”只在 Android 10+ 能通过 `relativePath` 实现；Android 9 及以下连下载本身都需要改走“先落盘到公共目录 + `saveImageWithPath`”或原生实现。**
- 全程不经过 MiPix 自己的相册数据库：写入后由 `MediaWatcher`（`app/lib/providers/photo_provider.dart:114-124`，`main_screen.dart:73-75`）监听媒体库变更，自动刷新照片与相册列表。

### 2.3 `mipix` 这个名称的出处

代码中与“下载目录”相关的字面量只有三处：

- `app/lib/screens/photo_viewer_screen.dart:760` → `relativePath: 'Pictures/MiPix'`
- `app/lib/screens/photo_viewer_screen.dart:740` → `relativePath: 'Movies/MiPix'`
- `app/lib/screens/photo_grid_screen.dart:655` → `relativePath: 'Pictures/MiPix'`

文档层也把它当作既定行为记录：

- `README.md:25`：“另存到系统相册 `Pictures/MiPix`”
- `app/技术问题与方案.md:1239`：`saveVideo(..., relativePath: 'Movies/MiPix')`

`mipix` 与包名 `com.chesereri.mipix` 没有代码关联；设置页的 `Download/MiPix`（`settings_screen.dart:110-114`）也没有对应写入实现，是过期文案。**结论：相册名唯一来源是上述硬编码 `Pictures/MiPix`（视频为 `Movies/MiPix`）。**

### 2.4 关于大小写（`MiPix` vs 用户看到的 `mipix`）

- 代码写入的是 `MiPix`（大写 M/P）。
- 相册列表展示的名字来自 `AssetPathEntity.name`，Android 上即 `BUCKET_DISPLAY_NAME`（`photo_service.dart:190`、`209-215`；photo_manager 在 `AndroidQDBUtils.getAssetPathList` 中读取该列）。
- AOSP `MediaProvider` 计算 bucket 名时取父目录名（保留原大小写），但不同 ROM/相册应用可能对展示名做归一化。用户观察到 `mipix`，**需要在反馈机型上查一次 `bucket_display_name` 确认是 ROM 展示差异还是历史遗留目录**。
- 无论大小写，它都指向同一个硬编码目录，不影响本报告结论。
- 说明：本仓库为浅克隆（仅 1 个提交），无法核对历史版本是否曾使用小写字面量；若反馈用户安装的 APK 不是当前快照，需要按对应提交再确认一次。

---

## 3. 根因分析：为什么相册名不跟随来源分组

### 3.1 主因：路径写死，且下载代码拿不到/没用来源相册

- 两个入口都没有把“来源相册”传给写入函数：
  - 查看器 `PhotoViewerScreen` 的入参只有 `photos / initialIndex / isRemote / serverId`（`photo_viewer_screen.dart:45-59`），**没有相册名字段**；
  - 网格多选虽然有 `widget.albumName` 和 `smbCurrentPathProvider`，但 `_downloadSelected` 完全没用，直接写死 `Pictures/MiPix`（`photo_grid_screen.dart:636-656`）。
- 因此这是**产品实现层面的固定值**，不是系统规则限制。

### 3.2 MediaStore 的归类规则

- 媒体库按“文件所在目录”形成 bucket：
  - `BUCKET_ID` ≈ 父目录路径（小写归一后的 hash）；
  - `BUCKET_DISPLAY_NAME` ≈ 父目录名。
- 所以“相册名”完全由 `RELATIVE_PATH` 的最后一级目录决定。写 `Pictures/MiPix` 就只会有一个 `MiPix` 相册；写 `Pictures/相机` 才会出现 `相机` 相册。
- `RELATIVE_PATH` 的顶层目录受 MIME 类型限制（AOSP `MediaProvider` 校验，详见第 4 节）：图片只能是 `DCIM` / `Pictures`，视频在 Android 10 只能是 `DCIM` / `Movies`（Android 11+ 才允许 `Pictures`）。这会影响方案选择，但不构成“只能写 MiPix”的限制。

### 3.3 深层原因：备份端扁平化，原始路径未保留

- 备份时远端结构为 `<rootPath>/<相册名>/<文件名>`，相册名由 `PhotoService.albumNameOf` 从本地绝对路径推导并本地化（`photo_service.dart:792-797`、`802-817`；调用点 `transfer_provider.dart:992-997`、`1806-1815`）。
- 例如本地 `DCIM/Camera` 备份为 NAS 的 `相机/`；本地 `Pictures/Gallery/owner/生活` 备份为 `生活/`。
- 下载时能拿到的只有：
  - 远端文件相对路径（`MediaItem.path`，如 `相机/IMG_0001.jpg`，构造见 `smb_service.dart:416-432`）；
  - 当前所在相册目录（`smbCurrentPathProvider`，`smb_provider.dart:64`）。
- 由于备份没有保存“原始相对目录”，**无法 100% 还原到 `DCIM/Camera` 或 `Pictures/Gallery/owner/生活`**，只能按“相册显示名”重建一个同名相册，或借助本地现有相册做反向匹配。

### 3.4 MiPix 自身的相册分组方式

- 本地相册列表直接从 MediaStore bucket 构建：`PhotoService.getLocalLibrary`（`photo_service.dart:177-238`），相册名取 bucket 名并做本地化映射（`_displayName`，`photo_service.dart:687-700`）。
- 分组规则：`relativePath` 以 `Pictures/Gallery/` 开头 → 「我的相册」，否则 → 「更多相册」（`_isMinePath`，`photo_service.dart:703-707`）。
- 这意味着：
  - 只要写入目标变了，MiPix 相册页会**自动**出现新相册，无需改相册数据模型或做迁移；
  - 现有 `Pictures/MiPix` 里的旧文件不会自动搬家，会继续以 `mipix` 相册存在，除非另做迁移功能。

---

## 4. Android 版本、Scoped Storage 与权限限制

| 系统版本 | `relativePath` 是否生效 | 写入 MediaStore 所需权限 | 图片落点/限制 | 视频落点/限制 | 备注 |
|---|---|---|---|---|---|
| Android 9（API 28）及以下 | **否**（photo_manager 忽略） | `WRITE_EXTERNAL_STORAGE` 运行时授权（Manifest 已声明，`maxSdkVersion=29`） | 无默认值：`saveImage(bytes)` 不带 `DATA`，插入会失败 | 默认落到 `Movies/<时间戳>.<扩展名>` | 想下载并按相册归类，必须原生直写文件 + `MediaScannerConnection`，或先写公共目录再 `saveImageWithPath` |
| Android 10（API 29） | 是 | 无需存储权限（插入自己创建的媒体） | `DCIM`、`Pictures` | `DCIM`、`Movies`（**不含 Pictures**） | 本应用 targetSdk 35，`requestLegacyExternalStorage` 不再生效，强制 Scoped Storage |
| Android 11–12（API 30–32） | 是 | 无需存储权限 | `DCIM`、`Pictures` | `DCIM`、`Movies`、`Pictures` | 读取他人媒体仍需 `READ_EXTERNAL_STORAGE` |
| Android 13–15（API 33–35） | 是 | 无需存储权限 | `DCIM`、`Pictures` | `DCIM`、`Movies`、`Pictures` | 读取需 `READ_MEDIA_IMAGES` + `READ_MEDIA_VIDEO`（已声明） |

关键点：

- **不需要** `MANAGE_EXTERNAL_STORAGE`，也不建议为这个需求引入。
- `RELATIVE_PATH` 不能写任意顶层目录：例如图片写 `Movies/xxx`、Android 10 视频写 `Pictures/xxx`，`MediaProvider` 会抛 `IllegalArgumentException`（“Primary directory ... not allowed ...”）。
- Manifest 现状：`READ_MEDIA_IMAGES/VIDEO`、`READ_EXTERNAL_STORAGE(max 32)`、`WRITE_EXTERNAL_STORAGE(max 29)` 均已声明（`AndroidManifest.xml:8-25`），Android 10+ 改归类目录**无需新增权限**。
- Android 11+ 应用默认只能修改/删除自己插入的媒体；本需求只做新增，不受影响。
- 重名文件由 `MediaProvider` 自动生成唯一名（如 `IMG_0001 (1).jpg`），不会覆盖既有文件。

---

## 5. 可选方案与取舍

### 方案 A：按“来源相册名”写入 `Pictures/<相册名>` / `Movies/<相册名>`

**做法**

- 图片来源：查看器取 `photo.path` 的父目录最后一段（远端路径如 `相机/xxx.jpg` → `相机`）；网格多选取 `smbCurrentPathProvider` 的最后一段（空路径/服务器根目录时回退）。
- 图片写 `Pictures/<相册名>`，视频写 `Movies/<相册名>`。
- 增加名称清洗：替换 `\ / : * ? " < > |` 与控制字符、去掉首尾空格和点、限制长度（建议 ≤ 60 字符，规避 FAT/exFAT 255 字节限制）、过滤 `CON/PRN/AUX/NUL/COM1..9/LPT1..9` 等保留名；清洗后为空则回退 `MiPix`。
- 保持 `MiPix` 作为“无相册信息/名称非法”时的兜底目录。

**优点**

- 改动集中，只动下载目标与名称推导，不涉及备份链路、数据模型、权限。
- Android 10+ 立即生效；MiPix 相册页自动出现对应相册，无需迁移。
- 语义直观：从 `相机` 相册下载的图，落到名为 `相机` 的本地相册。

**风险与限制**

1. **同名不同目录 → 出现两个同名相册。** 例如 NAS 的 `相机` 与系统 `DCIM/Camera`：MiPix 两者都显示为「相机」，用户会看到两张“相机”卡片；`微信` 与系统 `Pictures/Weixin` 同理（`_displayName` 会把 Weixin 映射为「微信」）。
2. **同名同目录 → 与原有相册混在一起。** 若 NAS 相册名恰好等于某个既有目录名（如 `Weixin`），下载文件会并入真实相册，无法区分来源。
3. **非法/超长名称可能导致插入失败**，必须做清洗与回退。
4. **Android 9 及以下不生效**：图片下载会直接失败（无 `DATA`），视频仍落到 `Movies` 根目录；要彻底支持需原生实现或“先落盘 + `saveImageWithPath`”。
5. 远端根目录下的零散文件（不属于任何相册）仍只能回退 `MiPix`。
6. 重复下载会产生 `xxx (1).jpg` 之类的副本，属 MediaStore 正常行为，但用户可能认为是重复文件。

**对 MiPix 分组展示的影响**

- `Pictures/<相册名>` 不在 `Pictures/Gallery/` 下 → 新相册出现在「更多相册」。
- 相册按最近一张的 `modifiedDateTime` 排序，刚下载的相册会排在最前。
- 若下载时未传 `creationDate`，`DATE_TAKEN/DATE_ADDED` 会被设为当前时间（photo_manager 行为），日期分组会显示为“今天”，不是原拍摄日期。

---

### 方案 B：方案 A + 优先复用本地已存在的同名相册目录（推荐）

**做法**

- 下载前枚举本地 MediaStore bucket，构建 `显示名 → relativePath` 映射（如 `相机 → DCIM/Camera`、`微信 → Pictures/Weixin`；本地 bucket 名先按 `_displayName` 归一，再与 NAS 相册名匹配）；映射必须唯一才采用，存在多个同名目录时不猜。
- 命中则写回原始目录（图片 `DCIM/Camera`，视频同样允许 `DCIM/Camera`）；未命中则按方案 A 写 `Pictures/<相册名>`。
- 映射可缓存，不必每次下载都全量扫描。

**优点**

- 对“本机备份后又下载回来”的主场景，能真正回到原相册（相机、微信等），不会产生同名双卡片。
- 与用户直觉最一致：下载后照片出现在原来的相册里。

**风险与限制**

1. **NAS 相册可能来自其他设备**，本机没有同名目录 → 仍走方案 A，出现新相册。
2. **合并进原相册后无法区分“下载副本”和“本地原图”**；若原图仍在，会出现重复照片。
3. 同名目录歧义（例如多个 `相机` 目录）需要明确策略：不合并、回退新建，或让用户选择。
4. 反向映射逻辑依赖本地相册命名，属于启发式，需要在真机覆盖 MIUI 常见目录。
5. Android 9 及以下同样受 `relativePath` 失效限制。

**对 MiPix 分组展示的影响**

- 命中 `DCIM/Camera` 时并入「系统相册 → 相机」；命中 `Pictures/Weixin` 时并入「更多相册 → 微信」；
- 未命中时同方案 A。

---

### 方案 C：写入 `Pictures/Gallery/<相册名>`（归入「我的相册」）

**做法**

- 图片写 `Pictures/Gallery/<相册名>`，利用 MiPix 现有规则进入「我的相册」。

**优点**

- MiPix 内会出现在「我的相册」，符合“用户自己的相册”这一分区语义。

**风险与限制**

1. **视频无法统一放这里**：Android 10 视频不允许 `Pictures` 顶层，只能 `Movies`；图片和视频会被拆成两个相册，体验割裂。
2. MIUI 系统相册是否也把 `Pictures/Gallery/*` 归入「我的相册」**需真机确认**；若不一致，会出现 MiPix 与系统相册分区不同的情况。
3. 若用户已有同名 MIUI 相册（可能在 `Pictures/Gallery/owner/<名>`），仍会出现同名双相册或误合并。
4. 相较方案 A 没有解决核心重名问题，只是换了分区。

**结论**：不建议作为默认方案；仅当产品明确要求“下载内容进入我的相册”时再考虑。

---

### 方案 D：保持单一目录，只改名/可配置

**做法**

- 保留“所有下载进同一个相册”，把 `MiPix` 改为更明确的名字（如 `米影相册`），或增加设置项让用户自定义下载目录。
- 同步修正设置页过期文案。

**优点**

- 改动最小、风险最低；不会产生同名相册；行为可预期。
- 可作为过渡版本，先消除“mipix 看起来像应用私有目录”的困惑。

**风险与限制**

- **不满足“归类到正确相册”的核心诉求**，只是改善命名。
- 若设置项允许任意路径，需要额外的路径校验与 Android 版本兼容处理。

---

### 方案 E：备份时记录原始相对路径，下载时精确还原（高保真，成本最高）

**做法**

- 备份阶段把“相册显示名 → 原始相对目录”的映射持久化（本地偏好/数据库，或 NAS 侧边文件），下载时按映射写回 `DCIM/Camera`、`Pictures/Gallery/owner/生活` 等。
- 需要处理历史备份（没有映射数据）与跨设备备份。

**优点**

- 唯一能真正还原原始目录结构的方案；不依赖启发式匹配。

**风险与限制**

1. 改动跨备份与下载两条链路，涉及数据迁移与兼容，工作量最大。
2. 同一显示名可能对应多个原始目录（`DCIM/Camera` 与 `Pictures/Gallery/owner/相机`），映射本身也可能多义。
3. 历史 NAS 数据无映射，仍需方案 A/B 兜底。
4. 如果产品目标只是“下载后能在合理相册里看到”，投入产出比低。

---

### 方案对比

| 方案 | 归类效果 | 改动量 | 同名相册风险 | Android 9 支持 | 对 MiPix 相册页影响 |
|---|---|---|---|---|---|
| A. `Pictures/<名>` | 按来源相册名归类 | 小 | 高（常见相册易重名） | 否 | 新相册进「更多相册」 |
| B. A + 复用本地同名目录 | 尽量回到原相册 | 中 | 低（唯一命中才复用） | 否 | 并入原相册或进「更多相册」 |
| C. `Pictures/Gallery/<名>` | 按名归类，进「我的相册」 | 小 | 高 | 否 | 图片进「我的相册」，视频被迫分离 |
| D. 单一目录改名/可配置 | 不归类 | 最小 | 无 | 是（仅命名） | 单相册 |
| E. 记录原始路径 | 精确还原 | 大 | 低 | 需原生实现 | 回到原始分区 |

---

## 6. 建议路线（供版本排期参考）

**P0（先修“所有下载都进 mipix”）**

1. 抽一个统一的下载落盘服务/函数，图片与视频分流（视频改流式落盘 + `saveVideo`），修掉网格多选把视频当图片保存的问题。
2. 目标目录改为“来源相册名”：图片 `Pictures/<清洗后的相册名>`，视频 `Movies/<清洗后的相册名>`；无相册信息或名称非法时回退 `MiPix`。
3. 补齐名称清洗与长度限制；补充单元测试（可纯逻辑测试名称推导与清洗）。
4. 同步更新 `README.md:25`、`技术问题与方案.md:1239`、设置页“下载目录”文案。

**P1（解决同名双相册，需产品拍板）**

- 若产品接受“下载后回到原相册”，实施方案 B：优先复用本地唯一同名相册目录，否则新建。
- 明确重名策略：允许多个同名相册 / 自动合并 / 加前缀区分；建议在设置里提供“下载保存位置：按来源相册 / 统一 MiPix”开关，默认按来源相册。

**P2（可选）**

- 需要精确还原历史目录时再做方案 E；旧 `Pictures/MiPix` 文件是否迁移，单独评估（可提供一次性“整理下载文件”功能，默认不自动动用户数据）。

**明确不建议**

- 为写入任意目录而申请 `MANAGE_EXTERNAL_STORAGE`；
- 在 Android 10 上把视频写入 `Pictures/*`（会被 MediaProvider 拒绝）；
- 直接改 `Pictures/Gallery/*` 作为默认方案（视频分区与系统相册一致性都有问题）。

---

## 7. 关键文件与函数位置

| 文件 | 位置 | 作用 |
|---|---|---|
| `app/lib/screens/photo_viewer_screen.dart` | `45-59` | 查看器构造参数；当前不接收来源相册信息 |
| 同上 | `554-568` | 远端才显示「下载」按钮 |
| 同上 | `719-775` | `_downloadRemote`：单张图片/视频下载入口 |
| 同上 | `738-741` | 视频 `saveVideo`，硬编码 `Movies/MiPix` |
| 同上 | `757-761` | 图片 `saveBytesToGallery`，硬编码 `Pictures/MiPix` |
| `app/lib/screens/photo_grid_screen.dart` | `636-675` | `_downloadSelected`：多选下载；不区分视频、整段读内存 |
| 同上 | `648-656` | 循环内 `saveBytesToGallery(relativePath: 'Pictures/MiPix')` |
| 同上 | `103-108`、`136-143` | 远端当前路径与当前相册媒体列表 |
| `app/lib/services/photo_service.dart` | `395-404` | `saveFileToGallery`（当前无调用方） |
| 同上 | `409-420` | `saveBytesToGallery`：图片写入 MediaStore 的统一封装 |
| 同上 | `177-238` | `getLocalLibrary`：本地相册三段式分组 |
| 同上 | `190`、`209-215` | 相册名来自 bucket 名（`AssetPathEntity.name`） |
| 同上 | `687-700` | `_displayName`：Camera→相机、Weixin→微信等本地化 |
| 同上 | `703-707` | `_isMinePath`：`Pictures/Gallery/*` 归入「我的相册」 |
| 同上 | `792-797`、`802-817` | `albumNameOf` / `albumDirOf`：备份时由本地路径推导相册名（可参考其反向映射思路） |
| `app/lib/services/smb_service.dart` | `416-432` | 远端 `MediaItem.path` 为 NAS 相对路径（下载时推导相册名的依据） |
| 同上 | `779-844`、`851-906` | SMB 相册扫描；`Album.id` 为相对目录，`name` 为最后一段 |
| `app/lib/screens/albums_screen.dart` | `225-241` | 打开 SMB 相册时设置 `smbCurrentPathProvider` 与 `albumName` |
| `app/lib/screens/smb_screen.dart` | `100-104`、`186-190` | 从服务器根目录浏览时 `albumName = server.name`（实现时不可直接用它当相册名） |
| `app/lib/providers/smb_provider.dart` | `64` | `smbCurrentPathProvider`：当前浏览的远端目录 |
| `app/lib/models/models.dart` | `25-46`、`112-127` | `MediaItem` / `Album` 字段定义 |
| `app/lib/providers/photo_provider.dart` | `114-124` | 媒体库变更监听，下载后自动刷新 |
| `app/lib/screens/main_screen.dart` | `73-75` | 启动媒体库监听 |
| `app/lib/screens/settings_screen.dart` | `103-116` | “下载目录”文案（与实现不一致） |
| `app/android/app/src/main/AndroidManifest.xml` | `8-25`、`32` | 读写权限；`requestLegacyExternalStorage` |
| `app/android/app/build.gradle.kts` | `10`、`27-28` | `compileSdk 36`、`minSdk`、`targetSdk 35` |
| `app/android/app/src/main/kotlin/com/chesereri/mipix/MainActivity.kt` | `33-35` | 仅 3 个原生通道，无保存逻辑 |
| `app/pubspec.yaml` / `app/pubspec.lock` | `15` / `419-426` | `photo_manager` 版本（实际 3.9.0） |
| `README.md` | `25` | 现状行为文档：`Pictures/MiPix` |
| `app/技术问题与方案.md` | `1239` | 现状实现记录：`Movies/MiPix` |

---

## 8. 验收标准建议（供 P0 需求定稿）

1. 从 NAS 相册「相机」下载一张图片：不再出现在 `mipix`；目标目录为 `Pictures/相机`（或按方案 B 回到 `DCIM/Camera`），相册名显示为「相机」。
2. 从 NAS 相册「相机」下载一段视频：进入 `Movies/相机`（或按方案 B 回到原视频相册），不出现视频被当作图片保存的异常记录。
3. 相册网格多选图片 + 视频混合下载：两类文件分别进入正确目录，全部成功，无 OOM。
4. 相册名包含 `:`、`?`、`/`、超长字符或为空：能清洗/截断/回退到 `MiPix`，不崩溃、不产生非法目录。
5. 远端根目录零散文件：回退 `MiPix`，行为与此前一致。
6. 重复下载同名文件：生成唯一文件名，不覆盖、不报错。
7. Android 9 及以下：明确为已知限制（图片下载失败 / 视频落 `Movies` 根目录），或按产品决策实现原生写入。
8. 下载完成后 MiPix 照片页/相册页自动刷新，无需重开应用。
9. 既有 `Pictures/MiPix` 内的历史文件不被修改或删除。
10. README、技术文档、设置页文案与实际行为一致。

---

## 9. 需要产品确认的问题

1. **归类目标**：同名新相册（方案 A）还是尽量回到原相册（方案 B）？这决定是否会引入“两个相机/两个微信”的问题。
2. **重名策略**：允许并存、自动合并、还是加前缀（如 `MiPix-相机`）？
3. **旧文件**：`Pictures/MiPix` 中已有下载文件是否迁移？默认建议不动，另提供可选整理功能。
4. **Android 9 及以下**：是否必须支持按相册归类？若必须，需要排原生写入的实现与测试。
5. **是否保留“统一保存到 MiPix”选项**：部分用户可能更希望所有下载集中在一个目录，建议做成设置开关而非硬性改变。
6. **日期**：下载文件是否需要保留原拍摄时间（传 `creationDate`），否则相册内会按“下载当天”排序。

---

## 10. 附：本次排查的边界

- 未修改任何业务代码；仓库工作区除本报告外无改动。
- 未连接真机，ROM 对 `bucket_display_name` 的大小写呈现、MIUI 对 `Pictures/Gallery/*` 的分区展示均标注为“需真机确认”。
- 依赖行为基于 `photo_manager 3.9.0` 源码与 AOSP `MediaProvider`（Android 10/11/13）的校验逻辑核对；不同 ROM 的定制可能带来差异，落地前建议在反馈机型上做一次 adb 验证（查询 `MediaStore` 的 `relative_path` 与 `bucket_display_name`）。

---

## 11. 补充说明（追加，仍为只读分析）

### 11.1 视频整段读入内存：位置、触发条件、后果与流式改造点

#### 11.1.1 精确调用链与代码位置

多选下载的每个选中项都走同一条路径，**没有按 `item.isVideo` 分流**：

1. `PhotoGridScreen._downloadSelected`：`app/lib/screens/photo_grid_screen.dart:636-675`
   - `636-639`：从 `_remoteItems()` 取选中项（远端相册列表同时包含图片和视频，`_remoteItems` 见 `136-143`；`MediaItem.isVideo` 定义在 `app/lib/models/models.dart:49`）；
   - `648-650`：`for (final item in selected)` → `final data = await SmbService().readFile(server, item.path);`
   - `652-656`：把整段 `data` 交给 `PhotoService.saveBytesToGallery(...)`。
2. `SmbService.readFile`：`app/lib/services/smb_service.dart:1008-1066`
   - `1015-1019`：默认 `useCache: true`（`1011`），若命中原图缓存，直接 `cachedFile.readAsBytes()` 把整个文件读进内存；
   - `1034-1036`：文件大小 ≥ `_rangeParallelThresholdBytes`（512 KB，`1006`）时走 `_readFileParallel`；
   - `1037-1045`：小于 512 KB 时单连接顺序读，`List<int> bytes` 累加后 `Uint8List.fromList`；
   - `1047-1049`：读完后再把整段字节写入图片缓存（`SmbService` 不区分图片/视频）。
3. `SmbService._readFileParallel`：`smb_service.dart:1069-1087`
   - 按 4 路分块（`_rangeChunkParallelism = 4`，`1005`），4 个 `_readRange` 并发；
   - 每块返回后先全部保留在 `parts`，再 `Uint8List(total)` 分配整份结果并逐块 `setRange` 拷贝。
4. `SmbService._readRange`：`smb_service.dart:1091-1105`
   - 每块都用 `final bytes = <int>[]; ... bytes.addAll(chunk);` 累积，最后 `Uint8List.fromList(bytes)` 再复制一次。
5. `PhotoService.saveBytesToGallery`：`app/lib/services/photo_service.dart:409-420`
   - 调用 `PhotoManager.editor.saveImage(data, filename: ...)`，把整段字节通过 MethodChannel 传给原生；
   - 原生 `photo_manager` 的 `saveImage(bytes)` 会构造 `ByteArrayInputStream`、用 `ExifInterface` 解析（MP4 不是 EXIF 支持的格式，很可能在这一步抛异常），然后复制到 MediaStore 输出流。

对照：查看器单张下载已经做了视频流式处理（`photo_viewer_screen.dart:723-750`）——`remoteFileSize` 取大小，`openRemoteVideoRange` 分块读取，`tempFile.openWrite()` 直接落盘，再 `PhotoManager.editor.saveVideo(tempFile, ...)`。**网格多选没有复用这套逻辑。**

#### 11.1.2 触发条件

- **类型条件**：选中项 MIME 为 `video/*`（`MediaItem.isVideo`）。远端相册列表通过 `SmbService.getMediaItems` 返回图片 + 视频，因此多选“全选”或多选视频时必然触发。
- **大小条件**：没有业务层大小限制。`readFile` 在 **≥ 512 KB** 时自动切到 4 路并行的整段读取；几乎所有视频都远超该阈值。小于 512 KB 的文件也会整段读，只是绝对量小。
- **缓存条件**：如果该远端路径之前已被缓存（`image_cache_*`），会走 `readAsBytes()`，仍然是整文件进内存，只是少了分块累积的开销。
- **机型/内存条件**：应用 Manifest 未声明 `android:largeHeap="true"`（`AndroidManifest.xml` 中无该属性），可用 Java/Dart 堆通常为 128–512 MB（随机型、系统版本、是否 32 位进程而变）。是否 OOM 取决于文件大小、同时存活的分块数、GC 时机、以及下载时其他内存占用（缩略图/图片解码等），**不存在一个固定的“超过 X MB 必崩”阈值**。
- **批量条件**：多选批量下载时逐项串行读取，但上一项的字节要等 `saveBytesToGallery` 返回后才可能释放；若 GC 不及时，后一项会在前一项尚未完全释放时继续申请，风险叠加。
- **重试条件**：`readFile` 失败会重试最多 3 次（`1026-1063`），每次重试都会重新分配整份缓冲区，内存峰值和耗时都会放大。

#### 11.1.3 内存放大估算与后果

以文件大小 `S` 估算（64 位 Dart VM 上，growable `List<int>` 的每个元素约占 8 字节，且扩容后容量通常大于实际长度）：

- 4 路并行读取阶段：4 个 `List<int>` 同时增长，仅元素存储就约 `4 × (S/4) × 8 = 8S` 字节，按扩容余量可能更高；
- 每块收尾时 `Uint8List.fromList` 再复制一份，`Future.wait` 返回后 4 个 `Uint8List` 合计约 `S`；
- `_readFileParallel` 再分配 `Uint8List(S)` 并 `setRange` 拷贝，峰值再增加约 `S`；
- 之后 `saveBytesToGallery` 通过 MethodChannel 传原生，平台通道和 Kotlin `ByteArray` 通常还会各有一份拷贝。

因此，**峰值内存通常是文件大小的数倍，最坏可接近 10 倍量级**。例如 100 MB 视频，峰值可能达到数百 MB 到 1 GB；在 128–256 MB 堆的机型上很容易触发 OOM，512 MB 堆的机型也可能在 200–300 MB 视频上失败。若命中缓存，虽然避开了 `List<int>` 放大，但 `readAsBytes` + 通道拷贝 + 原生 `ByteArray` 仍是 2–3 份整文件。

实际后果：

1. **进程被系统杀死/崩溃**：Dart VM 分配失败时可能直接 abort 进程（表现为应用闪退），而不是抛一个可恢复的异常；`_downloadSelected` 的 `catch (_)` 未必有机会执行，批量下载会中断且没有断点。
2. **单项失败**：若在 `saveImage` 阶段失败（例如 MP4 被 `ExifInterface` 拒绝），内层 `catch (_) { fail++; }` 会把它计为失败，用户只看到“成功 N，失败 M”，不知道原因。
3. **视频被登记成图片**：即使 `saveImage` 没有抛异常，它也是往 `Images` 集合插入，可能生成一条 MIME 为 `video/mp4` 的异常图片记录，缩略图/播放都会异常。
4. **UI 卡顿甚至 ANR**：`readFile` 的 `addAll`、`Uint8List.fromList`、`setRange` 都在主 isolate 执行；大文件读取期间会长时间占用 UI 线程。
5. **磁盘占用**：`readFile` 默认把整段视频写入 `image_cache_*`（`cache_service.dart:319-326`），一次下载会在缓存目录留下同尺寸副本，直到配额淘汰；若 `saveImage` 失败，这份缓存还会残留。
6. **重试放大**：网络抖动触发重试时，整段分配会重复发生，用户感知为长时间卡住后失败。

#### 11.1.4 改成流式写入需要动哪几个函数

最小改动（只修多选下载）：

1. **`_downloadSelected`**（`photo_grid_screen.dart:636-675`）
   - 在 `for` 循环内按 `item.isVideo` 分流：
     - 视频：`SmbService().remoteFileSize(server, item.path)` 取大小 → `getTemporaryDirectory()` 建临时文件 → `tempFile.openWrite()` → `await for (chunk in SmbService().openRemoteVideoRange(server, item.path, 0, total)) { sink.add(chunk); }` → `finally sink.close()` → `PhotoManager.editor.saveVideo(tempFile, relativePath: ...)` → 删除临时文件；
     - 图片：保留现有 `readFile` + `saveBytesToGallery`（图片体积通常可控，若也要防大全景图可另加阈值）。
   - 这是查看器 `_downloadRemote`（`photo_viewer_screen.dart:723-750`）已经在用的写法，可直接复用。
2. **`SmbService.remoteFileSize`**（`smb_service.dart:1118-1141`）
   - 无需改动，直接复用；它用独立连接读 `file.size`，不加载文件内容。
3. **`SmbService.openRemoteVideoRange`**（`smb_service.dart:1149-1168`）
   - 无需改动，直接复用；它已经是 `async*` 分块流，`finally` 关闭独立连接。
4. **`PhotoService`**（`photo_service.dart`）
   - 建议新增一个与 `saveBytesToGallery` 对称的封装，例如 `saveVideoFileToGallery({required String filePath, String? relativePath})`，内部调用 `PhotoManager.editor.saveVideo`，让下载服务不直接依赖 `PhotoManager`；这不是必须，但便于两个入口共用。
5. **建议抽公共下载函数**（避免两处重复）
   - 例如在 `PhotoService` 或新的 `DownloadService` 中提供 `downloadRemoteMediaToGallery({required SmbConfig server, required MediaItem item, required String relativePath})`：
     - 视频走“`remoteFileSize` + `openRemoteVideoRange` + `IOSink` + `saveVideo` + 删除临时文件”；
     - 图片走 `readFile` + `saveBytesToGallery`；
     - 由 `_downloadSelected` 和 `_downloadRemote` 共同调用。
   - 这样相册名推导、名称清洗、视频/图片分流只维护一份。
6. **`SmbService.readFile` / `_readFileParallel` / `_readRange`**（`smb_service.dart:1008-1105`）
   - 本次修复**不需要改**这三个函数；它们仍服务于图片显示等“确实需要整份字节”的场景。
   - 但应在注释或调用约束中明确：**不要把 `readFile` 用于视频等大文件下载**。若后续要加通用的“下载到文件”能力，可新增 `Future<void> downloadToFile(config, remotePath, File target, {onProgress})`，内部复用 `openRemoteVideoRange`，避免再走 `readFile`。
7. **缓存策略**
   - 视频流式下载不应调用 `readFile`，因此也不会写入 `image_cache_*`；如果复用 `readFile` 读取图片，建议显式评估 `useCache` 是否符合预期（当前默认会缓存整份原图）。
8. **同类风险点（本次不必改，但建议记录）**
   - 远端“分享”仍用 `SmbService().readFile`（`photo_viewer_screen.dart:702`），分享大视频会有同样的整段内存问题；
   - 查看器的图片下载仍走 `readFile`（`photo_viewer_screen.dart:752`），超大图片/RAW 也有风险，可按同一思路加阈值或流式落盘。

#### 11.1.5 验证建议

- 用 50 MB、200 MB、500 MB、1 GB 的远端视频分别做“多选下载”，观察是否闪退、`adb logcat` 是否有 `OutOfMemoryError`/`Aborted`、下载完成后临时文件是否清理。
- 下载期间观察 UI 是否卡顿、缓存目录（`image_cache_*`）是否新增同尺寸文件。
- 对比查看器单张下载（已流式）与网格多选下载的内存曲线，确认修复后两者一致。
- 覆盖 Android 10 与 Android 13+ 各一台，确认 `saveVideo` 的 `relativePath` 生效。

---

### 11.2 设置页「下载目录 /storage/emulated/0/Download/MiPix」的文案问题

#### 11.2.1 文案位置

- 文件：`app/lib/screens/settings_screen.dart`
- 行号：`103-116` 的「存储」分组
- 具体行：
  - `110-114`：`_SettingsRow(title: '下载目录', subtitle: '/storage/emulated/0/Download/MiPix', showDivider: false)`
- 该行没有 `onTap`（`settings_screen.dart:253-264` 的 `_SettingsRow` 定义，`onTap` 为空时不会显示右侧箭头，也不可点击），属于**纯展示文案**，不是可配置项。

#### 11.2.2 实际保存路径

全仓库检索 `Download/MiPix` 只命中这条文案（`settings_screen.dart:112`），**没有任何代码向 `Download/MiPix` 写入文件**。实际写入位置如下：

| 操作 | 代码位置 | 实际 `relativePath` | Android 10+ 物理路径 |
|---|---|---|---|
| 查看器，单张图片 | `photo_viewer_screen.dart:757-761` | `Pictures/MiPix` | `/storage/emulated/0/Pictures/MiPix` |
| 查看器，单个视频 | `photo_viewer_screen.dart:738-741` | `Movies/MiPix` | `/storage/emulated/0/Movies/MiPix` |
| 网格多选，图片 | `photo_grid_screen.dart:652-656` | `Pictures/MiPix` | `/storage/emulated/0/Pictures/MiPix` |
| 网格多选，视频 | 同上（未分流） | 仍是 `Pictures/MiPix`，但走 `saveImage` | 若插入成功则在 `Pictures/MiPix`，且媒体类型错误；若失败则无文件 |
| Android 9 及以下，图片 | `photo_service.dart:409-420` | `relativePath` 被忽略 | 无 `DATA`，插入失败，无文件 |
| Android 9 及以下，视频 | `photo_viewer_screen.dart:738-741` | `relativePath` 被忽略 | `/storage/emulated/0/Movies/<时间戳>.<扩展名>`（`Movies` 根目录，不在 `Movies/MiPix`） |

补充：

- `photo_manager` 在 Android 10+ 会把 `RELATIVE_PATH` 对应的目录按需创建，因此文件管理器里能看到 `Pictures/MiPix` 或 `Movies/MiPix`。
- 设置页同一分组的「本地相册根目录 /storage/emulated/0/Pictures」（`settings_screen.dart:106-109`）同样是静态文案，不是真实可配置的根目录；它只是说明本地媒体库位于 `Pictures` 体系下，容易和“下载目录”一起被误解为两个可配置路径。

#### 11.2.3 用户会看到什么误导

1. **按设置页去找文件找不到**：用户打开文件管理器进入 `Download/MiPix`，目录不存在，容易判断为“下载失败/文件丢了”；实际文件在 `Pictures/MiPix` 或 `Movies/MiPix`。
2. **与相册里看到的 `mipix` 对不上**：系统相册显示的是 `mipix`（`Pictures/MiPix` 的 bucket），设置页却写 `Download/MiPix`，用户无法把“相册里的 mipix”和“设置里的下载目录”关联起来。
3. **误以为可以配置/清理**：该行不可点击，也没有清理入口；用户可能反复点击或寻找“修改下载目录”的开关，实际不存在。
4. **清理/备份/迁移时找错位置**：用户按 `Download/MiPix` 去清理空间或迁移文件，既清不到真实文件，也可能误删 `Download` 下的其他内容；应用卸载后 `Pictures/MiPix`、`Movies/MiPix` 属于公共媒体，不会随应用删除，用户更难定位。
5. **支持与测试口径不一致**：README（`README.md:25`）和技术文档（`app/技术问题与方案.md:1239`）写的是 `Pictures/MiPix` / `Movies/MiPix`，只有设置页写 `Download/MiPix`；按设置页复现/排查会把问题带到错误目录，增加误判。
6. **“下载目录”语义误导**：Android 的 `Download` 是 `MediaStore.Downloads` 对应的公共下载集合，而当前实现走的是 `Pictures`/`Movies` 图片/视频集合；文案暗示了另一种存储语义。

#### 11.2.4 修正建议（仅文案/产品层面，不改代码）

- 短期：把该行改为实际行为，例如分两行或一行说明“图片：`Pictures/MiPix`；视频：`Movies/MiPix`”，或直接移除这行静态文案，避免误导。
- 中期：若产品确实想提供“下载目录”设置，应先让写入逻辑读取该配置并做路径/权限校验，再在设置页暴露为可点击项；不要保留“看起来可配、实际写死”的展示。
- 同步核对「本地相册根目录」这行是否也需要标注为“系统媒体库路径（只读说明）”，避免用户把它当成可配置项。

