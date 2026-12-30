# 漫步邦多利 · Bandori Walk

0.1.4 测试版的源码快照。项目使用 Godot 4.7.2 Forward+ 实现三座校园的第一人称漫游。

## 阅读源码

从 [主场景](scenes/main/main.tscn) 和 [入口脚本](scripts/core/main.gd) 开始。运行逻辑位于 scripts/，着色器位于 shaders/，界面译文位于 localization/。tools/ 包含 Blender 5.2.2 数据提取、资源转换、打包和验证脚本。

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
