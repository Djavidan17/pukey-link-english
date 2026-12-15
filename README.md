# 《酒鬼女神的酒诡》联机 Mod

碳十一制作的 Windows 非官方联机 Mod。在 Steam 原版游戏进程内提供 2～4 人「酒客」模式，可在裁度局或娱乐场开房、匹配。普通模式有 3 条命，极速模式只有 1 条命。

## 安装

[下载 PhantomToast-Native-1.2.1.zip](https://github.com/carbondioxidec3d2/pukey-link/releases/download/v1.2.1/PhantomToast-Native-1.2.1.zip) 或使用[夸克网盘](https://pan.quark.cn/s/98ebfd21b834)，完整解压到新文件夹后启动 `together.exe`。**协议 20，请同桌玩家一起更新。** 需要安装并登录 Steam，支持原版 Build 27229662 和 27263398。进入主菜单后选择「联机游戏」。

从 v1.0.11 升级需手动下载。以后可以在主界面右上角点击「检查更新」。早期 v1.2.1 预览版与正式版版本号相同，请手动换用每回合 80 秒的正式版。手动安装只需 ZIP。

- [使用方法](native/使用方法.md)
- [联机玩法规则](native/联机玩法规则.md)
- [梵诡与酒诡效果对照](native/联机梵诡与酒诡效果对照.md)
- [版本记录](CHANGELOG.md)

## 开发

`engine.mjs` 和 `rules.json` 定义对局。`native/launcher` 是 C# 启动器，`native/net` 是联机模块和回归测试，`native/Mods` 是运行在原版进程内的 Lua 界面和场景接入。构建工具、依赖和打包步骤见 [构建说明](BUILDING.md)。

角色开发请看 [动画接入说明](native/角色动画接入.md)。第三方组件许可见 [Licenses](Licenses)。
