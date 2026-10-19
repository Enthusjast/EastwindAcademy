# Windows 本机帧率与稳定性检查

此脚本运行指定的正式导出 EXE，不加载编辑器或替换内嵌脚本。默认完成 600 秒左右往返移动，再循环打开课程、课堂纪要、角色与编队、探索日志和设置，使同一进程的连续交互达到至少 1800 秒。最后检查最小化后恢复与正常保存退出。

需要 Windows 交互桌面、Windows PowerShell 5.1、已经构建的服务端运行目录及其生产依赖、Node 24，以及当前导出的 Windows EXE。先按部署文档完成构建；脚本不会安装软件、注册服务或更改系统显示设置。

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/windows-performance/verify.ps1 `
  -Player C:\build\EastwindAcademy.exe `
  -ServerRoot C:\build\server-runtime `
  -Node C:\toolchain\node.exe `
  -OutputDirectory C:\validation\performance-new
```

脚本使用带 BOM 的 UTF-8 保存，以便 Windows PowerShell 5.1 正确读取中文控件名；编辑或复制时应保留编码标记。

输出目录必须不存在。首次运行可加 `-Smoke`，用 12 秒移动和 45 秒交互确认自动化、图形环境和实时帧率采集可用；该结果会标明 `smoke: true`，不得计为 10 分钟或 30 分钟验收。

脚本创建独立临时目录，启动实际 `server/dist/server.js`，显式使用新的数据库、仅限回环的监听地址和空模型配置；不加载 `.env`。用户名密码只用于该临时合成账号。玩家通过 Windows UI Automation 填写登录控件并创建账号，定向键盘消息只发送给本次游戏窗口。另一个只读 SQLite 连接核对这个账号保存的位置，拒绝把未发生位移的按键发送当作移动成功。

每次测试先复制所选 EXE 并核对 SHA-256。复制目录的 `override.cfg` 仅启用 `application/run/flush_stdout_on_print`，便于在移动开始和结束时读取引擎 `--print-fps` 输出；内嵌资源和游戏设置保持所选构建的内容。客户端音量和背景音乐仅在新建用户配置中静音。UI Automation 显式启用，这些测量条件会随结果记录。

`machine.json` 记录操作系统、CPU、内存、显卡驱动、实际客户端像素和窗口 DPI。`movement-fps.json` 保存移动期间的引擎每秒帧率样本，`movement-samples.json` 保存只读观察到的位置与存档修订号，`events.jsonl` 记录单调时钟、进程心跳和面板操作。每个阶段均按真实时间执行，不使用固定 delta 或加速时间。移动阶段要求平均至少 50 FPS，帧率样本覆盖所测时段，且至少 75% 的相邻位置样本有实际位移。

`result.json` 是本次结果；只有 `status: PASS`、`smoke: false` 且时长符合要求才构成长时间运行证据。失败仍保留日志和失败结果。所有分支只终止脚本自己启动的进程，清理自己的临时数据库、复制的 EXE 与用户目录，保留输出证据；已有安装、用户存档和系统配置不参与测试。

此检查覆盖本机指定配置的移动和五个面板循环，不取代正式美术、音频听感、真实麦克风、休眠、设备拔出、125%/150% DPI、纯净电脑装卸及人工完整游玩验收。全量后端和原生流程测试仍按部署文档单独执行。
