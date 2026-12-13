# chainhint

A small self-skillchain reminder. After your weapon skill, one chat line lists which of **your own** weapon skills would chain with it:

    After Raging Fists: Asuran Fists (Liquefaction)

It is not a full skillchain tracker: it ignores other players and only offers weapon skills you can use right now. It only reads and prints. Load it while you learn a job's combinations, and unload it once you know them.

## Use

| Command | What it does |
|---|---|
| `/addon load chainhint` | Turn the reminders on |
| `/chainhint Asuran Fists` | Show what follows a weapon skill without using it |
| `/addon unload chainhint` | Turn it off |

If you follow up and make a skillchain, it lists what can continue that chain. It stays quiet when nothing does.

## Good to know

* It does not check TP or the timing window, or count extra properties from aftermath or job abilities.
* Weapon skill data comes from [Windower Resources](https://github.com/Windower/Resources) and keeps its BSD licence, printed at the top of `weaponskills.lua`.
