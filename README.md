<div align='center'><img src="docs/readme_images/FNF_logo.png" width="800">

<h2>Friday Night Funkin' is a rhythm game. Built using HaxeFlixel for <a href="https://ldjam.com/events/ludum-dare/47">Ludum Dare 47.</a></h2>

This game was made with love to Newgrounds and its community. Extra love to Tom Fulp.

</div>

- [Playable web demo on Newgrounds!](https://www.newgrounds.com/portal/view/770371)
- [Demo download builds for Windows, Mac, and Linux from Itch.io!](https://ninja-muffin24.itch.io/funkin)
- [Download Android builds from Google Play!](https://play.google.com/store/apps/details?id=me.funkin.fnf)
- [Download iOS builds from the App Store!](https://apps.apple.com/app/id6740428530)

<div align='center'>
<table>
  <tr>
    <td><img src="docs/readme_images/Title_Card.gif" alt="Title Screen" width="350"/></td>
    <td><img src="docs/readme_images/Menu.png" alt="Main Menu" width="350"/></td>
  </tr>
</table>
</div>

# Getting Started

**PLEASE USE THE LINKS ABOVE IF YOU JUST WANT TO PLAY THE GAME**

To learn how to install the necessary dependencies and compile the game from source, please follow our [Compiling Guide](/docs/COMPILING.md).

# Contributing

Check out our [Contributing Guide](/docs/CONTRIBUTING.md) to learn how you can actively contribute to the development of Friday Night Funkin'!

# Modding

Feel free to start learning to mod the game by reading our [documentation](https://funkincrew.github.io/funkin-modding-docs/) and guide to modding.

# Credits and Special Thanks

Full credits can be found in-game, or in the `credits.json` file which is located [here](https://github.com/FunkinCrew/funkin.assets/blob/main/exclude/data/credits.json).

## Programming
- [ninjamuffin99](https://twitter.com/ninja_muffin99) - Lead Programmer
- [EliteMasterEric](https://twitter.com/EliteMasterEric) - Programmer
- [MtH](https://twitter.com/emmnyaa) - Charting and Additional Programming
- [GeoKureli](https://twitter.com/Geokureli/) - Additional Programming
- [ZackDroid](https://x.com/ZackDroidCoder) - Lead Mobile Programmer
- [MAJigsaw77](https://github.com/MAJigsaw77) - Mobile Programmer
- [Karim-Akra](https://x.com/KarimAkra_0) - Mobile Programmer
- [Sector_5](https://github.com/sector-a) - Mobile Programmer
- [Luckydog7](https://github.com/luckydog7) - Mobile Programmer
- Our contributors on GitHub

## Art / Animation / UI
- [PhantomArcade3K](https://twitter.com/phantomarcade3k) - Artist and Animator
- [Evilsk8r](https://twitter.com/evilsk8r) - Art
- [Moawling](https://twitter.com/moawko) - Week 6 Pixel Art
- [IvanAlmighty](https://twitter.com/IvanA1mighty) - Misc UI Design

## Music
- [Kawaisprite](https://twitter.com/kawaisprite) - Musician
- [BassetFilms](https://twitter.com/Bassetfilms) - Music for "Monster", Additional Character Design

## Special Thanks
- [Tom Fulp](https://twitter.com/tomfulp) - For being a great guy and for Newgrounds
- [JohnnyUtah](https://twitter.com/JohnnyUtahNG/) - Voice of Tankman
- [L0Litsmonica](https://twitter.com/L0Litsmonica) - Voice of Mommy Mearest

## How to Play Online?

On a PC, you need to open a terminal and copy this command:

git clone https://github.com/panchitomanriquezxdxd/Funkin-0.8.7.git

cd Funkin-0.8.7

git checkout feature/online-android-v2

node tools/online-server/server.js 7777

And that's it.

[P.S.: This only works with the Wi-Fi IP address when you're online.]

## FNF Engines: jugar charts de otros engines

V-Slice sigue funcionando igual; los charts de otros engines se **añaden** a los de V-Slice. Compatible con **Psych Engine 0.6.3, 0.7.3 y 1.0.4, P-Slice, Kade Engine y Codename Engine** (basado en [ChartConverter](https://github.com/panchitomanriquezxdxd/ChartConverter)).

1. Junto a la carpeta `mods` crea la carpeta `fnf-engines` y, dentro, una carpeta por canción:

   ```
   fnf-engines/Mi Cancion/mi-cancion.json        (chart; otras dificultades: mi-cancion-easy.json, -hard.json)
   fnf-engines/Mi Cancion/Inst.ogg
   fnf-engines/Mi Cancion/Voices.ogg             (opcional; también Voices-Player.ogg / Voices-Opponent.ogg)
   fnf-engines/Mi Cancion/events.json            (opcional, Psych 0.6 / 0.7)
   ```

   - **Codename Engine:** copia la carpeta de la canción tal cual (`charts/<dificultad>.json`, `meta.json`, `song/Inst.ogg`).
   - **Mod de Psych Engine (solo canciones):** copia sus carpetas `data` y `songs` dentro de una carpeta de `fnf-engines`.
   - **Mod completo de Psych Engine 0.7.3 / 1.0.4:** copia la carpeta del mod tal cual (con su `pack.json`) dentro de `fnf-engines`, por ejemplo `fnf-engines/Vs Mod/pack.json`. Además de las canciones se convierten sus **personajes** (`characters`, con sus íconos de vida), **stages** (`stages`: posiciones, cámara y zoom, sobre un fondo liso) y **weeks** (`weeks`: cada week pasa a ser un nivel con su imagen de título). Todo lo generado lleva el nombre del mod como prefijo (`vs-mod-dad`), así que nunca reemplaza personajes ni imágenes del juego base ni de otros mods.

2. Abre el juego. Las canciones se convierten solas (a un mod generado en `mods/fnf-engines`) y aparecen en **Freeplay** y en el lobby del **modo online**. Solo se reconvierten si cambias algo.

También puedes importar un chart suelto desde el Chart Editor (*Import Chart → FNF Engines*).

Notas: los carriles de `psych_v1` (Psych 1.0 / P-Slice) son absolutos; los de Psych 0.6 / 0.7 y Kade son relativos a `mustHitSection`, y se detecta solo. Los eventos de cámara y zoom se convierten; los eventos y tipos de nota sin equivalente en V-Slice se omiten (los tipos de nota se tocan como notas normales). Los scripts de los mods (Lua / HScript), las notas y eventos personalizados, los shaders, los videos y los objetos del stage que construye un script **no** se convierten: V-Slice no puede ejecutar la API de scripts de Psych.

   **API de Lua de Psych Engine (opcional):** los scripts `.lua` de un mod (`scripts/*.lua` y `data/<canción>/*.lua`) se copian junto a la canción convertida y pueden ejecutarse con la API núcleo de Psych (callbacks `onCreate`, `onUpdate`, `onBeatHit`, `onStepHit`, `goodNoteHit`, `opponentNoteHit`, `noteMiss`, `onEvent`, `onSongStart`, `onEndSong`, `onTimerCompleted`, `onTweenCompleted`...; funciones `getProperty`/`setProperty`, `makeLuaSprite`, `makeAnimatedLuaSprite`, `addLuaSprite`, `makeLuaText`, `doTween*`, `runTimer`, `playSound`, `cameraShake`/`cameraFlash`/`cameraFade`, `setHealth`/`addScore`, `getRandom*`, etc.). También: scripts de stage (`stages/<stage>.lua`), sonidos con tag (`playSound(..., tag)`, `stopSound`, `soundFade*`...), `getPropertyFromGroup`/`setPropertyFromGroup` (`strumLineNotes`, `playerStrums`, `opponentStrums`), `noteTween*`, `doTweenColor`, `startTween`, `setObjectOrder`, `objectsOverlap`, `setBlendMode`, getters/setters de personajes y los callbacks `onSectionHit`, `onCountdownTick`, `onGameOverStart`, `onSoundFinished`. Como necesita la librería nativa LuaJIT, **no viene activada**. Para activarla:
   1. `haxelib git linc_luajit https://github.com/kittycathy233/linc_luajit`
   2. Compila con `-DFEATURE_PSYCH_LUA` (por ejemplo `lime build android -DFEATURE_PSYCH_LUA`).

   Sin la bandera el juego se compila igual que siempre y los `.lua` simplemente no se cargan. El código está en `source/funkin/modding/psych/`.

