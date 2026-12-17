# dihint

Where is Domain Invasion next? Your Unity leader says so in chat, but the line
scrolls away and is gone after a change of character. This remembers the last one
and tells you on request. It only reads the chat.

## Use

```
/addon load dihint
/dihint
```

Keep it loaded (add the first line to `scripts\default.txt`): it can only
remember what is said while you are logged in.

| It says | When |
|---|---|
| `NEXT: <place> within N min` | A fight has just been announced |
| `ON-GOING: <place>` | The fight is running |
| `NEXT: <place> (time not announced yet)` | The last fight is over |
| `No recent information available` | Nothing heard for 2 hours |

The order is Escha - Zi'Tah, Escha - Ru'Aun, Reisenjima. Without a victory line a
fight counts as on-going for 30 minutes.

All your characters share what was heard, so a mule in another Unity can fill in
when your main's Unity chat is full.

## Limits

- Only **Sylvie** and **Apururu** are recognised, with an English client. Other
  leaders word things differently.
- Every line those two say in Unity chat is kept in
  `config\addons\dihint\seen.txt`, to check the matching. You can delete it at
  any time.
