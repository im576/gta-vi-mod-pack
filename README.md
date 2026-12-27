<p align="center"><img src="docs/art/banner.png" alt="GTA VI Mod Pack" width="100%"></p>

<p align="center">
<b>Story mode mods for Grand Theft Auto VI, all in one place.</b><br>
Every mod has its code, its tests and a design spec you can read like a game manual.
</p>

<p align="center">
<a href="#mods">The mods</a> &nbsp;·&nbsp;
<a href="docs/README.md">Docs library</a> &nbsp;·&nbsp;
<a href="#made-with">Made with</a> &nbsp;·&nbsp;
<a href="#build">How we build</a> &nbsp;·&nbsp;
<a href="#inside">What's inside</a> &nbsp;·&nbsp;
<a href="#credits">Credits</a>
</p>

<h3 id="mods"><img src="docs/art/the-mods.png" alt="The mods" width="100%"></h3>

<table>
<tr>
<td colspan="2" valign="top">
<a href="docs/close-quarters/README.md"><img src="docs/close-quarters/card.png" alt="Close Quarters" width="100%"></a>
<p><b>Close Quarters</b> · 0.2.0<br>
Hold someone's hand, walk to a lounger, a railing or the open sand, and start a scene made from the game's own animations. Free the cameras the game keeps locked, and have more to say to strangers. Adults only, and only with someone who wants to be there.</p>
<p><a href="docs/close-quarters/README.md">Features</a> · <a href="docs/close-quarters/Close-Quarters-Spec.pdf">Spec</a> · <a href="mods/close-quarters">Code</a></p>
</td>
</tr>
<tr>
<td width="50%" valign="top">
<a href="docs/clothing-handcuffs/README.md"><img src="docs/clothing-handcuffs/card.png" alt="Clothing & Handcuffs"></a>
<p><b>Clothing & Handcuffs</b> · 0.4.0<br>
Take clothes from anyone who can't defend themselves, one piece at a time or all at once. Cuff people, walk them, carry them and let them go.</p>
<p><a href="docs/clothing-handcuffs/README.md">Features</a> · <a href="docs/clothing-handcuffs/Clothing-and-Handcuffs-Spec.pdf">Spec</a> · <a href="mods/clothing-handcuffs">Code</a></p>
</td>
<td width="50%" valign="top">
<a href="docs/speed-reminder/README.md"><img src="docs/speed-reminder/card.png" alt="Speed Reminder"></a>
<p><b>Speed Reminder</b> · 0.1.0<br>
A small reminder on the screen when you drive over 65 mph. It disappears when you slow down.</p>
<p><a href="docs/speed-reminder/README.md">Features</a> · <a href="docs/speed-reminder/Speed-Reminder-Spec.pdf">Spec</a> · <a href="mods/speed-reminder">Code</a></p>
</td>
</tr>
</table>

All three mods are built and pass their offline tests. None has been played in the real game yet.

<h3 id="made-with"><img src="docs/art/made-with.png" alt="Made with" width="100%"></h3>

| | What we use it for |
| --- | --- |
| **The mods** | |
| [VISE 0.9.9](https://github.com/letilav0/VISE) | Loads the mods in the game. Its offline runner and VISE Manager test and pack them here |
| [Luau 0.751](https://github.com/luau-lang/luau) | The language the mods are written in |
| C++ with [MinGW-w64](https://www.mingw-w64.org) | The small plugin that reads and changes what people wear |
| [CMake](https://cmake.org) and [Ninja](https://ninja-build.org) | Build the offline runner for the Mac |
| [luau-lsp 1.71.0](https://github.com/JohnnyMorganz/luau-lsp) | Finds mistakes in the code before it runs |
| **Game knowledge** | |
| [Kerosene](https://github.com/ACDevkit/Kerosene) | Clothing data, and notes on what really works in the running game |
| [vi-data](https://github.com/ragetools/vi-data) | The names, lengths and sizes of the game's animations and furniture |
| [ViceNET](https://github.com/trevaun23/ViceNET) | How far apart two people stand in shared animations, and how a stranger takes your hand |
| [RydeME Partner](https://github.com/diskondire/RydeME-Partner) | Which of the game's recorded lines people have heard, and how to ask for one |
| [gta6-runtime-hashes](https://github.com/shyncf-source/gta6-runtime-hashes) | More animation names, for checking ours |
| [rage.tools](https://rage.tools) and ScriptHook VI | What the game's own functions are called and what they expect |
| **Specs and art** | |
| [Pricedown](https://typodermicfonts.com/pricedown/) | The titles, in the font of the Grand Theft Auto logo |
| [Barlow](https://github.com/jpt/barlow) | Everything else you read in the specs |
| [Python](https://www.python.org) and [Chromium](https://www.chromium.org) | Turn the spec text into the finished PDF |
| **The builder** | |
| [Claude Code](https://claude.com/claude-code) | Writes the specs, code and tests from the ideas in this pack |

<h3 id="build"><img src="docs/art/how-we-build.png" alt="How we build" width="100%"></h3>

1. **Idea.** What the player should be able to do.
2. **Spec.** Rules, controls and pictures, all in the [shared template](docs/template/README.md). It is approved before the build starts.
3. **Build.** The code follows the spec, and the tests check it against a simulated game.
4. **Play.** The checks at the end of the spec are tried in the real game.

[modkit](modkit/README.md), our own tool, does the repeated work:

```sh
modkit new night-market     # start a mod and its spec
modkit spec night-market    # make the spec PDF and the picture for this page
modkit test night-market    # check the code and run the tests
modkit pack night-market    # make the file you install with VISE Manager
```

modkit runs on the Mac mini where the mods are made. A fresh copy of this repository also needs the offline runner, which is built from the sources in [SOURCES.md](modkit/runtime/SOURCES.md), and the [title font](docs/template/README.md#fonts).

<h3 id="inside"><img src="docs/art/whats-inside.png" alt="What's inside" width="100%"></h3>

| Folder | What it holds |
| --- | --- |
| [`docs/`](docs/README.md) | The docs library: one folder per mod with its features, spec, pictures and build notes |
| [`docs/template/`](docs/template/README.md) | The look every spec shares |
| [`mods/`](mods) | One folder per mod: the code that ships and its tests |
| [`modkit/`](modkit/README.md) | Our tool, the code mods share and the simulated game |
| [`AGENTS.md`](AGENTS.md) | The rules Claude follows when it works here |

<h3 id="credits"><img src="docs/art/credits.png" alt="Credits" width="100%"></h3>

- VISE by letilav0, Luau, luau-lsp and Kerosene are MIT licensed. The [Kerosene license](mods/clothing-handcuffs/LICENSE-kerosene.txt) is included with the mod that uses its data.
- ViceNET is MIT licensed, and its [license](mods/close-quarters/LICENSE-vicenet.txt) is included with Close Quarters. vi-data and gta6-runtime-hashes are lists of the game's own names, used for reference.
- The ScriptHook VI native list is used under CC BY 4.0.
- Pricedown is by Typodermic Fonts. Barlow is by Jeremy Tribby, under the [SIL Open Font License](docs/template/fonts/Barlow-OFL.txt).
- Gameplay frames come from the videos linked in each spec and belong to their creators and Rockstar Games.

This is a fan project for story mode. It is not made or approved by Rockstar Games or Take-Two Interactive.
