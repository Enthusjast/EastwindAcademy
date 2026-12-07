# 校园 3D 重建成果集

本目录是从校园像素地图项目中整理出的**重建数据、模型资产与 Web 查看器**，原样收录。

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

## 直接查看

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
