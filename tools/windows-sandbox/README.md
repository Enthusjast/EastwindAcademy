# Windows Sandbox 验收工具

本工具为A12/A13准备受控的临时Windows环境。当前宿主的完整配置与最小配置均出现“Windows沙盒无法初始化 / System.Exception”，没有进入来宾系统，安装与后端检查未执行。错误证据见 `docs/validation/sandbox-bootstrap.json`；不能把脚本存在或WSB进程出现算作验收通过。

运行条件：已由设备管理员启用并能正常启动Windows Sandbox；使用Windows 10/11专业版或相应受支持版本。工具不会启用系统组件、重启机器、修改宿主安装或接管已经运行的沙盒。配置遵循[微软WSB说明](https://learn.microsoft.com/windows/security/application-security/application-isolation/windows-sandbox/windows-sandbox-configure-using-wsb-file)。

`prepare.py` 接收一个新的主机目录、对应Windows绝对路径、不同的旧安装器、Node24.20.0 ZIP、pnpm12.3.4 package目录、已缓存的Windows锁定依赖store及完整FFmpeg目录。以当前已校验交付包生成输入清单和SHA-256。目录复制结束后才写manifest与WSB文件；必须等待命令成功退出。PowerShell脚本在输入目录加UTF-8 BOM，兼容Windows PowerShell 5.1中文路径。

```sh
python3 tools/windows-sandbox/prepare.py \
  --directory /mnt/c/Users/USER/AppData/Local/Temp/EastwindSandbox \
  --windows-directory 'C:\Users\USER\AppData\Local\Temp\EastwindSandbox' \
  --baseline-setup /path/to/previous-setup.exe \
  --node-zip /path/to/node-v24.20.0-win-x64.zip \
  --pnpm-package /path/to/pnpm/package \
  --store /path/to/windows-pnpm-store \
  --ffmpeg /path/to/full-windows-ffmpeg
```

随后在Windows PowerShell中执行 `launch.ps1 -Directory <上述Windows目录>`。启动前再次验证文件散列、PowerShell语法、映射边界及没有其他沙盒实例。只有输入目录只读、结果目录可写；网络、剪贴板、摄像头、麦克风和打印机重定向关闭。来宾脚本要求WDAGUtilityAccount和本次映射标志，才允许运行安装器。完成后保留沙盒供检查，操作员可关闭本次窗口。

设计检查顺序：系统PATH不含Node/Godot/C++工具链时，在中文目录运行便携玩家；安装旧构建，再升级当前构建；检查源文件及音频组件散列、开始菜单、卸载命令和用户数据保留；静默卸载、重新安装、再次卸载。之后引入便携Node、pnpm、完整FFmpeg及离线依赖缓存，执行独立安装、`pnpm verify`、迁移与真实备份恢复，核对余额777和迁移3。每阶段写 `outputs/result.json`，命令日志单独保存。源包不包含node_modules，不复制宿主编译产物。

沙盒检查属于虚拟机内的受控证据。即使全部成功，仍需分别进行Windows验收PC上的实际图形显示、125%/150%缩放、麦克风权限/拔出/休眠及长期帧率稳定性验收。脚本与错误截图不证明这些设备项目通过。
