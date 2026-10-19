# EastwindAcademy · 东风学园

中国科大校园主题的原生二维像素冒险游戏。Godot 4.7 客户端，Node.js 24 / Fastify 5 服务端，SQLite 服务端存档。校园为虚构简化示意，不是导航地图，也不代表学校官方产品。游戏成绩不代表学校课程成绩。

需求以 [PLAN.md](PLAN.md) 为准。Windows 优先；安卓须在 Windows 验收后启动。

## 开发运行

安装 Node.js 24、pnpm 12.3.4、Godot 4.7，以及 ffmpeg / ffprobe（音频上传与相关测试需要）。

```sh
pnpm install --frozen-lockfile
pnpm codegen
pnpm migrate
pnpm dev
```

在 Godot 4.7 打开 `godot/project.godot` 并运行，创建账号后进入校园。默认服务地址 `http://127.0.0.1:8787`；设置中可改为已部署的 HTTPS 地址。WASD / 方向键移动，E 或点击地点交互，Esc 返回。

音频导入会在本机校验并准备WAV试听，点击上传后才发送；Windows构建需同时准备[本机音频工具](docs/AUDIO_IMPORT.md)。

可先使用明确标注的示例课程。模型密钥随后填写 `server/.env`（复制 `server/.env.example`）；ASR 和文本模型分别配置，未配置时显示原因，允许手工转写与规则摘录。实际模型调用及录音人工验收按项目方要求暂缓，测试适配器不代表真实模型验收。

```sh
pnpm verify            # 严格类型、契约同步、单元/接口/契约测试、发布构建
pnpm build
pnpm start             # 运行 server/dist/server.js
pnpm backup /absolute/path/backup.sqlite
pnpm check:backup      # 用合成账号验证发布程序的在线备份与独立恢复
```

## 工程目录

- `shared/`：Zod v4 契约、OpenAPI 3.1；`pnpm codegen` 同步 `godot/gen/`。
- `server/`：账号、持久队列、学习、战斗、招募、事件、资源管理；只有 API 进程写库。
- `godot/`：原生客户端、程序绘制的临时像素素材、仅开发使用的素材预览与端到端测试。
- `content/`：稳定角色/课程/地图编号、技能与示例题库。
- `tools/asset-cli/`：真实解码、帧表校验、预览确认、版本发布与回退。
- `deploy/`、`docs/`：构建、部署、验收说明。

凭据仅在内存保存，退出后重新登录。服务器数据默认写入当前用户数据目录；关键资源结算使用事务与唯一操作编号。音频保留7天，可主动删除；私有转写不会作为指令或工具参数执行。

正式校歌、角色动作/海报、校园布局确认、纯净 Windows 安装与长期性能验收仍需分别完成；临时资源不计正式美术验收。详细证据与未验证项见 [测试报告](docs/TEST_REPORT.md) 和 [验收表](docs/ACCEPTANCE.md)。

[部署与打包](docs/DEPLOYMENT.md) · [资源入库](docs/ASSETS.md)。开发版产物位于 artifacts/；默认使用本地后端，尚未部署公共服务。
