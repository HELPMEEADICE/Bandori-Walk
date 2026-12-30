# 漫步邦多利 · Bandori Walk

0.1.12.1 测试版的源码快照。桌面端使用官方 Godot 4.7.2 Forward+，移动端使用 Mobile。浏览器使用独立的 WebGPU 引擎模板。

## 0.1.12.1 桌面切屏修复

在 Windows 和 Linux 漫游时，按住 Alt 可以暂时释放鼠标。切至其他窗口时会立即清除小地图的临时光标状态和未结束的拖动。回到游戏后，漫游和摄影模式恢复转向，地图和暂停菜单仍可使用鼠标。

在有完整资源的开发目录运行 `godot --windowed --resolution 1280x720 -- --qa --suite=focus0121 --check-capture`。该测试会模拟切出后缺失的 Alt 松开事件，并检查角色朝向。追加 `--external-focus` 会启动[临时测试窗口](tools/validation/focus_window.py)，分别检查窗口模式和全屏时的实际失焦及恢复。需要 Python 3 和 Tk，可通过 FOCUS_TEST_PYTHON 指定解释器。请在前台运行测试。

本次仅导出两个桌面版本。

## 桌面版和浏览器版构建

Windows 和 Linux x86_64 继续使用官方 4.7.2-stable 导出模板。备齐自有资源后，按 [导出预设](export_presets.cfg) 安装 Windows 模板，并将官方 Linux 模板放入 `.work/templates/`。用官方编辑器导入工程，创建 `builds/01121/windows` 和 `builds/01121/linux`，再执行以下命令。压缩脚本需要 Python 3.11 以上、zstandard、字体和动作数据的许可文件，以及 `builds/Godot-LICENSES.txt`。

```sh
godot --headless --path . --export-release Windows builds/01121/windows/BandoriWalk.exe
godot --headless --path . --export-release Linux builds/01121/linux/BandoriWalk.x86_64
python tools/build/package.py
```

