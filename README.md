# ForeverRoute · 无限路标

Road-aware quest navigation for WoW Forever (Interface 16001). Follow recorded roads and junctions, navigate to dungeon entrances, and draft bilingual party messages. You control movement and sending.

[Download v0.10.44 / 下载安装包](https://github.com/C10ud8/ForeverRoute/raw/refs/heads/main/downloads/ForeverRoute-v0.10.44-Install.zip) · [SHA-256](downloads/SHA256SUMS.txt) · [Previous build / 上一版](downloads/ForeverRoute-v0.10.43-Install.zip)

[Rate or report in English](https://github.com/C10ud8/ForeverRoute/issues/new?template=en.yml) · [中文评分与留言](https://github.com/C10ud8/ForeverRoute/issues/new?template=zh.yml) · [Issues](https://github.com/C10ud8/ForeverRoute/issues)

## Install / 安装

Exit WoW, back up the old addon and unzip the download into `World of Warcraft/_forever_/Interface/AddOns/`. Check for `AddOns/ForeverRoute/ForeverRoute.toc`. Keep your WTF settings. Optional integrations include QuestDB for road data and Forever Dungeon Routes for dungeon maps. Availability depends on game data.

退出游戏，备份旧版，将安装包解压到上述目录。请避免多套一层文件夹，并保留 WTF 设置。插件按道路证据指路，未确认的末段会停线。任务坐标、路网和副本数据取决于客户端和已启用的插件。详见[使用说明](ForeverRoute/README.txt)。

## Commands / 常用命令

| Command | English | 中文 |
| --- | --- | --- |
| `/frnav lang en` | English interface | 英文 |
| `/frnav lang zh` | Force Simplified Chinese | 手动使用简体中文 |
| `/frnav lang auto` | Follow the game text language (default) | 自动跟随游戏文字语言（默认） |
| `/frnav quest` | Quest planner | 任务规划 |
| `/frnav dungeon` | Dungeon guide | 副本导航 |
| `/frnav chat` | Bilingual phrases, manual send | 双语喊话，手动发送 |
| `/frnav stop` | Stop guidance | 停止导航 |
| `/frnav report` | Local diagnostics | 本地诊断 |
| `/frnav feedback` | Copy the feedback link | 复制评价链接 |

Fresh installs and upgrades without a saved override use the client locale. Simplified Chinese, Traditional Chinese and English cover the main panels. German, French, Spanish, Italian, Brazilian Portuguese, Russian and Korean cover 36 core messages each, with English fallback. Existing manual choices are preserved. Use `/reload` after switching languages. Some quest hints, names and diagnostics remain in Chinese. No voice playback is included.  
新装或未手动指定语言时自动跟随游戏。简中、繁中、英语覆盖主要界面。德语、法语、西班牙语、意大利语、葡萄牙语、俄语、韩语各有 36 条核心提示，缺少的译文回退到英文。以前手动选过语言的玩家可用 `/frnav lang auto` 恢复自动选择。切换语言后输入 `/reload`。部分任务提示、地名和诊断信息仍为中文。语言选项控制界面文字，当前没有语音播报。

## Feedback / 反馈

Sign in to GitHub, pick a topic and optionally rate your experience from 1 to 5. Add details in the comments on an existing issue or open a new one. Reports are public. Remove character names, private chat and account information. The addon does not submit reports.

登录 GitHub 后可选择反馈类型、填写 1–5 分评价或在已有问题下留言。反馈公开，请先遮挡个人信息。插件不会自动上传。路线问题请尽量附上版本、任务 ID 和出错的路口。确认问题后将其纳入后续复测。

## Changes / 版本记录

- **0.10.44** follows the client text language by default. 新增自适应语言包，保留手动设置。
- **0.10.43** adds language selection, feedback links and corrected diagnostic version numbers. 新增语言选择、反馈入口并修正诊断版本号。
- **0.10.42** fixes two missed bends in Duskwood and Darnassus. 修复暮色森林与达纳苏斯的两处弯口误判。

Offline regression only. 86 checks passed. Both mesh settings produced 22 complete and 3 partial routes in the 25-route sample. Tanaris, the Barrens and Azurelode Mine still have unverified final approaches. Long sessions may stutter.  
仅完成离线回归。两档路网各有 22 条完整、3 条部分路线。塔纳利斯、贫瘠之地和碧玉矿洞的末段仍待实机核实，长时间运行可能出现卡顿。

[Roadmap / 开发路线](ROADMAP.md) · [QuestDB data notice / 数据许可](ForeverRoute/LICENSE-QuestDB.txt)
