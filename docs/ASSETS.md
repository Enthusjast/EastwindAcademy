# 资源入库与内容更新

正式角色精灵、二次元海报与校歌尚待项目方提供。当前程序绘图、展示卡与示例bundle均明确标记temporary，不计正式画质验收。

`manifest.json` 使用 shared 的 manifestSchema。assetId与characterId稳定，名称可变。每个资源含version、type、path、author、license、temporary；图片还含真实width/height；精灵含frames、animations、anchor和collision。路径必须相对目录，禁止脚本、HTML、SVG、场景、PCK与压缩包。

角色帧64×64，动作至少idle4、walk6、attack6、skill8、hit3、guard2、down6、victory6；四方向另有idle_up/down/left/right与walk_up/down/left/right。恶龙帧192×192，动作idle、charge、claw、breath、hit、down。每个animation含frames索引数组、fps和loop。锚点和碰撞框按单帧坐标配置。精灵只允许PNG，海报可PNG/JPEG/WebP；单图10MB、最大4096边。发布校验真实解码结果、引用与帧数，不能只改扩展名。

可生成一份明确标注的原创新手开发fixture查看格式：

```sh
node tools/asset-cli/create-example.ts .local/example-assets
pnpm assets validate .local/example-assets
pnpm assets stage .local/example-assets --data-dir /absolute/server-data
GODOT_BIN=/path/to/Godot pnpm assets preview .local/example-assets --data-dir /absolute/server-data
ADMIN_TOKEN=本机环境中的独立管理员凭据 pnpm assets publish .local/example-assets --data-dir /absolute/server-data --server https://your-server
```

模型密钥与管理员token应预先放在本机环境中，不把真实值写入上述命令示例、仓库或日志。远程发布通道要求HTTPS；本地回环HTTP仅用于开发。

stage按不可变版本复制文件并登记SHA256。preview打开仅开发场景，逐动作播放，拖动帧滑块检查错帧、位置、锚点，检查全部资源后再明确确认；跳过预览、缺帧、锚点越界或文件改变均不能发布。自动测试中的确认receipt是测试fixture，不是人工资源审核证据。

publish通过独立管理员接口切换active版本。CLI与预览应运行在可访问服务端DATA_DIR的管理环境；当前协议不支持把本地目录自动远程同步，远程部署时先通过管理员自己的发布工具拷贝stage目录，随后在服务端执行发布。只有API进程登记数据库版本。

回退时对已保留的旧bundle执行 `pnpm assets rollback <旧bundle> --data-dir <目录> --server <地址>`；旧版本文件和预览记录需保留。不能改写已经登记的版本，也不能直接删掉角色仍引用的资源编号。客户端每次登录拉取内容配置和清单，按版本+哈希缓存；不加载外部脚本或PCK。

角色名称、基础属性、growth、技能effects、地图入口、卡池参数、恶龙与奖励在content/game.json中。编辑后先 `pnpm codegen` / `pnpm verify`，通过schema、概率总和、稳定引用与地图可达性检查，再重启服务；玩家重新登录读新配置。不要删除已有玩家仍引用的角色ID，或改用新ID来替换同一角色。校歌配置 audio.schoolSong 使用已发布audio资产ID；也可用随包的res://音频路径，缺少时保留null，不能以其他曲目冒充。

当前不提供玩家包内的导入、属性编辑或管理员入口。新的技能行为类型与新的实验机制仍需开发，不由数据执行任意代码。
