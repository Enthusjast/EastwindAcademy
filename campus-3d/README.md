# 校园 3D · 方块像素校园

在 Godot 4.7.2 中导入本目录的 `project.godot`。首次打开需要导入模型，完成后按 F5，选择「本地存档」进入校园。这个项目与仓库根目录下的 `godot/` 客户端独立运行，存档目录为 `EastwindAcademy/Campus3D`。本地漫游无需启动服务器。联机账号和语音服务依赖原型后端，未随本目录分发。

![六校区实机画面](tools/qa/six_campuses_third_person.png)

| 操作 | 键位 |
| --- | --- |
| 全图与步行切换 | M |
| 行走、奔跑、互动 | WASD 或方向键、Shift、E |
| 俯视与第三人称切换 | C |
| 第三人称环顾、缩放、回正 | 按住右键拖动或 J / L、滚轮、R |

在导览中搜索「樱花」或「梧桐」可查看步行路线。西区和中区通过肥西路连接，东区和中区通过隧道连接，其他校区可从校车站前往。

## 模型与画面

六校区沿用 218 个建筑实例和 1,783 株树的场景坐标。人物身高为游戏内 1.70 米。建筑以官方示意图为参考，未做现场测绘。角色、树木和校园构件的可编辑文件位于 `art/blender/voxel_campus/` 和 `art/blender/campus_spring/`。Godot 使用导出的 GLB，运行游戏无需安装 Blender。

[登录页](tools/qa/voxel_title.png) · [人物动作](tools/qa/native_student_pose_plate.png) · [走跑和转向](tools/qa/cherry_walk_run_turn.gif) · [樱花大道](tools/qa/east_yuquan_cherry_walk.png) · [梧桐道](tools/qa/east_tianshi_plane_walk.png)

## 验证

在本目录下执行。示例假定可以通过 `godot` 和 `blender` 调用对应程序。带 `--capture` 的命令需要图形环境，会在 `tools/qa/` 更新实机截图。

```sh
godot --headless --editor --import
godot --fixed-fps 60 res://tools/test_voxel_title.tscn
godot --fixed-fps 60 res://tools/test_blender_campuses.tscn
godot --fixed-fps 60 res://tools/test_blender_playable.tscn
godot --fixed-fps 60 res://tools/test_native_student.tscn -- --capture
godot --fixed-fps 60 res://tools/test_tree_avenues.tscn -- --capture
godot --fixed-fps 60 res://tools/test_six_campus_views.tscn -- --capture
blender --background --factory-startup --python-exit-code 1 --python tools/blender/check_package.py
```

模型脚本 `tools/blender/build_voxel_campus.py` 和 `tools/blender/build_spring_details.py` 可在 Blender 4.5.14 中重建人物、植被和附加构件。脚本会校验上次生成的源文件，遇到手工修改会中止，以保护编辑成果。

## 目录

| 路径 | 内容 |
|---|---|
| `data/reconstruction/` | 六校区逐栋描摹数据（`individual_rebuild/*.json`）、独立建模提案、校园清单与布局 |
| `data/blender_models/` | Blender 批次导出的场景描述（包围盒、出生点、逐栋层高） |
| `data/art_direction/` | 像素美术方向配置 |
| `assets/blender_campus/` | 各批次 GLB 模型库（单体与群组） |
| `art/blender/east_20261104/` | 东校区 Blender 源文件（`east_campus.blend`） |
| `art/web3d/` | **可拆解 3D 建筑查看器**（单文件 HTML，内联 three.js） |
| `tools/blender/` | Blender 建模脚本与像素化后处理 |
| `tools/web3d/` | 查看器模板 |
| `tools/*.py` | 描摹、审计、生成器脚本 |

## 早期建筑查看器

双击 `art/web3d/buildings_3d.html` 即可（离线可用，无需服务器）。覆盖六校区 **162 栋 / 286 个体块**，支持：

- 拆解滑块 0–100%：墙体按层抬升、窗户沿法线弹出、屋顶按各翼层数抬升
- 7 类构件单独显隐（基座 / 墙体 / 窗户 / 门 / 线脚 / 屋顶 / 屋顶设备）
- 悬停高亮构件、拖拽旋转、滚轮缩放、Shift 平移
- 像素模式（0.62 倍分辨率 + 最近邻放大）

## 重新生成

```sh
# Web 查看器（需要 three@0.128 的 build/three.min.js）
python tools/build_building_viewer.py

# Blender 批次（Blender 4.5）
blender.exe --background --factory-startup --python tools/blender/build_east_campus.py
python tools/blender/pixelize.py <in.png> <out.png>
```

## 数据口径

- 足迹来自官方参考图（斜视 3D 渲染）的**可见屋顶外轮廓描摹**，不是测绘数据；楼高按 `层数 × 3.4 m` 推算。
- 单位：`individual_rebuild` 的 footprint × 0.62 即米；面积直接为 m²。
- 地形与建筑均为教学演示用途的简化重建，不代表学校官方数据。
