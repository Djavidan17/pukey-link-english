# 《酒鬼女神的酒诡》联机 Mod

碳十一制作的 Windows 非官方联机 Mod。在 Steam 原版游戏进程内提供 2～4 人「酒客」模式，通过 Steam 房间码加入。普通模式有 3 条命，极速模式只有 1 条命。

## 安装

[下载 PhantomToast-Native-1.0.11.zip](https://github.com/carbondioxidec3d2/pukey-link/releases/download/v1.0.11/PhantomToast-Native-1.0.11.zip)，完整解压到新文件夹后启动 `together.exe`。**协议 18，请同桌玩家一起更新。** 需要安装并登录 Steam，支持原版 Build 27229662 和 27263398。进入主菜单后选择「联机游戏」。

- [使用方法](native/使用方法.md)
- [联机玩法规则](native/联机玩法规则.md)
- [梵诡与酒诡效果对照](native/联机梵诡与酒诡效果对照.md)
- [版本记录](CHANGELOG.md)

## 开发

`engine.mjs` 和 `rules.json` 定义对局。`native/launcher` 是 C# 启动器，`native/net` 是联机模块和回归测试，`native/Mods` 是运行在原版进程内的 Lua 界面和场景接入。构建工具、依赖和打包步骤见 [构建说明](BUILDING.md)。

角色开发请看 [动画接入说明](native/角色动画接入.md)。第三方组件许可见 [Licenses](Licenses)。
