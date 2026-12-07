<p align="center">
  <img src="docs/media/icon.png" width="112" alt="">
</p>

<h1 align="center">初雪 Chuxue</h1>

<p align="center">
  今年的第一场雪，下在你的 Mac 上。<br>
  雪会积在 Dock 和窗口上，住进来的雪人还会朝你扔雪球。
</p>

<p align="center">
  <a href="https://github.com/billpwchan/chuxue/releases/latest"><b>下载</b></a>
  &nbsp;·&nbsp; <code>brew install --cask billpwchan/tap/chuxue</code>
  &nbsp;·&nbsp; macOS 14+ · Apple 芯片和 Intel · 免费开源
</p>

<p align="center">
  <img src="docs/media/hero.webp" width="880" alt="Mac 桌面上下着雪。从 Dock 上拎起一个雪人放到终端窗口上，一甩窗口雪人就飞了下去。朝 Dock 上的雪人扔雪球，它会回敬一个，砸在屏幕上。">
</p>

<p align="center"><a href="README.md">English</a></p>

## 会发生什么

- **雪一直在下**，分三层景深，不挡你任何一次点击。
- **雪会积起来。** 积在 Dock 上、每个窗口的顶边、屏幕底部。拖动窗口，上面的雪跟着走；猛地一甩，雪就成团掉下来。
- **Dock 上会住进雪人。** 它们会四处溜达，注意到你的鼠标，用积雪堆出新的雪人，还会互相打雪仗。雪堆上挂着一串彩灯。
- **拎起来。** 按住雪人拖到哪儿都行，松手就甩出去。放到窗口上，再晃一晃那个窗口试试。
- **按住 ⌥ 再点一下**，朝鼠标底下扔一个雪球。砸中雪人的话，它多半会回敬你一个，正好砸在屏幕玻璃上。
- **八音盒**：四首圣诞曲，在本机实时合成，默认关闭。

<table>
  <tr>
    <td><img src="docs/media/dock.webp" alt="Dock 上的雪人和彩灯，其中一个被鼠标拎了起来。"></td>
    <td><img src="docs/media/splat.webp" alt="回敬的雪球砸在屏幕上，慢慢往下滑。"></td>
  </tr>
</table>

其余设置都在菜单栏的 ❄︎ 里：雪量、风、窗口积雪、雪人、彩灯、八音盒，还有一键**抖落积雪**。

## 安装

**Homebrew**

```sh
brew install --cask billpwchan/tap/chuxue
```

**直接下载**：从 [Releases](https://github.com/billpwchan/chuxue/releases/latest) 下载 `Chuxue-1.0.0.dmg`，把初雪拖进「应用程序」。

应用是开源的，做了 ad-hoc 签名，但没有经过 Apple 公证，所以第一次打开会被 macOS 拦下。解决办法是打开**系统设置 → 隐私与安全性**，拉到最下面点**仍要打开**。也可以在终端里执行：

```sh
xattr -dr com.apple.quarantine /Applications/Chuxue.app
```

用 Homebrew 安装会自动完成这一步。

**自己编译**（需要 Xcode Command Line Tools、Swift 5.10+）：

```sh
git clone https://github.com/billpwchan/chuxue && cd chuxue
./scripts/build.sh --install
```

## 收藏版

初雪永远免费。每个节日在它自己的那几天也免费：跨年、新春（除夕到元宵）、七夕、中秋。到了那天晚上，大家的桌面一起变。

收藏版让每个场景在任何一天都能打开：花吹雪、梅雨、花火大会、红叶跟着季节来，节日随时可看，以后新加的场景也都在里面。一次付款 ¥38，没有订阅，不用注册。

在菜单里点任意一个场景，可以先在自己的桌面上试看一分半钟。

**购买：** [收藏版](STORE-LINK-CN)（支付宝、微信）。付款后会收到兑换码，复制后打开菜单点「兑换码」即可。
兑换码只在你的 Mac 上校验，不会发送到任何地方。代码仍以 MIT 许可证开源，买收藏版是为这份工作付钱。

## 隐私

初雪不需要任何权限，也不联网。

- **窗口**：只读取窗口的位置和大小，不读标题，也不读内容。
- **Dock**：位置是根据你的 Dock 设置推算出来的，包括图标大小、固定和最近使用的应用、分隔线。
- **可选**：如果授予「辅助功能」权限，就改为读取 Dock 的精确宽度，不再靠推算。除此之外没有任何变化。

## 性能

用 Metal 绘制，每块屏幕一层透明覆盖层。

- **开销**：两块 4K 屏、60 fps 时，约占一个 CPU 核心的 14%。
- **暂停**：被全屏应用完全挡住时，停止绘制。
- **省电**：用电池或开了低电量模式时，降到 30 fps。

## 原理

- **下雪**：GPU 粒子分三层视差，由一阵阵变化的风场推动。
- **积雪**：每个表面都有一条高度场，包括 Dock、每个窗口的顶边和每块屏幕的底部。积雪会塌到自然休止角，在圆角处滑落。
  - 拖动窗口时每一帧都跟踪窗口位置，雪跟着窗口一起走。
  - 猛甩一下，掉多少雪取决于甩得有多猛。
  - 站在窗口上的雪人会带着窗口的速度飞出去。
- **雪人**：用有向距离场（SDF）在片元着色器里渲染出黏土质感。行为由一个小状态机驱动：走路、挥手、堆雪人、扔雪球、记仇。记仇就是雪仗会沿着 Dock 一路蔓延的原因。
- **上面的演示是应用自己渲染的。** [`scripts/film.sh`](scripts/film.sh) 在屏幕外搭一张桌面，用脚本控制鼠标，让真实的模拟以严格的 60 fps 逐帧运行，没有任何剪辑。

## 常见问题

**会挡住我的点击吗？**
不会。覆盖层不接收鼠标事件，只有鼠标正好在雪人身上，或者按住 ⌥ 的时候才接收。

**支持多显示器吗？**
支持。每块屏幕都下雪，Dock 在哪块屏幕，雪人就在哪儿。

**怎么让雪停下？**
点菜单栏的 ❄︎，关掉下雪，或者直接退出。

## 致谢

- **壁纸**：演示用的是 [Rubaitul Azad](https://unsplash.com/@rubaitulazad) 发布在 [Unsplash](https://unsplash.com/photos/FFZ7-omOr18) 上的照片。
- **月亮**：NASA Scientific Visualization Studio 的 [CGI Moon Kit](https://svs.gsfc.nasa.gov/4720)（LRO 彩色月面图）。
- **银河**：NASA/Goddard Space Flight Center Scientific Visualization Studio，[Deep Star Maps 2020](https://svs.gsfc.nasa.gov/4851)；Gaia DR2: ESA/Gaia/DPAC。
- **Dock 图标**：演示里 Dock 上的应用图标取自 macOS 系统本身。

## 许可证

[MIT](LICENSE)