[浏览器构建脚本](tools/web/build.ps1) 使用 [Hogdot 的 4.7.2 分支](https://github.com/hogdanish/hogdot/commit/f14aeaade8be75c72fde6cce49abb9dc51e9ed5f)、[本地补丁](tools/web/hogdot.patch)和 Emscripten 6.0.8。准备完整游戏资源后，PowerShell 运行 `./tools/web/build.ps1 -Godot <官方编辑器路径>`，用 `python tools/web/check.py` 校验站点，再运行 `python tools/web/serve.py`。浏览器需要 WebGPU 和安全上下文。对外部署须使用 HTTPS，并保留整个 dist/web 目录的相对路径。

[分区工具](tools/web/pages.gd) 生成校园、建筑、楼层和房间目录所需的数据。[游戏端](scripts/world/web_stream.gd) 按位置和视向调度近景、碰撞和局部交互。[浏览器端](tools/web/manager.js) 按哈希缓存分块，分区离开后回收无用资源。启动页可勾选「节省内存」，也可用 `?memory=low`。基础承托面和部分门窗仍按校保留。室内性能、长时间内存占用和移动真机体验仍需验证。

## 阅读源码

从 [主场景](scenes/main/main.tscn) 和 [入口脚本](scripts/core/main.gd) 开始。运行逻辑位于 scripts/，着色器位于 shaders/，界面译文位于 localization/。tools/ 包含 Blender 5.2.2 数据提取、资源转换、打包和验证脚本。

## 0.1.11.5 校园地图与步行导航

按 **M** 打开地图，按 **Esc** 返回。触屏可直接点右上角的小地图，桌面端可按住 Alt 移动鼠标。搜索地点、切换楼层或浏览其他学校不会移动玩家。校门传送有独立按钮。右键或长按添加本次漫游的标记。

[地图控制器](scripts/atlas/atlas.gd)管理视角、触控与搜索。[矢量绘制](scripts/atlas/sheet.gd)按比例尺分层显示校园和室内细节。[地图数据](scripts/atlas/catalog.gd)和[步行网](scripts/atlas/network.gd)按校读取，不依赖其他学校的三维场景常驻。

- 生成地图需自备三校 Blender Master、房间资料和游戏校园数据。在项目根目录创建 `.work`，用 Blender 5.2.2 后台打开各校 Master，执行 [project.py](tools/atlas/project.py)，在 `--` 后传入对应的小写学校名。准备好 NumPy、SciPy、Shapely 2.1 和 Pillow 后，先执行 `python tools/atlas/build.py nav`，再执行 `python tools/atlas/build.py`。生成的 walk.bw、atlas.bw 仅保存在本地。
- 图形测试需创建 `reports/atlas` 目录。[三校地图检查](tools/validation/atlas.gd)使用 `godot -- --qa --suite=atlas`，覆盖选校、楼层、搜索、触控和寻路。[连续步行检查](tools/validation/atlas_walk.gd)使用 `godot -- --qa --suite=atlas_walk`，由测试脚本打开沿途的门，从羽丘校门走到天文部室门前。
- 本地测试中三校共 446 个目录地点可从各校门算出路线。仅羽丘 C2-A 路线完成本轮连续实走。寻路按默认体型和可完全开启的门计算，临时障碍、实际乘梯和移动真机体验仍待验证。

## 0.1.11 移动端与触屏

左下摇杆控制方向与速度，推到外圈奔跑，点双箭头锁定。右侧滑动转向，第三人称双指缩放。轻点可达物体进行交互，长按窗扇或帘面后拖动调节开度。学士帽打开三校传送，滑杆图标打开触控与性能设置，可调整布局、左右手模式、灵敏度和画质。

[输入管理器](scripts/mobile/input_manager.gd)跟踪独立触点，配合[摇杆与按钮](scripts/mobile/pad.gd)、[四语设置面板](scripts/mobile/options.gd)和[平台接口](scripts/core/platform_io.gd)工作。Android 配置 Vulkan，iOS 与 iPadOS 配置 Metal。Mobile 使用近似玻璃透射、天空与地面反射，暂时停用会引起纹理泄漏的局部反射探针。

准备好自有资源后，运行 `godot --rendering-method mobile --resolution 1280x720 -- --simulate-touch` 可用鼠标模拟单指。运行[移动图形测试](tools/validation/mobile011.gd)前创建 `reports/mobile011` 目录，并按脚本准备本地 VRM 测试文件。另有[触摸与后台恢复测试](tools/validation/contact011.gd)、[配置读写测试](tools/validation/storage011.gd)和[反射探针对照](tools/validation/probe011.gd)。

Windows Vulkan 上的 Mobile 路线通过 41 项检查，另有 8 项输入检查及 345 项桌面回归检查。Android、iOS 和 iPadOS 真机操作、性能与功耗仍待验证。未生成移动安装包或 Web 构建。

## 0.1.10 校园照明

对准墙面按钮按 E 或鼠标左键。Del → 光照可按建筑、楼层、房间和回路控制当前校园的灯光，也可关闭启动闪动。手动操作随校园保存。可在羽丘 C2-A 天文部室体验雨夜开灯。

[照明管理器](scripts/rendering/lamp_bank.gd)管理回路、光源池和开口补光。[空间索引着色器](shaders/electric.gdshaderinc)为共享灯罩和窗户提供回路状态。准备好三校源工程、campus.bw 和本地资源后，创建 reports/lights010 目录，依次运行 [Blender 扫描](tools/lights010/scan.py) 和 [回路生成器](tools/lights010/catalog.py)，生成各校的 electric010.bw 和 grid010.bw。

[图形遍历](tools/validation/electric010.gd)覆盖 1,443 个墙面按钮。27 个站位仍需复核，午夜天气切换帧耗也有回退。另有[输入与 VRM 伸手测试](tools/validation/reach010.gd)、[配置读写测试](tools/validation/power010.gd)和[覆盖统计](tools/lights010/report.py)。测试数据与生成资源保留在本地。

## 0.1.9 窗户与窗帘

瞄准窗扇或窗帘轻按 E 开关。按住 E 向右或向上拖动增加开度，反向拖动减小，松手后保留当前开度。花咲川的「Del → 交互 → 窗户与窗帘 → 夏日后排」会设置夏季晴天、关闭教室附近的窗扇并合上后排窗帘。坐下时会检查椅子向窗边移动的空间。

[交互控制器](scripts/interaction/interaction_manager.gd)管理分扇操作和碰撞检查。[通风脚本](scripts/interaction/ventilation.gd)估算主要开口的气流、透光和局部飘雨，并联动环境声、帘面及角色物理。准备好三校源工程及本地校园数据后，先运行 [Blender 后台扫描](tools/windows019/scan.py)，再运行 [增量清单生成器](tools/windows019/catalog.py)，生成各校的 windows019.bw。

[行程测试](tools/validation/sweep019.gd)在本地覆盖 3,429 个控制组、2,963 个窗扇和 728 个帘体部件。合并玻璃、部分帘型、手指接触以及逐窗可达性仍待复核。另有[后排录制](tools/validation/film019.gd)、[角色触达测试](tools/validation/reach019.gd)和[帧耗采样](tools/validation/bench019.gd)脚本。

## 0.1.8 座椅交互

瞄准座位按 E 坐下，按空格或移动起身。坐下后瞄准窗户按 E 可开关窗。花咲川的「Del → 交互 → 座椅」菜单提供 M2-360 靠窗后排入口。

[座椅控制器](scripts/interaction/seating.gd)负责接近、转身、拉椅与起身，[骨骼控制器](scripts/avatar/rig.gd)根据 VRM 比例调整坐姿。使用自备校园资源时，在项目根目录运行 [座位扫描脚本](tools/seats/scan.py) 生成各校的 seats.bw。生成数据保留在本地。

[逐座测试](tools/validation/seats018.gd)在本地清单的 5,040 个位置完成入座、保持和起身。漏识别、特殊体型与衣物穿模仍待人工复核。

## 0.1.7 深度诊断与几何修复

按 Del 打开「场景分析」，可查看反向深度、深度精度、对数视距、对象与实例 ID、估算 LOD 和运动重投影误差。「飞到下一处问题坐标」使用独立摄影机，保留玩家位置。共面候选与重复实例来自本地扫描快照。

- [运行时采集](tools/validation/z17.gd)展开三校常驻网格和分页实例。[Rust 扫描器](tools/z17/scan.rs)在世界坐标建立 BVH，按平面距离、法线夹角和实际重叠面积筛选三角形对。
- [几何修复](tools/z17/repair.py)从原有派生流生成局部补丁，保留上游工程。[场景回归](tools/validation/zviews.gd)覆盖三校 300 个机位，分别测试 TAA 开关。几何候选仍需结合实际视角判断，全场景与性能验收尚未完成。
- [回归入口](tools/z17/pipeline.py)需要 Python、NumPy、Shapely 2.1 以上、Pillow、Rust 2021、FFmpeg 和 Godot 图形环境。另需本地校园包、中间流、对应的扫描基线、裁切记录及机位数据。可通过 GODOT_BIN 或 GODOT_EXE 指定引擎。补丁配方依赖源版本和批次编号，布局改变后应先复核对应关系。

### 三校接缝复查

[派生网格裁切](tools/z17/facade.py)处理羽丘窗边木饰面、泳池地坪、墙顶，月之森门廊、基座和墙板，以及花咲川窗框与墙顶。固定构件按各级 LOD 共同覆盖范围裁切，分页饰板只在同一网格内部处理。[运行时复查](tools/z17/verify_facade.py)对 29 处接缝和 18 个墙板批次逐项检查。本轮目标范围内同向重叠从 1,021 对降至 0，三校整体仍有待核查的候选。

使用 [zfacade](tools/validation/zfacade.gd) 采集修复前后相同机位。分别设 ZTAG 为 facade_before 和 facade_final，并以 `-- --qa --suite=zfacade` 运行。另设 ZPORCH=1 和 ZTAG=porch 可补拍月之森外侧。运行 `python -B tools/z17/facade_visual.py` 生成对照视频及热力图。月之森 07 号机位穿入构件，保留画面并从统计中排除。导出双平台后可用 [包检查脚本](tools/z17/check_pack.py) 校验资源目录。

### 花咲川窗台专项复测

[窗台裁切](tools/z17/window_caps.py)覆盖 24 组墙体上的 278 组固定窗，包含一楼中庭的宽窄两种开口和转向侧翼。根据每扇窗台的上表面轮廓裁去被覆盖的墙顶，保留窗框、玻璃和活动窗扇。重建派生包后，[专项检查](tools/z17/verify_caps.py)会对实际加载的网格检查同向重叠。只更新脚本不会改变旧的派生包。

在已有完整 0.1.7 本地数据的工程中，用 Godot 4.7.2 的图形窗口运行 `--resolution 1600x900 -- --qa --suite=zsills`。修复前后分别设置环境变量 `ZTAG=sill_before` 和 `ZTAG=sill_after`。之后执行 `python -B tools/z17/sill_frames.py`，生成六组机位的 TAA 开关对照、视频和中庭窗台亮度变化记录。

## 0.1.6 场景管理与性能

按 Del 打开「概览」，可查看最近 240 帧的帧时曲线、阴影绘制调用与资源页地图。「场景分析」可显示青色遮挡面或强制 LOD0，便于对照门窗开口和远景细节。

- [资源构建](tools/perf016/pack.py)保留近景网格与已有 LOD，为适合的网格补充简化索引。兼容的植被材质共用参数表，固定不透明构件按空间分组合并阴影代理。
- [流式加载](scripts/world/detail_stream.gd)根据相机位置、视线、速度和传送目标预取装饰页。主体结构、碰撞、门窗与电梯常驻。主线程按 1.35 毫秒软预算分帧创建节点。
- [三校基准](tools/validation/perf016.gd)每校包含九段，覆盖教学楼、教室、通道、植被、飞行、临窗雨景、夜雨和第三人称。Windows、RTX 5080 Laptop、Vulkan Forward+、1280 × 720、High，每轮 5,280 帧。冷缓存平均从 103.27 提高至 119.49 FPS，1% Low 从 56.37 提高至 74.50 FPS，P99 帧时从 16.38 降至 12.12 毫秒。只统计预热后的机位和飞行段，未计入加载、截图和切换。
- **仍在测试。** 花咲川雨天回校门后立即跳到午夜曾出现无响应和 Vulkan 设备丢失。新版复测在两个操作间额外观察 24 帧，原时序尚未通过。冷测最长帧增至 32.56 毫秒，十轮切校后同校显存较第一轮增加约 784 MiB。Linux 只验证了无窗口运行。

### 重建分区并运行基准

需先备好各校 0.1.5 的 campus.bw、网格资源包、.work 下对应的 resources.json 和 banks/*.bwm，以及下文列出的本机测试角色。使用 Godot 4.7.2、Python 3.11 以上、NumPy、Pillow 和 psutil。Windows 下将 GODOT_EXE 指向 Godot 可执行文件，MESHOPT_DLL 可指定 Blender 5.2 自带的 meshoptimizer.dll。以下 PowerShell 命令从项目根目录执行。

```powershell
New-Item -ItemType Directory -Force reports/perf016 | Out-Null
$schools = 'hanasakigawa','haneoka','tsukinomori'
& $env:GODOT_EXE --headless --path . --script tools/perf016/levels.gd -- @schools
python -X utf8 tools/perf016/pack.py
& $env:GODOT_EXE --headless --path . --script tools/perf016/compile.gd -- @schools
$id = Get-Date -Format 'yyyyMMdd_HHmmss'
python -X utf8 tools/perf016/run.py "cold_$id" --cache "test_$id"
python -X utf8 tools/perf016/run.py "hot_$id" --cache "test_$id"
```

前两次引擎调用只处理资源。后两次由脚本启动 Vulkan 图形窗口，复用同一个 Godot 缓存目录。按标签读取 reports/perf016 下的 data.json 与 memory.json，可用 [summary.py](tools/perf016/summary.py) 中的 summarize(tag) 统计单轮数据。[对照页面生成器](tools/perf016/viewer.py)还需要两版的本地原帧和历史基准记录。可选的 [RenderDoc 抓帧扩展](tools/perf016/capture.c)需自行准备 Godot 与 RenderDoc 的头文件及本地扩展配置，不随游戏打包。

## 0.1.5 自定义角色与动作匹配

默认以第一人称启动，游戏不附带 VRM。按 **V** 选择本机的 VRM 0.x 或 1.0 文件。导入后按 V 切换视角，Q 换肩，滚轮调距。按 Del 打开「角色」预览、旋转、缩放、更换或卸载模型。在「动作匹配」中可调节姿态和轨迹权重、步幅、惯性及脚部 IK，也可查看候选帧、骨骼、支撑脚与预测轨迹。

Windows 使用游戏内文件选择器，首次默认打开下载目录。导入时后台读取并校验文件，主线程创建纹理、材质和场景。较大的文件可能让画面短暂停顿。

- [运行时导入](scripts/vrm/vrm.gd)读取自包含文件，校正人形骨架和静止姿态，适配 MToon、表情、注视与弹簧骨骼。支持内嵌 PNG 或 JPEG，单文件上限 256 MiB。记忆的路径只保存在本机设置中，卸载时清除。
- [姿态检索](scripts/avatar/matcher.gd)结合关节位置和速度、脚部接触与未来 0.2、0.4、0.6、1.0 秒的轨迹，在离线聚类索引中筛选候选并按 69 维特征评分。[重定向与 IK](scripts/avatar/rig.gd)处理惯性过渡、步幅与地面支撑，位移由 CharacterBody3D 决定。站立、起停衔接、蹲跳与伸手包含程序化动作。
- [镜头与角色控制](scripts/avatar/director.gd)处理跟随、避障与近身淡出。第三人称测试覆盖两种体型、花咲川和月之森的楼梯，以及羽丘的电梯。快速转向或上楼偶有滑步，衣物与交互手部仍可能穿插。Linux 仅完成无窗口检查。

### 在本机生成动作库

需要 Git LFS、Python 3.11 以上、NumPy 和 SciPy。以下命令从项目根目录运行。首次获取会克隆 [Bandai Namco Research Motiondataset](https://github.com/BandaiNamcoResearchInc/Bandai-Namco-Research-Motiondataset)，从历史版本读取两份 data.zip，再核对当前数据、JSON 标注及 cfg 标签。动捕和生成的动作库均不随源码仓库分发。使用时须保留[署名与修改说明](tools/motion015/ATTRIBUTION.txt)，遵守 [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/) 的非商业限制。

```sh
mkdir -p reports/motion015 assets/motion
python -X utf8 tools/motion015/fetch.py
python -X utf8 tools/motion015/bake.py --out .work/motion015/bake
for file in db.mm catalog.json ATTRIBUTION.txt LICENSE.txt
do
    cp ".work/motion015/bake/$file" assets/motion/
done
python -X utf8 tools/motion015/index_search.py
python -X utf8 tools/motion015/verify.py --db assets/motion --inventory .work/motion015/bake/inventory.json --report reports/motion015/review.json
python -X utf8 tools/motion015/audit_search.py --engine godot
```

可在 `.work/motion015/bake/index.html` 浏览 3,077 段动作。当前筛入 141 段 feminine 移动动作，共 23,078 帧。最后一条命令用 Godot 4.7.2 和穷举结果对照，可将 `godot` 换成可执行文件路径。生成动作库后仍需准备下文所列的校园资源。

[三校路线](tools/validation/tour015.gd)和[足部蒙皮复测](tools/validation/soles015.gd)另需在 `.work/motion015/cc/` 放入 [VRoid Studio 的 CC0 样本](https://vroid.pixiv.help/hc/en-us/articles/4402614652569) `HairSample_Female.vrm`、`HairSample_Male.vrm` 及女性样本的 1.0 转换件 `HairSample_Female_1.vrm`。这些名称仅用于测试。完整录像和前后对比工具还依赖本地采集帧与基线记录。

## 0.1.4 渲染与摄影

按 Del 进入「渲染」「光照」或「摄影」。可选 Low、Medium、High、Ultra 和 Cinematic 五档，也可单独调节效果。漫游默认保持清晰，开启自由相机后可以设置焦距、光圈、手动或自动对焦、曝光补偿并拍摄双倍分辨率截图。

- [动态天光](scripts/rendering/sky_atlas.gd)使用不含太阳圆盘的 HDR 天空图集，联动东京历法与天气。[光照控制](scripts/rendering/atmosphere.gd)组合室内间接光、级联阴影、体积雾、屏幕空间反射和局部探针，Cinematic 增加 SDFGI。
- [微表面着色](shaders/finish.gdshaderinc)保留三校原有的底色和阴影分层，补充材质细节法线、粗糙度和清漆。[玻璃](shaders/glazing.gdshader)结合视角、雨滴和厚度估算透射与折射。
- 两个 CompositorEffect 分别负责[测光与接触阴影](scripts/rendering/incident.gd)和[速度缓冲运动模糊、色调与镜头效果](scripts/rendering/neutral_grade.gd)。[摄影机](scripts/player/photography.gd)使用中心深度平滑跟焦。
- 在 0.1.3 资源基础上，准备好三校 Blender 材质及节点导出、贴图和材质库，依次运行 `python tools/render014/finish.py` 与 `python tools/rendering/bake_sky.py`，生成 `assets/finish014.bw`、`assets/finish_profiles.bw` 和 `assets/airlight.bw`。生成工具需要 NumPy 和 SciPy。
- 备齐本地资源后，可用 Godot 4.7.2 在项目根目录运行 `godot --path . --resolution 1280x720 --fixed-fps 60 -- --qa --suite=render014` 采集三校天气与运动连续帧。性能测试使用 `godot --path . --resolution 1280x720 --disable-vsync -- --qa --suite=render014 --benchmark`。运行[同机位对照工具](tools/rendering/gallery.py)还需本地 Blender 参考图、摄像机记录及两个版本的实拍图。
- 目前仅在 Windows 的 RTX 5080 Laptop 上做过图形实测。连续切换校园时显存总量有增长，启用反射探针后退出可能出现纹理 RID 未释放警告。Linux 仅通过无窗口运行检查。

## 0.1.3 天气与昼夜

按 Del 打开「时间」和「天气」。默认晴天正午，时间推进与自动天气可独立开启。时间倍率设为 3600 时，每秒经过一小时。可选择 13 种天气和四档环境质量。雷阵雨有闪光，可在天气页关闭雷电。

- [东京历法](scripts/rendering/ephemeris.gd)按日期和日本标准时间估算日出日落、太阳方向及月相。[WeatherManager](scripts/rendering/campus_weather.gd)控制风、云、降水、退水和雷声延迟。
- [天空着色器](shaders/campus_sky.gdshader)在高和极高档使用半分辨率体积采样，低和中档使用多层程序化云。[地表](shaders/roof.gdshaderinc)和[玻璃](shaders/glazing.gdshader)结合各校遮雨高度图与室外立面标记模拟湿润、涟漪和雨痕。
- 先准备三校的 `assets/schools/<校区>/rain.bw`、`reports/raw/<校区>/members.json` 和 `assets/audio/field/` 目录，再运行 `python tools/weather/bake.py` 生成云噪声、局部积水与屋檐数据和雷声。
- [逻辑检查](tools/validation/weather_logic.gd)覆盖历法、预设和退水。备齐本地资源后可用[图形测试场景](tools/validation/weather.tscn)检查三校晴雨与昼夜，输出目录为 `reports/weather/`。[性能和遮雨测试](tools/validation/weather_bench.gd)及[显存记录](tools/validation/weather_memory.gd)均需要图形设备。
- 连续切校时显存总量曾上升，长期稳定性仍需复查。室外玻璃、局部排水和屏幕空间反射为近似效果，Linux 仅做过无窗口运行检查。

## 0.1.2 校园音频

在 Esc 设置或 Del 调试面板打开「音频」，可分别调节总音量、音乐、环境、天气、脚步、交互和界面音量。支持随机、顺序、单曲循环、指定曲目及关闭音乐。切换校园时音乐继续播放。

- [音乐播放](scripts/audio/score.gd)使用采样帧循环点和五秒等功率交叉淡化。[混音](scripts/audio/mixer.gd)负责总线、动作音效和限幅。
- [地面识别](scripts/audio/surface.gd)把实际落脚位置和网格材质对应起来。[环境声](scripts/audio/field.gd)结合空间、窗扇开度、天气、季节和昼夜调整声源、低通与混响。
- [音乐处理](contrib/music/build.py)、[拟音生成](contrib/foley/generate.py)和[环境声处理](tools/audio/field.py)需使用本地素材。工具依赖 Python、NumPy、SciPy、SoundFile、Pillow 和 FFmpeg。四曲分析参数与标题对应，替换曲目时需同步调整分析参数及界面曲名。
- 生成音频前创建 `assets/audio/field/` 和 `reports/audio/`，将有权使用的音频放入 `music/` 和 `.work/audio/`。环境声文件名按 [field.json](tools/audio/field.json) 配置。依次运行上述三个脚本和 [install.py](tools/audio/install.py)，再在校园资源准备好后用 Godot 执行 [bake.gd](tools/audio/bake.gd)。
- [实机录音场景](tools/validation/audio_trip.tscn)覆盖三校切换、门窗、楼梯、电梯和音乐接缝。可用 [game_seams.py](contrib/music/game_seams.py) 独立复核录音。完整测试依赖本地校园资源和测试数据。

## 0.1.1 移动与镜头

[移动控制器](scripts/player/walker.gd) 处理加减速、转向、蹲起和台阶碰撞。[镜头脚本](scripts/player/view_motion.gd) 根据实际位移生成步态、惯性、落地回弹和动态视野。按 Del 打开「移动与镜头」，可选择舒适、自然、沉浸或完全静态预设。默认使用自然模式。

[移动测试](tools/validation/movement.gd) 包含三校 30、60、120 和 144 FPS 对照及连续帧采集。[轨迹复核](tools/validation/check_motion.py) 与[回放生成](tools/validation/motion_replay.py) 使用本地实测数据。校园路线、原始测试记录与录像需另行准备。

## 运行条件

本仓库无法单独构建或运行完整游戏。模型、贴图、字体、图标、图纸、校园数据、音乐、音效、实机录音及生成的资源包均未随源码发布。使用自备资源时，请检查 [路径配置](tools/sources.py) 中的 GODOT_EXE、BLENDER_EXE 和 BANDORI_* 环境变量，并按工程引用准备 assets/ 和 resources/。

## 许可

本仓库中的代码（含着色器、工具和模板）及配套配置和译文按 [GNU Affero General Public License v3.0](LICENSE) 发布，SPDX 标识为 AGPL-3.0-only。此许可不涵盖未随仓库发布的美术素材，也不授予相关商标或第三方作品的使用权。
