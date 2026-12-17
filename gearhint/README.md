# gearhint

When you change job, lists the gear your macros use that is not in your
inventory or a wardrobe, and where it is instead. It only reads: nothing is
moved or equipped.

## Setup

```
/addon load gearhint
/gearhint folder <name>
```

`<name>` is your character's folder inside `FINAL FANTASY XI\USER`, the same one
[bookexport](../bookexport/) uses. It is saved per character. If the game is not
installed in the default place, edit `root` in
`config\addons\gearhint\<Character>\settings.lua`.

## Use

The check runs by itself a few seconds after a job change. To run it by hand:

| Command | What it does |
|---|---|
| `/gearhint` | Check your current job |
| `/gearhint BLM` | Check another job |
| `/gearhint bags` | How full each container is |
| `/gearhint debug` | Say when a job change is noticed |

## How it picks what to check

- Macro books whose name **starts with the job**, such as `BLM` or `PLDvanilla`.
- The equipment sets those macros call with `/equipset`.
- The items named in `/equip` lines.

Items are matched by name, so two versions of an item with the same name count
as the same.
