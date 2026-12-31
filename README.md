# Clashing Shadows

Real-time strategy: Samurai against the Celestial Dragon Dynasty, in four looks (Settings): Future Samurai, Comic, Retro and Medieval. The running match is saved on the way, so Continue brings it back after a reload or a closed window.

**Play in the browser:** https://stewie-steward.github.io/clashing-shadows/ (test version; keyboard and mouse, or touch)

Destroy the enemy's keep, or hold three of the five villages for ten minutes in total. Your storehouses run dry, so sooner or later you must leave your walls.

**First minute:** choose a builder, press `Q`, click next to the yellow storehouse. That granary brings your money. The second builder: `W` for a dojo. Click the dojo, `Q W E` trains squads. The list at the top left shows the next steps.

**What beats what:** spears stop riders, riders hunt archers and gunners, archers beat light foot and flyers, gunners break armour and wagons, cannon break buildings.

| | |
|---|---|
| Left button | choose, drag a box, twice: all of a kind |
| Right button | move, attack, gather, set a rally point |
| `Q W E R / A S D F / Z X C V` | the twelve buttons at the bottom right |
| `A` + click | attack-move; `S` stop, `D` stand, `F` change stance, `Q` power of the army |
| `G`, then 1 to 9 | set a group, 1 to 9 calls it, twice jumps there |
| `Shift` | add to the choice, queue orders, train five |
| Arrows, screen edge, middle button, wheel | move and zoom the view |
| `Space` / `.` / `Tab` / `F2` | last alarm / idle builder / next building / whole army |

Start on the strength "Training" to learn the game: there the enemy only builds and defends.

The menu has a leaderboard and replay codes; `?demo` shows every picture of the game.

## Multiplayer
Two to eight players on a play hub, in teams, with computer players on any side (easy, normal, hard), for example two friends against two computers. Everybody picks an army and has a colour of their own. With three or more players the map is a ring of equal pieces of land, and allies start next to each other and share what they see.

A player whose keep falls is out, and everything they had is gone. The last team wins, or the team that holds more than half of the villages for ten minutes in total. The more players, the fewer places for squads each one has. Nothing pauses, and leaving means giving up.

## Build
Open the folder with Godot 4.8 (standard edition). Rules are in `rules/`, the computer player in `bot/`, everything you see is in `ui/`, tests are in `tests/`.

Made with Godot Engine; licences of the engine and its parts: `THIRD-PARTY.txt`.

## Development

This repository is a mirror: the game is developed elsewhere and published here as full source, so changes made directly here are not kept.

Godot 4.8, standard edition (GDScript). The browser version on the `gh-pages` branch is the `Web` export preset:

```sh
godot --headless --export-release Web build/web/index.html
```
