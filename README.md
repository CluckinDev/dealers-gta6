# Dealers

**Buy from gang members on the street, one product per gang.**

A single-player mod for GTA VI on PC.

<!-- Screenshots go here -->

Aim at a gang member (**L2 / LT**) and a **BUY** line joins the game's own interaction list. Each gang sells what it is known for.

| Gang | Product | Price |
|---|---|---|
| Kolt & Associates | Zombix | $10 |
| M7 | Joint | $20 |
| San4San | Coke Baggie | $120 |
| La Polilla Negra | Coke Baggie | $120 |
| Guardia Brothers | Adrenaline | $200 |

## Features

- Cash only, and you pay only once the item is in your inventory.
- No sale while you are wanted, or when the gang is hostile. After a fight, the whole gang refuses to deal for a minute.

## Requirements

- GTA VI **1.0.2.1**. Other versions are not supported.
- [VISE](https://github.com/letilav0/VISE). Developed with a lightly modified 0.9.5, and not tested yet with the standard version.
- Linux with **PengVIn**.

## Install

### Linux (PengVIn)

1. Download `dealers-1.0.6-pengvin.zip` from the **Releases** page.
2. Extract the `dealers` folder into PengVIn's `mods` folder, usually `~/.local/share/PengVIn/mods`.
3. Turn on VISE and Dealers in PengVIn, then restart the game.

### Windows

Not supported for now. Part of this mod is a native Linux module, and it would need a Windows version of that module.

## Settings

Settings are at the top of the scripts. The names and comments in the code are in French.

- `dealers/scripts/dealers.luau`: `PRODUITS` holds the prices, `GANGS` who sells what.

## Build from source

`./build.sh` compiles the small native module with any C compiler and puts the archives in `dist/`.

## Make it yours

Fork it, take it apart, fix what bothers you, or use it as the starting point for your own mod. You do not need to ask. The licence only asks that you keep the credits and share your version's source under the same terms.

## Credits

- [ViceHook](https://github.com/0x000NULL/vicehook) (MIT): how to call the game's transaction
- [Kerosene](https://github.com/ACDevkit/Kerosene) (MIT): item codes
- PengVIn (GPL-3.0): `pengvin_mod.h`, the mod interface
- [VISE](https://github.com/letilav0/VISE) by letilav0 (MIT): the script engine this mod runs on

Vibe-coded with Claude, tested in the game by hand.

## Licence

[GPL-3.0-or-later](LICENSE). Third-party notices are in [`licenses`](licenses).

This is an unofficial fan project, not affiliated with Rockstar Games or Take-Two Interactive. It contains no game files.
