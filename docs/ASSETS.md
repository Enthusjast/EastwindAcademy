# 资源入库与内容更新

正式角色精灵、二次元海报与校歌尚待项目方提供。当前程序绘图、展示卡与示例bundle均明确标记temporary，不计正式画质验收。

地图与剧情配置由 `shared` 的内容契约统一校验。五个地图层分别是 `ground`、`buildings`、`decorations`、`collision` 和 `events`；地图固定64×48格、每格32像素。前三层含 `assetId`、`fill`、`stamps`、`cells`、`temporary`。`assetId:null` 使用明确标记的程序绘图；指定资源时须引用当前bundle中的 `type:tile` PNG。图集宽高必须是32的倍数，按行从0开始编号；`-1` 表示空格。依次应用fill、按数组顺序的矩形stamps、最后逐格cells；最后一次覆盖生效。重复cells、越界区域、无效图集索引和缺失引用不能发布。

原生地图使用独立的三个 `TileMapLayer`，下载并真实解码PNG后组装TileSet，不导入外部场景或代码。示例bundle包含5格 `campus_tiles`；如需试用，在三个瓦片层中将 `assetId` 设为该编号，再按下述流程检查与发布。每个配置实际使用的索引都必须落在图集中。无效或暂不可用的图片保留原画面或临时绘图；标签与入口提示独立绘制。只有地图、各层及实际素材均取消temporary标记且全部加载成功，才移除临时地图提示；取消标记不代表人工验收已完成。

`collision.regions` 增补建筑矩形之外的不可行走区，建筑始终有碰撞；服务端与客户端使用同一10像素角色边距。`events.regions` 为每个地点定义矩形触发区，`interactionRadius` 控制交互距离，入口必须落在相应区域内。`map.spawn` 为新账号出生点；有效旧位置继续保留。编辑地图后会校验出生点、入口碰撞及全部地点可达性。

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

瓦片在preview中按32×32逐格播放，也可拖动帧滑块检查图集索引；需在校园场景中另行确认组合后的道路和建筑外观。此预览、测试脚本及测试音调均不进入玩家包。

publish通过独立管理员接口切换active版本。CLI与预览应运行在可访问服务端DATA_DIR的管理环境；当前协议不支持把本地目录自动远程同步，远程部署时先通过管理员自己的发布工具拷贝stage目录，随后在服务端执行发布。只有API进程登记数据库版本。

回退时对已保留的旧bundle执行 `pnpm assets rollback <旧bundle> --data-dir <目录> --server <地址>`；旧版本文件和预览记录需保留。不能改写已经登记的版本，也不能直接删掉角色仍引用的资源编号。客户端每次登录拉取内容配置和清单，按版本+哈希缓存；不加载外部脚本或PCK。

角色名称、基础属性、growth、技能effects、地图入口、卡池参数、恶龙与奖励在content/game.json中。编辑后先 `pnpm codegen` / `pnpm verify`，通过schema、概率总和、稳定引用与地图可达性检查，再重启服务；玩家重新登录读新配置。不要删除已有玩家仍引用的角色ID，或改用新ID来替换同一角色。校歌配置 audio.schoolSong 使用已发布audio资产ID；也可用随包的res://音频路径，缺少时保留null，不能以其他曲目冒充。

`events` 中每个事件含稳定eventId、version、kind、title、trigger、steps、completionFlag、repeat与autoplayOnFirstVisit。步骤只允许预定义dialogue、audio、scene、experiment、complete动作；对白可有多段，音频只使用schoolSong配置键，实验保持六个固定机制步骤。新事件复用既有kind，需在地点eventId和trigger.placeId中双向关联，并有对应触发区域；不能配置任意脚本。首次开始会把完整定义保存到事件存档，后续改版不改变进行中或已完成事件的台词、步骤与完成标记。旧档原有对白、实验进度和3.3成绩保留；已被存档引用的事件不能删除。新行为和物理机制仍需开发。

音频事件在配置允许且首次发现时自动尝试一次；无输出设备、下载或解码失败会提示，允许主动重试或明确选择暂不播放。成功启动播放或选择跳过才记录完成，失败不自动完成；已完成事件仅主动重听。正式校歌仍需项目方提供，开发测试音调仅证明控制流程。

当前不提供玩家包内的导入、属性编辑或管理员入口。新的技能行为类型与新的实验机制仍需开发，不由数据执行任意代码。

## 卡池、奖励与学习版本

首版仍只有一个常驻池。`rules.gacha.poolId` 是稳定编号（默认 `permanent`），新部署可填写自己的编号；已有招募历史或保底关联后不能直接更换编号。`characterIds` 决定开放成员，必须唯一且指向已有角色，每种品质至少一名，初始三名蓝色伙伴始终可招募。移出开放名单不会删除玩家已持有角色或旧招募记录；同品质在开放成员中等概率。`duplicateFragments` 决定每次重复的碎片数量，默认为1。新结果保存poolId和实际fragmentGain；旧记录缺失字段仍按原先的1枚显示，改配置不重写已提交结果。

`rules.rewards.courseDailyLimit` 为每天最多领取的课程数，范围0–3、默认3；每门每日仍最多一次。`dragonDailyLimit` 为0或1、默认1。设0关闭对应日常星石与经验，仍可练习、记录成绩；新手任务按纪要引导与课程通过单独判断。显示数值来自同份配置。课程是否需要先完成实验，由课程buildingId对应地点的eventId及事件kind决定，不再绑定固定课程或实验编号。

迁移003保存每日试卷和历史错题的完整题目版本，包含原题干、选项、答案、解析与来源。修改题库只影响新组的试卷，已领卷仍按原快照判分；升级时先冻结旧数据库中最后已知的题目，再加载新内容。此前已被覆盖且没有备份的更早内容无法追溯。角色详情和招募使用同一海报编号；配置名称与技能倍率重新登录后生效，旧归属、等级、星级和招募结果保持。

背景配乐由audio.music配置，原生暂停/恢复与原创评审曲说明见[MUSIC.md](MUSIC.md)。发布的音频除签名与扩展名外，还需发布端音频工具探测有效轨道并完整解码；缺少工具或损坏文件会拒绝发布。
