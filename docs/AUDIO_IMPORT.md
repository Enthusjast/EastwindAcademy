# 本机音频准备

Windows玩家包附带独立的FFmpeg/ffprobe音频工具。选择文件后在本机检查真实格式、音轨、大小及长度，转换成16kHz单声道16bit WAV供试听。WAV、MP3、M4A、MP4、FLAC、OGG、WebM共用此路径，MP4只处理音轨。原文件保持不变，处理和试听不上传数据；点击“主动上传”后提交准备好的WAV。

转换进程通过Godot的非阻塞管道运行，读取输出、散列原文件时让出帧循环。重新选择文件、清除选择、离开面板、切换账号或服务会取消当前准备，关闭自有进程并删除临时试听文件。文件发生变化时需重新准备。源文件SHA-256按64KiB分块读取，用于保留原上传UUID的恢复关系，不把文件名、录音正文或凭据写入操作记录。旧版原文件上传与新版WAV重试交错时，重新查询已提交结果，保留同一任务。

源文件最多100MB。已知时长超限时尽早拒绝；对没有时长信息的容器，解码时使用30分钟加一个毫秒的探测边界，再检查实际PCM样本数。超过30分钟的输出被拒绝，临时文件删除。编码填充可以由解码后的实际长度消除，最终提交仍严格不超过30分钟。服务端继续独立复核，真实ASR及教学语义验收仍由项目方随后配置。

## 工具构建与发布

源码固定为[FFmpeg 9.0.2官方发布包](https://ffmpeg.org/download.html)，SHA-256及签名指纹写在 `tools/audio-tools.lock.json`。构建脚本先校验散列和官方签名，再核对解压后的源码没有变化。编译只启用六类容器及需要的音频解码、PCM输出、重采样；禁用网络、GPL、nonfree和外部依赖自动检测。独立程序通过参数数组调用，不经命令解释器。

本次交叉构建使用GCC 13-win32与mingw-w64 13.0.0，两个EXE合计约5.2MiB。导入表仅依赖Windows的bcrypt、KERNEL32、msvcrt和SHELL32。完整源码归档、签名、公钥、配置、LGPL文本及工具链版权/运行库例外随 `audio-tools/` 目录分发，参见[FFmpeg许可说明](https://ffmpeg.org/legal.html)。本项目没有修改FFmpeg源码，游戏通过独立命令行程序调用它。

Linux开发环境安装Python 3.12+、make、gpg及MinGW x86_64 GCC后，可运行：

```sh
python3 tools/build-audio-tools.py \
  --cross-prefix x86_64-w64-mingw32- \
  --toolchain-notice /usr/share/doc/mingw-w64-common/copyright \
  --toolchain-notice /usr/share/doc/gcc-mingw-w64-base/copyright
node tools/stage-audio-tools.ts artifacts/windows/audio-tools artifacts/windows/audio-tools
```

自定义工具链时，`--cross-prefix` 和 `--toolchain-notice` 指向其实际编译器及版权说明。构建输出固定到 `artifacts/windows/audio-tools`；Windows开发者也可直接从已经交付的玩家ZIP取得这个完整目录，用 `deploy/build-windows.ps1 -AudioTools <目录>` 校验后打包，无须在玩家电脑安装编译链。发布检查拒绝二进制散列不符、缺少对应源码或许可、额外文件、不同版本及启用网络/GPL的配置。程序、原始源码和许可必须保持成套。

编辑器开发可设置 `EASTWIND_AUDIO_TOOL_DIR` 指向工具目录；Linux编辑器默认使用PATH中的ffmpeg/ffprobe。发布玩家从EXE旁的 `audio-tools` 加载，播放器仍不需要Node.js、Python或Godot编辑器。服务端按部署说明安装支持分段转码的完整FFmpeg。

## 验证边界

麦克风录音每帧按当前捕获缓冲的快照分块写盘。停止、失去焦点和关闭页面时先停止输入播放器，再读完已有缓冲并完成WAV头；不会只读取8192帧后丢弃尾部。该修复的回归使用静音总线中的合成信号和真实AudioEffectCapture，测试不会创建AudioStreamMicrophone或请求麦克风权限；硬件权限、拔出和休眠仍需单独验收。

`pnpm test:native` 生成合成音调与静音文件，验证七格式、额外Opus/无时长WebM、含视频MP4、中文及引号路径、超时长/超大小/伪装/损坏拒绝、解码中取消及进程消失、服务更换、手动上传前无任务和旧UUID恢复。清单测试使用明确标记的校验fixture；Windows功能测试使用实际交叉编译的EXE。合成文件不证明麦克风硬件、音效听感或真实模型质量。
