<p align="center">
  <a href="https://chuxue.billpwchan.art/en/?ref=github"><img src="docs/media/midnight.webp" width="900" alt="A Mac desktop at midnight on December 31: lights over the windows count 2, 1, then turn into 2027 in gold as fireworks open on both sides of it. Snowmen on the Dock throw up their arms."></a>
</p>

<h1 align="center">Chuxue 初雪</h1>

<p align="center">
  <b>At midnight on December 31, your Mac counts down to 2027<br>and fireworks open between your windows.</b><br>
  Until then it snows on the Dock, and snowmen move in.
</p>

<p align="center">
  <a href="https://chuxue.billpwchan.art/en/?ref=github"><b>Download, free</b></a>
  &nbsp;·&nbsp; <code>brew install --cask billpwchan/tap/chuxue</code>
  &nbsp;·&nbsp; macOS 14+ · Apple silicon and Intel
</p>

<p align="center">
  Leave the Mac on with the screen lit; it plays by itself. Asleep at midnight? It plays once when you open it on January 1.<br>
  <a href="README.zh-CN.md">中文说明</a>
</p>

## Nine scenes, one year

Leave **Follow the calendar** on and the desktop changes by itself. Or pick any scene from the ❄︎ menu.

<p align="center">
  <img src="docs/media/hero.webp" width="880" alt="One Mac desktop through the year: lights count down over the windows and become 2027 as fireworks open, snow settles on the Dock and the windows with snowmen on the Dock, then lanterns and lions for the Lunar New Year, a gust of cherry blossom, a fireworks festival over the windows, two stars meeting on the magpie bridge, and the Mid-Autumn moon rising.">
</p>

<table>
  <tr>
    <td width="33%"><img src="docs/media/scenes/snow.jpg" alt=""><br><b>First Snow</b><br>Winter. Snowmen move onto the Dock, build friends and start snowball fights.</td>
    <td width="33%"><img src="docs/media/scenes/sakura.jpg" alt=""><br><b>Cherry Blossom</b><br>Mid-March to April. Petals heap on the window tops until a gust tears them loose.</td>
    <td width="33%"><img src="docs/media/scenes/rain.jpg" alt=""><br><b>Rainy Season</b><br>May to late July. Drops run down the glass, and the frogs call when a shower comes on.</td>
  </tr>
  <tr>
    <td><img src="docs/media/scenes/fireworks.jpg" alt=""><br><b>Fireworks Festival</b><br>Late July and August. A festival programme in acts, ending on one great shell.</td>
    <td><img src="docs/media/scenes/autumn.jpg" alt=""><br><b>Autumn Leaves</b><br>September to November. Squirrels in the drifts, and Halloween in the last week of October.</td>
    <td><img src="docs/media/scenes/countdown.jpg" alt=""><br><b>New Year’s Eve</b><br>December 31. At midnight a swarm of lights counts down and becomes the new year.</td>
  </tr>
  <tr>
    <td><img src="docs/media/scenes/lunarNewYear.jpg" alt=""><br><b>Lunar New Year</b><br>New Year’s Eve to the Lantern Festival. Lanterns, firecrackers and two lions.</td>
    <td><img src="docs/media/scenes/qixi.jpg" alt=""><br><b>Qixi</b><br>The 7th of the 7th lunar month. Magpies bridge the Milky Way so the two stars can meet.</td>
    <td><img src="docs/media/scenes/midAutumn.jpg" alt=""><br><b>Mid-Autumn</b><br>The full moon of the 8th lunar month, with the jade rabbits at their mortar beneath it.</td>
  </tr>
</table>

## Something in your hand

Hold **⌥** and the scene puts something in your hand. Click while you hold it to use it.

<table>
  <tr>
    <td width="50%"><img src="docs/media/fling.webp" alt="A snowman set on a Terminal window rides along as the window is dragged, then flies off when it is shaken."><br><b>First Snow.</b> Pick up a snowman, set it on a window, then shake the window.</td>
    <td width="50%"><img src="docs/media/shaku.webp" alt="During the fireworks festival the pointer is held down to charge a shell, then let go: a great shell opens over the windows."><br><b>Fireworks Festival.</b> Hold ⌥ and press. The longer you hold, the bigger the shell.</td>
  </tr>
</table>

| Scene | Hold ⌥ | ⌥-click |
|---|---|---|
| First Snow | | Throw a snowball. Hit a snowman and it throws one back, at the glass. |
| Cherry Blossom | A sprig for a white-eye to perch on | Toss a handful of petals |
| Rainy Season | An umbrella for the frogs to shelter under | Let a few fireflies go |
| Fireworks Festival | A sparkler. Keep your hand steady. | Launch a shell. Hold longer for a bigger one. |
| Autumn Leaves | A rake. A squirrel will dive into the heap. | Drop a few acorns |
| Lunar New Year | The greens, for a lion to snatch | Set off a string of firecrackers |
| Qixi | Call the magpies to make the bridge | Hang a wish on the bamboo |
| Mid-Autumn | A rabbit lantern for the rabbits to follow | Drop a mooncake |

