# foodhint

A small reminder to eat. When your food wears off, one red line appears in the chat:

    [foodhint] Your food has worn off.

If you still haven't eaten three minutes later, you get one more:

    [foodhint] Reminder: still no food.

It only reads your status effects and prints. It does nothing about eating for you.

## Use

| Command | What it does |
|---|---|
| `/addon load foodhint` | Turn the reminders on |
| `/foodhint` | Show what a reminder looks like |
| `/addon unload foodhint` | Turn it off |

## Good to know

* It only speaks up after you had food and it ran out. It stays quiet if you never ate.
* It waits a few seconds after zoning or logging in, while your effects load, and forgets your food when you leave a zone.
* It checks once a second and needs three missing checks in a row, so a brief status flicker does not set it off.
