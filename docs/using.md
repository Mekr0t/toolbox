# Using Toolbox

How to use the window: the change plan, running it, presets, lists, updates, history, backups and offline use.

In this file:

- [The window](#the-window)
- [Search everywhere](#search-everywhere)
- [The Overview](#the-overview)
- [The change plan](#the-change-plan)
- [The run](#the-run)
- [Your own presets](#your-own-presets)
- [Own lists](#own-lists)
- [Updates](#updates)
- [Retry and restart](#retry-and-restart)
- [History and restore](#history-and-restore)
- [Backups](#backups)
- [Without internet](#without-internet)

## The window

The window opens with the **Overview**: how many catalog apps, updates, active tweaks
and backups there are, what needs attention, the hardware and the last runs. See
[The Overview](#the-overview).

The other pages have one list each. **Apps** has a table with filter chips (all,
installed, not installed, favourites, preinstalled), a category, sortable columns
and, per ticked app, only the actions that fit: install, update, uninstall.
Every row has a button for its one main action.
Clicking a name opens a panel with the same actions for that app, a favourite
star, and where it comes from. **System tweaks** shows for every entry what it is
set to now, its risk, whether it can be undone and whether a restart is needed;
a row opens into its id and the exact registry values, services, tasks and
scripts.
**Scripts** has the same rows. Nothing is ticked when the window opens, and
**Presets and lists** on the Apps page opens the presets, imports a list or exports
what is ticked. **Presets** shows ready-made sets with what of them is missing on this
PC, and holds [your own](#your-own-presets).

None of these buttons runs anything. They fill the **change plan**: the bar at the
bottom counts it, **Review plan** opens it, and one button there runs it, apps
first, then tweaks, then scripts. See [The change plan](#the-change-plan).

The sidebar leads to the Overview, Apps, Updates, System tweaks, Scripts, Presets,
History, Backups and Settings; it collapses to icons below 1100 px, or with the menu
button. Settings holds the theme (dark, light or the Windows one), the language (English or Slovak, changed
without a restart), the start screen, compact lists, whether a plan starts with a
restore point and asks about a higher risk, a catalog connection check
and the log folder. They are saved per Windows account in the data folder, as is
the window size. The detailed log opens from the status bar.

These settings are for runs of the window; the console does not use them:

* **Preferred package manager**: whether winget or Chocolatey is tried first. The
  other one stays the fallback, and updates always go through winget.
* **Add dependencies**: when off, a missing one is a conflict in the plan. An app
  whose dependency turns out to be missing during the run fails and says so.
* **Skip installed apps**: when off, presets and lists install them again.
* **Retry after a failure**: up to two more tries of an app when the network, a
  server, the winget source or another installation got in the way, 10 and 20
  seconds later (30 and 60 for another installation). Tweaks, scripts and the
  restore point are never tried again.
* **Keep history**: records older than 90 days or a year are deleted after the start
  and after a run. Choosing less asks first. A record with a tweak that can still be
  restored always stays, and so does one that cannot be read.
* **Diagnostic mode**: the log gets every command with its arguments, its whole output
  and its exit code.

### Search everywhere

`Ctrl+K`, or the field in the title bar, finds apps, tweaks, scripts, presets, pages
and actions by their Slovak or English names, ids and descriptions; accents do not
matter. The arrows, Home and End choose, Enter opens, Esc closes. `uninstall git`
finds that action directly. An action only joins the plan, nothing runs from here.

A text of the window is written in English and that text is its key in
`catalog/texts/sk.json`; the `window` test group fails on a missing or unused one.

### The Overview

The page the window opens with; **Settings > Start screen** chooses another one, and
a choice made in an older version stays.

* A number is a dash until it is known, and a strip at the top says what is still
  being read or could not be read. **Refresh** reads everything again.
* *Needs attention* lists only what is true now: updates, a restart Windows waits
  for, a last run that failed, a restore point that is missing or older than 30 days,
  System protection switched off, less than 10 GB free on the system drive, and
  preinstalled apps. Each line opens the page that helps.
* The buttons add to the plan or open a page. Nothing runs from here.
* *This PC* shows the processor, graphics, memory and fixed drives. Names and sizes
  only: no serial number or other identifier is read, and nothing is measured live.
* A PC without any history and with fewer than five catalog apps counts as a fresh
  one: three presets take the place of the numbers, your own ones first.

## The change plan

The plan page lists every step with its risk, whether it can be undone and whether
it needs a restart. An app that others in the plan need is added by itself, and
removing it asks first. The **plan check** beside it looks for

* conflicts: an app stays that needs one you uninstall. The plan does not start
  until one of the offered choices is taken;
* a missing network, when the plan installs or updates something. Also stops it;
* winget and its server (one request for the headers of one file, at most every
  five minutes while the page is open), free space under 10 GB, a restart,
  missing administrator rights. These only warn.

**Create a restore point first** starts from the setting and can be changed for one
plan. When Windows cannot create it, nothing has run yet: try again, go on without
it, or cancel. A step with a higher risk has to be accepted, and again when another
one joins. The plan is locked while it runs, is emptied once its first step has
begun, and stays when it never got that far. After a scan, what is already so
leaves the plan.

### The run

Every run of the window opens a page with one row per step. **Stop after this task**
lets the current step finish and leaves out the rest. Other pages stay usable, and
**Show progress** in the bar leads back. Afterwards the page has the counts and,
for each failed step, the cause, what to try and the exit code. From there you can
retry what failed, undo the tweaks of the run, copy an error (without your account
and PC name) and restart when something needs it. Toolbox never forces a restart:
a program with unsaved work can hold it up. The result stays until **Close** or the
next run. A run that did not begin keeps the plan and goes back to it.

When an uninstall fails and the app is still there (or that cannot be told), the
later uninstalls of everything it requires, directly or indirectly, are skipped,
and the step says which app still needs it. **Retry** runs them again with the
failed one, and a restore leaves them restorable.

Closing the window during a run asks first: go on, or stop after the current step
and close then. Signing out or shutting down Windows is not held up.

## Your own presets

The **Presets** page has a card for every preset: **Add to plan** adds what is not in
place yet, **Contents** lists everything with its state and lets you leave items out
this time. A script is never counted as missing, because nothing tells whether it has
run. **New**, **Create from this PC** (the installed catalog apps and the tweaks that are
on), **Duplicate** and **Import** open the editor; nothing is saved before **Save
preset**, and leaving with changes asks.

Own presets are ids only and belong to the Windows account: they are in
`presets-<SID>.json` in the data folder, which only administrators can change. At most
100, with names of up to 60 characters. Two may share a name, for example after
importing the same list again; the editor points it out, and the id tells them apart. A
file that is damaged counts as none and is renamed to `*.damaged-*` at the next save.
Ids the catalog no longer has stay in the preset, marked as not in this catalog.

`TOOLBOX_LIST` shows your presets with their ids, and `TOOLBOX_PRESET` takes the id or
the name. A preset of the catalog wins when both have the same name; a name with a comma
needs the id.

```powershell
$env:TOOLBOX_PRESET='own.1a2b3c4d'; irm https://tools.you.dev | iex
```

## Own lists

**Export** (under **Presets and lists**) saves what is ticked on all pages, with
nothing ticked the installs, tweaks and scripts of the plan, and with an empty
plan it offers the installed catalog apps. **Import** there adds the list to the plan;
on the Presets page it becomes a preset of your own. Neither runs anything.

```json
{ "schema": 1, "name": "Kitchen PC", "apps": ["firefox", "7zip"], "tweaks": [], "scripts": [] }
```

```powershell
$env:TOOLBOX_EXPORT='kitchen.json'; irm https://tools.you.dev | iex
$env:TOOLBOX_IMPORT='kitchen.json'; irm https://tools.you.dev | iex
```

A list holds ids only, so it cannot carry code. It is limited to 1 MB, ids the
catalog does not know are reported and skipped, and anything else that is not of
this shape is refused. `TOOLBOX_IMPORT` works like a preset: with `install`,
`uninstall`, `update`, a dry run, other presets and ids.

## Updates

The window asks `winget upgrade` in the background once it is up, and again after
every run with apps. Apps with an update show the new version in amber, and the
**Updates** page lists only them; its number is on the sidebar. **Update all**
puts them in the plan, or tick some and use **Update**. A run stops the query first, and
so does closing the window. The window never waits for that; the run itself starts
working only after the old `winget` is gone.

An installed app says **Up to date** only when the last successful check covered
it. Otherwise it says **Installed**, and its tooltip and detail panel say why: the
check failed or is still to come, the PC is offline, or the app has no `winget`
step. Updates found earlier stay listed when a later check fails.

```powershell
$env:TOOLBOX_UPDATES='1'; irm https://tools.you.dev | iex
$env:TOOLBOX_ACTION='update'; $env:TOOLBOX_APPS='all'; irm https://tools.you.dev | iex
$env:TOOLBOX_ACTION='update'; $env:TOOLBOX_PRESET='dev'; irm https://tools.you.dev | iex
```

`all` is accepted only for `update`. Tweaks and scripts of a preset or list are
ignored, with a message.

* Only the `winget` step of an app counts. An app without one has no update
  information, and an update never falls back to Chocolatey, which would install
  a second copy.
* winget is not installed just to look. Without it no updates are shown.
* "No applicable update" counts as success.
* An update is recorded with the versions before and after. It cannot be
  restored. Older Toolbox versions show such a history entry without its verb.

## Retry and restart

**Retry** on the History page (or `TOOLBOX_RETRY`) runs what failed or was
never reached in an operation, after a cancel or a crash too, as a new operation
`Retry: <title>`. It uses the current catalog entries; one that is gone counts as
failed. `last` is the newest run with something to retry that no retry has taken
over yet. Restores are repeated with **Undo** instead.

When an installer says that a restart is needed to finish, the run ends by naming
those apps. The window also shows **Restart pending** while Windows itself is
waiting for one. Toolbox never restarts the computer.

## History and restore

Every run is recorded as one operation in
`C:\ProgramData\Toolbox\history\<id>.json`. The state of each thing is written
there before it is changed, so a run that was cut off can be restored too. Dry
runs record nothing, and only one operation runs at a time.

The **History** page lists them, newest first, with what each did and what can
still be undone; a row opens into its steps. The window compares the runs with the
PC in the background, so the numbers appear a moment later. **Undo** opens the
run on the **Backups** page, where you pick the tweaks to put back: registry
values, services (including delayed start), scheduled tasks, power plan and
hibernation from before that run. **Uninstall** and **Install again** put the apps
of the run into the change plan. Only the newest 50 are read, **Show older** adds
more. Headless:

```powershell
$env:TOOLBOX_HISTORY='1'; irm https://tools.you.dev | iex
$env:TOOLBOX_RESTORE='last'; irm https://tools.you.dev | iex
$env:TOOLBOX_RESTORE='20261227-143200-1a2b'; $env:TOOLBOX_DRYRUN='1'; irm https://tools.you.dev | iex
```

`last` is the newest run that is not fully restored. Clear `TOOLBOX_HISTORY` and
`TOOLBOX_RESTORE` when you are done if you keep the same PowerShell window.

* A setting that something changed *after* that run is left alone, reported as
  a failure, and can be retried.
* A restore is an operation of its own, so it can be restored as well.
* Apps stay unless you ask. With them, only apps that were not detected before
  the run and were detected after it are uninstalled, and apps the run removed
  are reinstalled. Removed Store apps have to come from the Microsoft Store.
  If only apps are left, a restore without them says so and changes nothing.
* Scripts cannot be restored.
* Per-user (`HKCU`) settings can only be restored by the account that made them.
* Files that cannot be read are listed as such and only deleted when you ask.
* Every action also records how long it took, the source it used, its exit code
  and, when it failed, the reason. The listing shows the cause of a failure.

## Backups

The **Backups** page shows what you can go back to:

* the state of tweaks before each run. Deleting one also removes it from History;
  **Undo** on the System tweaks page still works;
* the restore points of Windows. Windows itself restores them, Toolbox only opens
  its tool;
* the drivers and app lists that the two export scripts saved in your profile.
  **Install again** plans the apps of a list that the catalog has and the PC does
  not. A deleted one goes to the Recycle Bin.

The buttons at the top add a restore point, the drivers or an app list to the
change plan.

## Without internet

After the window opened with the catalog from the server, it saves that release in
the background: the catalog, every payload and `toolbox.ps1`, each one checked
first. When the server is gone later, Toolbox goes on with this copy and a banner
says so. Tweaks and scripts work, installs still need the internet.

The one-liner itself needs the server. Without it start the saved script:

```powershell
powershell -ExecutionPolicy Bypass -File C:\ProgramData\Toolbox\offline\toolbox.ps1
```

It asks for administrator rights as usual, prefers the server when that answers,
and takes the `TOOLBOX_*` variables of [console mode](console.md). It is the release that ran last on this
PC, so use the one-liner again when you are back online.

* The copy is used only when the server gives no answer or an error, and only files
  that match the hashes inside the running script. A file with **wrong content**
  from the server is never replaced by the copy: Toolbox says that it does not
  match and stops, because somebody may have changed it.
* The folder is locked to administrators like the rest of the data folder. One
  that was there before is renamed to `offline.untrusted-*`; a link is refused.
* The console modes use the copy too (one line says so) and never save one, nor
  does a dry run or a folder in `TOOLBOX_BASE`.
* Without a server and without a copy the window still opens, with **Try again** in
  place of the Overview: History, Backups and Settings work, in English, and the
  button loads the catalog without a restart.
* "Offline" is what Windows says about the network. A virtual adapter (VMware,
  Hyper-V) counts as one, and then the banner says that the server does not respond.
