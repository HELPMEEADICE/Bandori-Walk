# 漫步邦多利 · Bandori Walk

0.1.1 测试版的源码快照。项目使用 Godot 4.7.2 Forward+ 实现三座校园的第一人称漫游。

## 阅读源码

从 [主场景](scenes/main/main.tscn) 和 [入口脚本](scripts/core/main.gd) 开始。运行逻辑位于 scripts/，着色器位于 shaders/，界面译文位于 localization/。tools/ 包含 Blender 5.2.2 数据提取、资源转换、打包和验证脚本。

## 0.1.1 移动与镜头

[移动控制器](scripts/player/walker.gd) 处理加减速、转向、蹲起和台阶碰撞。[镜头脚本](scripts/player/view_motion.gd) 根据实际位移生成步态、惯性、落地回弹和动态视野。按 Del 打开「移动与镜头」，可选择舒适、自然、沉浸或完全静态预设。默认使用自然模式。

[移动测试](tools/validation/movement.gd) 包含三校 30、60、120 和 144 FPS 对照及连续帧采集。[轨迹复核](tools/validation/check_motion.py) 与[回放生成](tools/validation/motion_replay.py) 使用本地实测数据。校园路线、原始测试记录与录像需另行准备。

## 运行条件

本仓库无法单独构建或运行完整游戏。模型、贴图、字体、图标、图纸、校园数据及生成的资源包均未随源码发布。使用自备资源时，请检查 [路径配置](tools/sources.py) 中的 GODOT_EXE、BLENDER_EXE 和 BANDORI_* 环境变量，并按工程引用准备 assets/ 和 resources/。

## 许可

本仓库中的代码（含着色器、工具和模板）及配套配置和译文按 [GNU Affero General Public License v3.0](LICENSE) 发布，SPDX 标识为 AGPL-3.0-only。此许可不涵盖未随仓库发布的美术素材，也不授予相关商标或第三方作品的使用权。
