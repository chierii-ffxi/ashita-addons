# ahlist

Writes everything your character is carrying or storing to one Markdown file,
sorted by what to put on the auction house next. It only reads: nothing is
moved, sold or sent.

## Use

```
/addon load ahlist
/ahlist
```

The file is written to `Ashita\config\addons\ahlist\<Character>.md`.
The first five **List next** suggestions are also printed to your chat log.

It covers inventory, safe, storage, locker, satchel, sack, case and the
wardrobes (temporary items are skipped). Run it while logged in on the
character you want to list, for example your mule.

## What is in the file

- **List next**: up to seven suggestions, fast sellers first.
- **Store with an NPC**: seals and crests you can hand in to free up space.
- **Send to your main to craft**: materials that are worth more crafted.
- **Can be traded in by the 100**: how many trades you have now.
- **Fast, single and slow sellers**, and what is short of a full stack.
- **Not rated**: everything else, grouped by container. Wardrobe gear is kept
  apart and marked as not for sale.

Items that cannot be auctioned are only counted, unless a rule sends them to
the craft or trade-in tables.

## Your own rules

What sells differs from server to server. The first run creates
`config\addons\ahlist\sellers.txt`: one item name per line, `*` matches
anything, not case sensitive.

| Section | Meaning |
|---|---|
| `[fast]` | Sells quickly in full stacks |
| `[singles]` | Worth listing even one at a time |
| `[exchange]` | 100 can be traded in |
| `[slow]` | Sells, but takes a while |
| `[main]` | Send to your main to craft |
| `[npc]` | Can be stored with an NPC |
| `[ignore]` | Left out of the file |
| `[keep]` | Listed apart, never suggested |

The starting rules are one player's taste. Edit them, save, and run `/ahlist`
again. An existing file is never overwritten, so after an update delete it if
you want the new defaults.
