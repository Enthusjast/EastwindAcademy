# 构建与部署

## 本地开发与模型配置

要求 Node.js 24、pnpm 12.3.4。`pnpm install --frozen-lockfile`，复制 `server/.env.example` 为 `server/.env`，执行 `pnpm migrate`、`pnpm dev`。默认监听 `127.0.0.1:8787`；Godot 4.7 打开 `godot/project.godot`。玩家发布包已包含引擎，不需要 Node 或 Godot。

ASR_URL 是接收 multipart `model`、`file` 的完整转写端点，LLM_URL 是接收 `messages` 和 JSON 输出配置的完整文本生成端点，不是仅有域名的服务根路径。URL 与 KEY 必须成对配置，ASR_MODEL / LLM_MODEL 按实际账号填写；缺项、非法端口或远程非HTTPS URL会在启动时拒绝。当前适配器面向这两类常见协议，提供商若有不同参数，应修改适配器并保留录制样本做回放。尚未发生真实模型调用，不保证任意服务无需适配即可使用。

服务地址采用HTTPS；开发用HTTP只接受完整字面主机`localhost`、`127.0.0.1`或`[::1]`，相似域名和数字IP缩写不在例外中。地址不能包含用户信息或片段；客户端和素材CLI填写服务根地址，不得带查询参数；ASR_URL/LLM_URL为完整端点，可保留提供商要求的查询参数。非法配置在启动或请求前拒绝，错误信息不回显地址与密钥。

`/healthz` 的 providers 布尔值表示本地适配器已配置，可发起请求；不证明上游网络、额度或模型内容正确。实际语音验收由项目方后续配置并执行。请不要将生产密钥或课堂录音提交 Git。

## 发布服务端

```sh
pnpm verify
pnpm build
pnpm start
```

仓库内 `pnpm start` 从 server 目录运行 `dist/server.js`，不运行TypeScript源码。部署保留工作区中的 shared/dist、content、server/dist、node_modules 链接及包清单；不要只拷贝一个 server.js。先安装锁定依赖再构建，停服务后运行迁移再切换版本。所有写连接只在一个API进程中使用，不以多实例扩展SQLite。

生产设置 NODE_ENV=production、独立的 ADMIN_TOKEN（至少32字符）、绝对 DATA_DIR。数据目录应位于服务账号可写区域；安装目录只读。`HOST=127.0.0.1` 配合 Caddy / Nginx 的 HTTPS 反向代理。仓库的 Caddyfile 需填写真实域名并由管理员启用，尚未对公网部署。

Linux 可将 `deploy/eastwind.service` 安装到 systemd，修改 Node 和部署路径，创建专用 eastwind 用户及 `/var/lib/eastwind`。Windows 可按 `deploy/windows-service.ps1` 用现有 NSSM 注册服务，设置专用账号，再手动启动。未实际注册用户机器的常驻服务。

## 备份、恢复与清理

`pnpm backup /绝对路径/snapshot.sqlite` 以只读连接读取在线源库，用 VACUUM INTO 生成一致快照，并检查副本完整性和迁移版本；拒绝覆盖已有快照。Linux 提供每日 `eastwind-backup.service` / `.timer`，需管理员按实际路径安装后启用。Windows 任务计划可每天运行 `node --env-file=配置 dist/db/backup.js 唯一快照路径`。备份目录与源库分开保存，保留周期由运维方配置，脚本不会擅自删除旧备份。

源码工作区的根备份命令在 `server` 目录运行并加载该目录的 `.env`，与 `pnpm dev` / `pnpm start` 保持一致；相对 `DATA_DIR` / `DATABASE_PATH` 也按同一工作目录解释。服务端运行ZIP中的备份命令同样从 `server` 目录加载 `.env`，运行其dist版本。请为输出快照使用绝对路径。

当前迁移版本为3。003在导入新题库前，为已领每日试卷和历史错题保存数据库中的最后已知版本，并保留原成绩及奖励标志。升级前先保留一致性快照；回退到不支持此表结构的旧程序时，也应恢复对应的数据库备份。

恢复时先停止 API，保留原数据库及 WAL/SHM，复制已校验快照为新的 DATABASE_PATH，在独立目录执行迁移并启动，检查 `/healthz` 与账号角色/余额后切换。不要在服务写入过程中覆盖源文件。音频与派生文件单独备份；数据库快照不包含它们。音频默认7天清理，纪要直到用户删除。Linux与实际Windows的真实文件快照恢复已测试，目标部署机仍需复做。

`pnpm build` 后可执行 `pnpm check:backup`，复验发布程序的在线备份与恢复；`pnpm verify` 已包含此门禁。它只在新建临时目录中启动 `server/dist/server.js`，通过真实HTTP创建合成账号、学习与实验成绩、招募、战斗和纪要，保持源库WAL打开时运行实际 `dist/db/backup.js`，比较24张表，再从独立副本启动服务并重新登录、重放原操作和检查隐私隔离。已有快照不得覆盖，不存在的源库不得创建。命令显式覆盖数据目录及模型配置，不读取或恢复现有用户数据库；不调用真实模型，也不代表目标部署机已完成现场演练。