The first few times a scene comes on, a small hint above the Dock shows the way.

## Free, and the Collection

**First Snow is free, always.** So is every festival through its own days: New Year’s Eve, Lunar New Year (from New Year’s Eve to the Lantern Festival), Qixi and Mid-Autumn. On those evenings everyone’s desktop changes together.

**The Collection** opens every scene on any day: Cherry Blossom, Rainy Season, the Fireworks Festival and Autumn Leaves through their seasons, the festivals whenever you like, and every scene added later. One payment of **$6.99**. No subscription, no account.

Click any scene in the menu to try it on your own desktop for a minute and a half first.

**Buy:** the store opens soon. To hear the day it does, choose **Watch → Custom → Releases** at the top of this page.
Your receipt will carry a 16-character code. Open the menu, click **Redeem** and type or paste it; case and dashes don’t matter.
The code is checked on your Mac and never sent anywhere. The code stays open under the MIT licence; the Collection is how the work gets paid for.

## Install

**Homebrew**

```sh
brew install --cask billpwchan/tap/chuxue
```

**Download.** Get the `.dmg` from [Releases](https://github.com/billpwchan/chuxue/releases/latest) and drag Chuxue to Applications.
The app is open source and ad-hoc signed but not notarised, so the first time you open it macOS will refuse.
Click **Done** (not Move to Trash), open **System Settings → Privacy & Security**, scroll down to Security and click **Open Anyway**, then confirm with your password. Or, in Terminal:

```sh
xattr -dr com.apple.quarantine /Applications/Chuxue.app
```

The Homebrew cask does this step for you.

**Build it yourself** (Xcode Command Line Tools, Swift 5.10+):

```sh
git clone https://github.com/billpwchan/chuxue && cd chuxue
./scripts/build.sh --install
```

## Privacy

Chuxue asks for no permissions and makes no network requests.

- **Windows.** It reads window positions and sizes only, never titles or contents.
- **Dock.** It works out where the Dock is from your Dock preferences: tile size, pinned and recent apps, separators.
- **Optional.** If you grant Accessibility, it reads the Dock's exact width instead of estimating it. Nothing else changes.

## Performance

Everything is drawn with Metal on one transparent overlay per display.

- **Cost.** On two 4K displays at 60 fps the snow uses about 14% of one CPU core.
- **Pausing.** It stops drawing while a full-screen app covers it, and goes quiet while the screen is locked or the displays sleep.
- **Battery.** It drops to 30 fps on battery and in Low Power Mode.
- **Anywhere.** ⌃⌥⌘S pauses it and brings it back.

## How it works

- **Weather.** GPU sprites in three parallax layers, pushed by a gusting wind field: snow, petals, leaves or rain.
- **Piles.** Every surface (the Dock, each window's top edge and the bottom of each screen) keeps a height field. Whatever lands on it slumps to an angle of repose and slides off rounded ends.
  - Windows are tracked every frame while you drag them, so what lies on them moves with them.
  - A sharp jolt sheds snow in proportion to how hard it was. A snowman standing on that window keeps the window's momentum and goes flying.
- **Residents.** Snowmen, lions, white-eyes, frogs, kids in yukata, squirrels, magpies and rabbits are signed-distance shapes shaded in the fragment shader, like clay, each with a small state machine of its own.
- **Skies.** Firework stars are closed-form trails drawn in the vertex shader. The moon and the Milky Way are NASA imagery. The festivals follow the Chinese calendar, so they move with it every year.
- **Every picture here was rendered by the app itself.** [`scripts/film.sh`](scripts/film.sh) stages a desktop offscreen and steps the real simulation at exactly 60 fps. Nothing inside a scene is edited; the demo only cuts from one scene to the next.

## FAQ

**Will it get in the way of my clicks?**
No. The overlay ignores the mouse, except right over a snowman or while you hold ⌥.

**Multiple displays?**
Yes. The weather falls on every screen, and the Dock is wherever your Dock is.

**Is there sound?**
Only if you want it. A music box plays four carols in the winter scenes, synthesised on the device, and the fireworks at the Fireworks Festival and on New Year’s Eve have sounds of their own. Both are off until you turn them on.

**How do I stop it?**
Press ⌃⌥⌘S, or click ❄︎ in the menu bar and switch it off.

**What does the name mean?**
初雪 (chū xuě) is Chinese for the first snow of the winter. It is where the app began.

## Credits

- **Wallpaper.** The demo uses a photo by [Rubaitul Azad](https://unsplash.com/@rubaitulazad) on [Unsplash](https://unsplash.com/photos/FFZ7-omOr18).
- **Moon.** NASA's Scientific Visualization Studio, [CGI Moon Kit](https://svs.gsfc.nasa.gov/4720) (LRO colour map).
- **Milky Way.** NASA/Goddard Space Flight Center Scientific Visualization Studio, [Deep Star Maps 2020](https://svs.gsfc.nasa.gov/4851). Gaia DR2: ESA/Gaia/DPAC.
- **Dock icons.** The apps in the demo Dock are drawn with macOS's own icons.

## License

[MIT](LICENSE)
