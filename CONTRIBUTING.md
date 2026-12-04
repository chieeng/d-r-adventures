# Working together on D-R Adventure

Godot has no live co-editing, so we each work on our own copy and share changes
through GitHub. Follow these steps and rules and we will not overwrite each other.

## One-time setup

1. Make a GitHub account and send your username to the repository owner, who adds
   you as a collaborator. Accept the invitation e-mail.
2. Install **Git** (<https://git-scm.com>) and **Godot 4.7.2**. GitHub Desktop
   (<https://desktop.github.com>) is fine if you prefer buttons to commands.
3. Clone the repository:

   ```
   git clone https://github.com/chieeng/d-r-adventures.git
   ```

## Every task

1. **Get the latest work:** `git checkout main` then `git pull`.
2. **Make a branch** for your task: `git checkout -b yourname/short-task-name`
   (for example `ana/isla-ko-screen`).
3. Work in Godot. Save often. Run the game (F5) before you commit.
4. **Commit** small steps with a clear message:
   `git add -A` then `git commit -m "Add shirt colour buttons to Isla Ko"`.
5. **Push** your branch: `git push -u origin yourname/short-task-name`.
6. On GitHub, open a **Pull Request** into `main`. Say which requirement it covers
   (for example REQ-103) and add a screenshot. Another member checks it and merges.
7. After the merge, go back to step 1 before your next task.

Never push straight to `main`.

## Rules

- **One owner per scene.** Two people must not edit the same `.tscn` file at the same
  time; Godot scene files merge badly. Say in the group chat which scene you are taking.
  If you need something in another person's scene, ask them.
- **Stay within the documents.** Build only what the Proposal, SRS, SDD and GDD
  describe. If an idea is not in them, raise it with the group first; it may need the
  adviser's OK and a document update.
- **Filipino words and lines** in the game need the teacher check (GDD Open decision 10).
  Keep them in scene properties or one place in a script so they are easy to review.
- **Models** come from `tools/blender/make_models.py`. Change the script and re-export;
  do not edit `.glb` files by hand. No textures (vertex colours only).
- **Do not commit** builds (`.apk`, `.aab`), `export_presets.cfg` or keystores.
- If `git pull` reports a **conflict** in a `.tscn` file, stop and ask before fixing it.

## Ways to help

| Area | Examples |
|---|---|
| Learning content | Sentence lists for each D-R pair, checked against the documents and the teacher |
| Art | New models in the Blender script (fishing island, villagers, boat) |
| Gameplay and screens | One screen per person: Isla Ko (REQ-103), sailing (REQ-104), stations |
| Testing | Play on an Android phone, write down bugs as GitHub Issues with steps and screenshots |
| Documents | Keep the SRS, SDD and GDD in step with what is built |
