# 《酒鬼女神的酒诡 朋友的酒（PUKEY GODDESS SHOT TRICK Phantom Toast）》联机模组

碳十一制作的 Windows 非官方联机 Mod。支持 2～4 人酒客、酒鬼模式和娱乐场双人梵·醺儿模式。娱乐场 Steam P2P 酒客、酒鬼房会自动分享当前选用的自定义角色素材（含原始 MP4），请只选择愿意分享的内容。

## 安装与更新

[v2.0.0 更新说明和已知问题](https://github.com/carbondioxidec3d2/pukey-link/releases/tag/v2.0.0)

[下载《朋友的酒》v2.0.0 联机模组（ZIP）](https://github.com/carbondioxidec3d2/pukey-link/releases/download/v2.0.0/PhantomToast-Native-2.0.0.zip)，完整解压到新文件夹后启动 `together.exe`。**协议 20，请同桌玩家一起更新。** 需要安装并登录 Steam，支持原版 Build 27229662、27263398 和 27430232（原版 1.0.3）。进入主菜单后选择「联机游戏」。

**聊天和表情**　在 3D 酒馆自由探索或对局中按 T 或 Enter 打开聊天，Enter 发送，Esc 收起。输入时角色移动和视角会锁定。按 Win + 空格切换系统输入法，按 Ctrl + V 粘贴。点发送旁的笑脸可发送聊天表情。长按 E 打开轮盘，选择表情后松开 E，角色头顶就会显示表情。轮盘打开时可按 A / D 翻页。12 个表情已随包提供。

**大厅状态**　绿色「加入」可以点击。金色「游戏中」表示已经开局，即使有空位也不会中途补人。私有房保持隐藏。

**快速匹配** 会优先加入当前分区的快速房间，没有可加入的房间时会自动建房。快速房间的玩家留在大厅等候，2～3 人全票同意或满 4 人时直接开局。

从 v1.0.11 升级需手动下载。以后可以在主界面右上角点击「检查更新」。若升级原版 1.0.3 后旧启动器无法启动，请下载上方 ZIP 手动安装并保留旧目录。手动安装只需 ZIP。

- [使用方法](native/使用方法.md)
- [联机玩法规则](native/联机玩法规则.md)
- [梵诡与酒诡效果对照](native/联机梵诡与酒诡效果对照.md)
- [版本记录](CHANGELOG.md)

## 开发

`engine.mjs` 和 `rules.json` 定义对局。`native/launcher` 是 C# 启动器，`native/net` 是联机模块和回归测试，`native/Mods` 是运行在原版进程内的 Lua 界面和场景接入。构建工具、依赖和打包步骤见 [构建说明](BUILDING.md)。

角色开发请看 [动画接入说明](native/角色动画接入.md)。第三方组件许可见 [Licenses](Licenses)。