完整源码工作区中也可运行 `node tools/check-backup.ts /绝对路径/解压后的服务端运行包`。先在运行包目录执行 `pnpm install --prod --frozen-lockfile`；验证器仍从源码运行，实际服务、备份命令和SQLite依赖均使用指定运行包。Linux与实际Windows的源码工作区已通过发布版恢复门禁，另在Linux验证了独立运行ZIP；证据见 `validation/backup-restore-regression.txt`。

音频到期后由后台任务每小时扫描清理原始文件与转码分段，保留纪要。文件被占用或不可删除时保留数据库引用并在下一轮重试，警告事件为`AUDIO_CLEANUP_FAILED`；日志只包含事件和错误码，不写原文件名或错误正文。应由运维方处理对应目录权限或占用。仍在执行的任务完成退出后才清理；超过7天的录音不能再次开始转写，须重新上传。正常SIGINT/SIGTERM停服等待正在进行的清理和任务结束后再关闭数据库。

## Windows 玩家包

锁定 Godot 4.7 与匹配的Windows导出模板。可以用 Godot 管理器安装模板；`tools/scripts/fetch-templates.py` 也可从官方归档按HTTP Range提取Windows模板，验证ZIP CRC并输出各模板SHA256。它没有对整个1.2GB归档进行完整散列验证。

安装开源 NSIS 后执行：

```powershell
./deploy/build-windows.ps1 -Godot 'C:\tools\Godot.exe' -Makensis 'C:\tools\makensis.exe' -AudioTools 'C:\tools\eastwind-audio-tools'
```

本机音频工具的源码构建、校验与目录说明见 [AUDIO_IMPORT.md](AUDIO_IMPORT.md)。构建前必须准备包含程序、对应源码和许可的完整audio-tools目录；Windows玩家包与安装器均随附该目录。

产出 `artifacts/windows/EastwindAcademy.exe`、ZIP与安装EXE。完成验证并提交后可执行 `python3 tools/package-release.py` 统一生成源码ZIP、服务端运行ZIP、玩家ZIP、SHA256SUMS与构建元数据；sourceDirty应为false。服务端运行ZIP解压后执行 `pnpm install --prod --frozen-lockfile`，配置server/.env，再执行 `pnpm migrate`、`pnpm start`；该ZIP的命令已改为运行dist，不需要TypeScript编译。开发、测试和素材CLI使用完整源码ZIP。玩家包排除 dev、tests、smoke 与资产CLI，运行时只把校验过的图片/音频当数据加载。默认连接本地后端；公开服务部署后应在设置里配置实际HTTPS地址。目前没有公共演示服务。

安装器按当前用户安装、创建开始菜单与卸载入口，升级保留用户目录；卸载默认保留设置、缓存和录音，互动卸载时可选择删除它们。服务器存档不受卸载影响。安装包未签名，不要求关闭系统防护。EXE生成、自动启动与真实Windows人工安装/显示缩放/长期性能验收分开记录。

## 客户端本地数据升级

新版响应缓存、已学题缓存、战斗续做与待确认操作，以规范化服务地址加账号ID的SHA-256作为目录边界；令牌只用于内存中的请求校验，同服务重新登录仍能恢复原UUID。不同服务即使账号ID相同，也不会共享私有缓存或补发操作。公共素材仍按资源版本与文件哈希缓存。

旧版 `pending.json`、按账号命名的请求文件与复习缓存缺少服务归属，因此原样保留，普通读取不会猜测或迁移。客户端数据目录中的 `storage-migration-v2.txt` 说明了新位置。旧待确认请求须先在原服务按UUID核对招募历史或操作结果；核对完成后，备份旧文件并移出客户端数据目录，才开始新的同类操作。云端已提交结果不会因此改变。主动删除纪要时，同时清理新版缓存和该账号旧格式中对应的本地纪要副本。

正式Windows沙盒验收脚本及已确认的宿主启动失败见 [tools/windows-sandbox/README.md](../tools/windows-sandbox/README.md)。来宾测试未执行，仍需可用的独立验收环境。

## 自动检查

`pnpm verify` 覆盖类型、契约同步、Vitest、发布构建、独立dist健康检查与真实在线快照恢复。`pnpm test:native` 用独立临时数据目录启动真实HTTP服务和持久队列，运行Godot地图/瓦片/事件/卡池配置/录音/离线复习/网络恢复/会话交错/双服务隔离/全流程/主场景/窗口关闭检查；需 GODOT_BIN（或仓库.local下的开发引擎；此处需要支持--script的编辑器二进制）。图形截图可用 `xvfb-run -a env GODOT_RENDER_TESTS=1 pnpm test:native`，这是软件渲染检查，不是Windows性能报告。

Windows图形宿主还可运行 `tools/windows-performance/verify.ps1`，在独立数据目录驱动实际导出EXE，完成10分钟移动帧率及30分钟自动交互、最小化恢复和保存退出。参数及测量边界见同目录README；`-Smoke`只验证短流程，不能当作长测。当前本机结果及原始数据见 `validation/windows-endurance.txt`，正式资源及人工设备门禁仍保留。

`.github/workflows/verify.yml` 提供Linux/Windows后端与Linux原生流程CI；工作流尚未在远程执行，不将其配置存在当作运行成功。

若工作区存在其他未提交改动，不为打包而覆盖或顺带提交它们。可在已验证提交的隔离工作树中放置对应的dist和Windows导出产物，再运行打包脚本，使源码ZIP与gitCommit一致；工作树本身应保持干净。
