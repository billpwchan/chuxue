<p align="center">
  <img src="docs/media/icon.png" width="112" alt="">
</p>

<h1 align="center">Chuxue 初雪</h1>

<p align="center">
  The first snow of the year, on your Mac.<br>
  It settles on the Dock and on your windows, and the snowmen who move in will throw things back.
</p>

<p align="center">
  <a href="https://github.com/billpwchan/chuxue/releases/latest"><b>Download</b></a>
  &nbsp;·&nbsp; <code>brew install --cask billpwchan/tap/chuxue</code>
  &nbsp;·&nbsp; macOS 14+ · Apple silicon and Intel · free and open source
</p>

<p align="center">
  <img src="docs/media/hero.webp" width="880" alt="Snow falling on a Mac desktop. A snowman is picked up from the Dock, set on a Terminal window, and flung off when the window is shaken. A snowball thrown at the Dock gets one back, splatting on the screen.">
</p>

<p align="center"><a href="README.zh-CN.md">中文说明</a></p>

## What happens

- **Snow falls over everything you do**, in three depths, and never takes a click.
- **It settles.** On the Dock, along the top of every window, at the bottom of the screen. Drag a window and its snow rides along. Yank it and the snow comes off in clumps.
- **Snowmen move in on your Dock.** They wander, notice your pointer, build new friends out of the snow, and start snowball fights with each other. String lights run along the drift.
- **Pick one up.** Drag a snowman anywhere and let go to fling it. Put it on a window, then shake the window.
- **Hold ⌥ and click** to throw a snowball at whatever is under the pointer. Hit a snowman and it will usually answer, at the glass.
- **A music box** plays four carols, synthesised on the device. Off until you turn it on.

<table>
  <tr>
    <td><img src="docs/media/dock.webp" alt="Snowmen and string lights on the Dock; one is picked up by the pointer."></td>
    <td><img src="docs/media/splat.webp" alt="A snowball thrown back at the screen splats on the glass and slowly slides."></td>
  </tr>
</table>

Everything else lives in the ❄︎ menu-bar item: how hard it snows, the wind, snow on windows, snowmen, lights, the music box, and **Shake off the snow**.

## Install

**Homebrew**

```sh
brew install --cask billpwchan/tap/chuxue
```

**Download.** Get `Chuxue-1.0.0.dmg` from [Releases](https://github.com/billpwchan/chuxue/releases/latest) and drag Chuxue to Applications.
The app is open source and ad-hoc signed but not notarised, so the first time you open it macOS will refuse.
Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. Or, in Terminal:

```sh
xattr -dr com.apple.quarantine /Applications/Chuxue.app
```

The Homebrew cask does this step for you.

**Build it yourself** (Xcode Command Line Tools, Swift 5.10+):

```sh
git clone https://github.com/billpwchan/chuxue && cd chuxue
./scripts/build.sh --install
```

## The Collection

First Snow is free, always. So is every festival through its own days: New Year’s Eve, Lunar New Year (from New Year’s Eve to the Lantern Festival), Qixi and Mid-Autumn. On those evenings everyone’s desktop changes together.

The Collection opens every scene on any day: Cherry Blossom, Rainy Season, the Fireworks Festival and Autumn Leaves through their seasons, the festivals whenever you like, and every scene added later. One payment of $6.99. No subscription, no account.

Click any scene in the menu to try it on your own desktop for a minute and a half first.

**Buy:** [the Collection](STORE-LINK). The receipt carries a key: copy it, open the menu and click **Redeem**.
The key is checked on your Mac and never sent anywhere. The code stays open under the MIT licence; the Collection is how the work gets paid for.

## Privacy

Chuxue asks for no permissions and makes no network requests.

- **Windows.** It reads window positions and sizes only, never titles or contents.
- **Dock.** It works out where the Dock is from your Dock preferences: tile size, pinned and recent apps, separators.
- **Optional.** If you grant Accessibility, it reads the Dock's exact width instead of estimating it. Nothing else changes.

## Performance

The snow is drawn with Metal on one transparent overlay per display.

- **Cost.** On two 4K displays at 60 fps it uses about 14% of one CPU core.
- **Pausing.** It stops drawing while a full-screen app covers it.
- **Battery.** It drops to 30 fps on battery and in Low Power Mode.

## How it works

- **Snowfall.** GPU sprites in three parallax layers, pushed by a gusting wind field.
- **Piles.** Every surface (the Dock, each window's top edge and the bottom of each screen) keeps a height field. Snow on it slumps to an angle of repose, and slides off rounded ends.
  - Windows are tracked every frame while you drag them, so their snow moves with them.
  - A sharp jolt sheds snow in proportion to how hard it was.
  - A snowman standing on that window keeps the window's momentum and goes flying.
- **Snowmen.** They are signed-distance shapes shaded in the fragment shader, like clay. A small state machine drives what they do: walk, wave, build, throw, and hold a grudge, which is how fights spread down the Dock.
- **The demo above was rendered by the app itself.** [`scripts/film.sh`](scripts/film.sh) stages a desktop offscreen, scripts the pointer and steps the real simulation at exactly 60 fps. Nothing in it is edited.

## FAQ

**Will it get in the way of my clicks?**
No. The overlay ignores the mouse, except right over a snowman or while you hold ⌥.

**Multiple displays?**
Yes. Snow falls on every screen, and the Dock is wherever your Dock is.

**How do I stop the snow?**
Click ❄︎ in the menu bar and switch off snowing, or quit.

**What does the name mean?**
初雪 (chū xuě) is Chinese for the first snow of the winter.

## Credits

- **Wallpaper.** The demo uses a photo by [Rubaitul Azad](https://unsplash.com/@rubaitulazad) on [Unsplash](https://unsplash.com/photos/FFZ7-omOr18).
- **Moon.** NASA's Scientific Visualization Studio, [CGI Moon Kit](https://svs.gsfc.nasa.gov/4720) (LRO colour map).
- **Milky Way.** NASA/Goddard Space Flight Center Scientific Visualization Studio, [Deep Star Maps 2020](https://svs.gsfc.nasa.gov/4851). Gaia DR2: ESA/Gaia/DPAC.
- **Dock icons.** The apps in the demo Dock are drawn with macOS's own icons.

## License

[MIT](LICENSE)
