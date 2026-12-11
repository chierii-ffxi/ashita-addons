# bookexport

Writes your **macro books** and **equipment sets** to two Markdown files you can read anywhere, for example on GitHub. It only reads your game files and never changes them.

It replaces running separate scripts with one command in game. Item names and auto-translate phrases come from the game itself, so you need no Python and no name lists.

## Use

```
/addon load bookexport
/bookexport folder <your character folder>
```

Your character folder is the one inside `...\PlayOnline\SquareEnix\FINAL FANTASY XI\USER\`. Its name is a short code such as `15c2d14`. It is saved, so from then on `/bookexport` is enough. Run it again whenever your macros or sets change.

The files are written to `config\addons\bookexport\` inside your Ashita folder:

- `<folder>_macros.md`
- `<folder>_gearsets.md`

If your game is installed somewhere else, change `root` in the addon's settings file.

## What the files look like

Macros come as one table per macro set, with a **Jump to** line at the top that links to each book. A colored square shows the kind of command, so spells, gear changes and chat lines stand out:

| Square | Meaning |
|---|---|
| 🟦 | spell (`/ma`, `/magic`, `/nin`, `/song`) |
| 🟨 | job ability, pet, ranged |
| 🟧 | weapon skill |
| 🟩 | gear (`/equip`, `/equipset`, `/lockstyle`) |
| 🟪 | chat or echo |
| 🟫 | item |
| ⬜ | anything else |

Equipment sets are one table per set (slot and item). Auto-translate phrases appear in `{braces}`. Empty macros and empty slots are left out. There is no date in the files, so exporting unchanged data creates no Git changes.

## Example

Made-up sample data, not a real export.

**`<folder>_macros.md`**

```markdown
# Macro books

🟦 spell · 🟨 ability · 🟧 weapon skill · 🟩 gear · 🟪 chat or echo · 🟫 item · ⬜ other

**Jump to:** [WHM](#book-1-whm) | [RDM](#book-2-rdm) | [DRG](#book-3-drg)

# Book 1: WHM

## Macro set 1

| Key | Macro | Lines |
|---|---|---|
| Ctrl 1 | **Cure4** | 🟦 `{/magic} {Cure IV} <stpt>` |
| Ctrl 2 | **Haste** | 🟦 `{/magic} {Haste} <stpt>`<br>🟩 `{/equipset} 12 <wait 2>`<br>🟩 `{/equipset} 1` |
| Alt 1 | **Idle** | 🟩 `{/equipset} 1 echo [Idle]` |
```

**`<folder>_gearsets.md`**

```markdown
# Equipment sets

## Equipset 12: Enhancing

| Slot | Item |
|---|---|
| Main | Gada |
| Head | Telchine Cap |
| Body | Telchine Chasuble |
| Back | Alaunus's Cape |
```

Each book heading, macro set and equipment set becomes a clickable, formatted section on GitHub and in the VS Code preview.

## Good to know

- Augments are not stored in equipment set files, so they cannot appear.
- Macros can contain names of friends or linkshell members. Check the files before putting them in a public repository.

## Credit

The layout of the game's macro and equipment set files was worked out by [Hamham-Fenrir](https://github.com/hamham-fenrir) in `print_macrobook` and `print_equipset`. This addon rewrites that idea as an Ashita addon.
