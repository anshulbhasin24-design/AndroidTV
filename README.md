# Android TV Home

A fast, ad-free home screen for Android TV, with your favourite apps, changing nature wallpapers and
a Google Calendar card. It also turns off unwanted apps on the TV. Apps are turned off, not deleted,
so you can bring them back.

| Before | After |
|---|---|
| ![The original Sony home screen, with a large ad](docs/screenshots/before.jpg) | ![The new home screen: clock, calendar, five apps and a castle wallpaper](docs/screenshots/home-calendar.jpg) |

These are real screenshots from a Sony BRAVIA TV (Android 9). The Wi-Fi name, profile photo and event
title are covered, and the "before" picture is cropped.

## What you get

- **App row:** your chosen apps. Press Down to see the rest.
- **Calendar card:** your events for today and the next 6 days.
- **Top buttons:** Inputs (HDMI and so on), Wi-Fi and Settings.
- **Wallpapers:** 12 nature photos that change every 10 minutes.

The calendar is optional. Without it, the home screen looks like this:

![The home screen without the calendar card](docs/screenshots/home-no-calendar.jpg)

## Before you start

You need:

- An Android TV or Google TV. Samsung, LG and Fire TV won't work.
- A Windows 10 or 11 PC on the **same Wi-Fi** as the TV.
- [Python 3](https://www.python.org/downloads/) (tick "Add Python to PATH" when installing) and
  [Git](https://git-scm.com/download/win).

The commands below are set up for a **Sony BRAVIA on Android 9**, the TV this version was tested on.
For another TV, also read [Other TVs](#other-tvs).

## Setup

### 1. Let the PC talk to the TV

On the TV (menu names vary a little):

1. Open **Settings → Device Preferences → About**.
2. Press OK on **Build** 7 times.
3. Go back, open **Developer options** and turn on **USB debugging**.

### 2. Download the project and its tools

Open PowerShell and run:

```powershell
git clone https://github.com/anshulbhasin24-design/AndroidTV.git
cd AndroidTV
Set-ExecutionPolicy -Scope Process Bypass
.\setup.ps1
```

`Set-ExecutionPolicy` lets scripts run in this window only. `setup.ps1` installs the Python tools,
Java 17 and the Android build tools, and **accepts Google's Android SDK licence for you**. If it asks
for a new window, open one, `cd` back to the `AndroidTV` folder and run the last two lines again.

Use this same window for the remaining steps.

### 3. Find the TV

```powershell
tools\find-tv.ps1
tools\venv\Scripts\python.exe -I tools\tv.py --probe
```

When the TV asks **Allow USB debugging?**, choose **Always allow**. You should then see your TV's make
and model. If not, see [If something goes wrong](#if-something-goes-wrong).

### 4. Back up the TV's settings

```powershell
tools\backup.ps1
```

This saves the list of apps, which are on or off, and the current home screen in the `backup` folder.
**Do this before the next steps.** It doesn't back up data inside apps.

### 5. Turn off unwanted apps (optional)

Open [debloat/my-tv.txt](debloat/my-tv.txt) and read it. To keep an app, put `#` in front of its line.
For example, the list turns off the antenna/cable tuner, so keep that if you use it. Then run:

```powershell
tools\disable.ps1 debloat\my-tv.txt
```

### 6. Choose your apps

List the apps on your TV:

```powershell
tools\venv\Scripts\python.exe -I tools\tv.py "pm list packages -3"
tools\venv\Scripts\python.exe -I tools\tv.py "pm list packages"
```

The first list shows apps you added; the second shows everything. Put the names you want under
`dock_apps` in [config.xml](launcher/res/values/config.xml), left to right. Apps that aren't installed
are skipped.

### 7. Add your calendar (optional)

The Google account must be signed in on the TV. Create
`launcher\private\values\calendar.xml` (make the folders too) with your address in it:

```xml
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string-array name="calendar_owners">
        <item>you@example.com</item>
    </string-array>
</resources>
```

Add one `<item>` line per calendar owner. Git ignores this folder, so your address isn't uploaded. The
card only shows calendars that sync to the TV. You can change how many events it shows with
`calendar_max_events` in `config.xml`.

### 8. Install the home screen

```powershell
launcher\build-and-install.ps1
```

This builds the app, installs it, makes it the home screen and turns off the original one.

### 9. Check it

1. Press Home. The new home screen should appear.
2. Open an app and press Home again. You should come back to it.
3. Optional: save a screenshot on your PC with
   `tools\venv\Scripts\python.exe -I tools\tv.py --shot tv.png`.

When you're finished, turn **USB debugging** off on the TV for safety. Turn it back on to make changes.

## Change something later

Edit `config.xml`, `calendar.xml` or the photos in `launcher\assets\wallpapers` (1920×1080 JPEG), then
run `launcher\build-and-install.ps1` again.

## Undo everything

Preview first. This changes nothing:

```powershell
tools\venv\Scripts\python.exe -I tools\backup.py restore latest --dry-run
```

`latest` is your newest backup. If you made one after setup, use the name of the first one instead,
such as `backup\20260101-120000`. If the preview looks right, run it without `--dry-run`. It turns apps
back on, brings back the old home screen and removes this one. Only the preview has been tested on the
Sony TV, not the full undo.

## If something goes wrong

| Problem | Fix |
|---|---|
| "No TV with ADB open" | Turn the TV on, check USB debugging, and put the PC on the same Wi-Fi. Then run `tools\find-tv.ps1` again. |
| "timed out" | The TV is off or its address changed. Run `tools\find-tv.ps1` again. |
| It found the wrong device | Put the TV's IP address in `tools\.tv_host`. It's in the TV's network settings. |
| "running scripts is disabled" | Run `Set-ExecutionPolicy -Scope Process Bypass` in that window. |
| "JDK 17 not found" or "Android SDK not found" | Run `.\setup.ps1` again, in a new window. |
| "header mismatch" warnings while building | Ignore them if you also see "built build\tvhome.apk". |
| No calendar card | Check `calendar.xml`, then install again. |
| "Not synced to this TV yet" | Check the address, and that calendar sync is on for that account on the TV. |
| Home opens behind an app | Run `launcher\build-and-install.ps1` again. |

## Other TVs

- **App list:** don't use the Sony list. Make your own, using [examples](examples/) as a starting point.
- **Google TV:** in step 8, run
  `launcher\build-and-install.ps1 -MinSdk 30 -StockLauncher com.google.android.apps.tv.launcherx`.
- **Config:** change `live_tv_package` and `input_picker_package` in `config.xml` to match your TV.
- **Mac:** `setup.sh`, `launcher/build-and-install.sh` and the `.sh` files in `tools` do similar jobs.
  They expect Android 11 or newer, and don't give the app calendar permission. They weren't tested for
  this version.

## Privacy

The home screen has no internet permission. It reads the calendar that Android already syncs to the TV.
Keys, backups, the TV's address and `launcher\private` are ignored by Git.

## Credits

Based on [tv-home](https://github.com/mihirgupta0900/tv-home) by Mihir Gupta, inspired by
[Gathin23/tv-vibehack](https://github.com/Gathin23/tv-vibehack). Code is [MIT licensed](LICENSE).
Wallpapers are from Wikimedia Commons under their own licences; see
[the credits](launcher/WALLPAPER-CREDITS.md).
