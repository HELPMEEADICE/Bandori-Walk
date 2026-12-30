# 漫步邦多利 · Bandori Walk

0.1.0 测试版的源码快照。项目使用 Godot 4.7.2 Forward+ 实现三座校园的第一人称漫游。

## 阅读源码

从 [主场景](scenes/main/main.tscn) 和 [入口脚本](scripts/core/main.gd) 开始。运行逻辑位于 scripts/，着色器位于 shaders/，界面译文位于 localization/。tools/ 包含 Blender 5.2.2 数据提取、资源转换、打包和验证脚本。

## 运行条件

本仓库无法单独构建或运行完整游戏。模型、贴图、字体、图标、图纸、校园数据及生成的资源包均未随源码发布。使用自备资源时，请检查 [路径配置](tools/sources.py) 中的 GODOT_EXE、BLENDER_EXE 和 BANDORI_* 环境变量，并按工程引用准备 assets/ 和 resources/。

## 许可

本仓库中的代码（含着色器、工具和模板）及配套配置和译文按 [GNU Affero General Public License v3.0](LICENSE) 发布，SPDX 标识为 AGPL-3.0-only。此许可不涵盖未随仓库发布的美术素材，也不授予相关商标或第三方作品的使用权。
