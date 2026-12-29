# Synonym

## Screenshots

The video and pictures on manik.cc/apps/synonym are of the real app, taken by `scripts/shots.sh`. After a change
that shows in the window, the review list, the Automations tray or the renamed list, retake them:

```bash
scripts/shots.sh ~/Projects/mnk400.github.io/public/assets/images/apps/synonym/shots
```

- It needs the screen for about half a minute, so ask first. Look at every result, the video too, before keeping it.
- The names in them are the model's own, so a new model can change them. Never edit a name into a picture.
- It runs a copy with its own bundle id and home folder. Synonym renames files: nothing in the script may
  point it at a real folder.
- A new picture, or a new size, also needs its entry in the site's `src/data/more/apps.ts`.
