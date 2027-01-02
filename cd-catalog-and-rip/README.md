<p align="center">
  <a href="https://www.youtube.com/@kurtpasewaldt"><img src="../assets/soon/cd-catalog-and-rip.svg" width="720" alt="Coming soon: I Let AI Catalog and Rip My CD Collection on Ubuntu Server"></a>
</p>

# I Let AI Catalog and Rip My CD Collection on Ubuntu Server

**Status:** Coming soon. [Subscribe](https://www.youtube.com/@kurtpasewaldt?sub_confirmation=1) to catch the premiere.

Over 200 CDs, a phone camera and one afternoon to catalog them. Then the keepers go onto my home server, so I can play them on any device in the house. What's the whole pile worth? You'll have to watch.

## 👀 What you'll see

- Logging CDs from phone photos of the back covers
- Working out which ones are originals
- Finding duplicates and favorite decades
- Finding out what the collection is worth
- Ripping the keepers to a home server running Ubuntu Server 26.04
- Getting the rest ready to sell

## 📋 Catalog your CDs first

Do this before you rip anything. Use these prompts in order, in one chat with [Claude](https://claude.ai). The rip script reads the finished file to pick the right release of each CD.

**1. Start the catalog**

Attach photos of the back covers, a few CDs per photo.

```text
These photos show the backs of my music CDs. Make a CSV file called
cd_collection.csv. The first row must be exactly these column names: Artist,
Album, Year, Label, Catalog #, Barcode, Discs, Notes. Use one row per album.
Copy the catalog number and barcode exactly as printed. If you can't read
something, leave it blank and say so in Notes. Don't guess.
```

**2. Add the next batch**

Attach more photos, and repeat until you're done.

```text
Here are more CDs. Add them to cd_collection.csv with the same columns and
keep every row already there. Tell me how many you added, the new total, and
any that look like duplicates.
```

**3. Check it**

```text
Check cd_collection.csv before I start ripping. List every CD with a missing
or doubtful catalog number, barcode or year, and tell me which photo to
retake for each one. Don't fill in anything from memory.
```

**4. Choose what to rip**

```text
Add two columns to the end of cd_collection.csv: Keep and Ripped. Ask me
which CDs I'm keeping, a few at a time, and fill in Keep with Yes or No.
Leave Ripped blank. Don't rename the other columns. Then give me the
finished CSV file to download, and a list of the keepers sorted by artist so
I can stack them in order.
```

Copy the finished `cd_collection.csv` to your server, into the same folder as the rip script.

**Just for fun: get the stats**

```text
Looking at my cd_collection.csv, what decade do I own the most of, which
year, which artist shows up most, and do I have any duplicates?
```

> [!TIP]
> If you open the file in a spreadsheet program, set the Barcode column to Text first. Otherwise a barcode can turn into something like `7.50E+10`, and the rip script can't match it.

> [!CAUTION]
> Never paste in passwords, account numbers or your Social Security number. And double-check anything important, especially health and money. AI can be wrong.

## 🔌 Check that your server sees the drive

**Need a drive?** I use the [LG GP65NS78 on Amazon](https://www.amazon.com/dp/B0GL1M9C4B?th=1), a USB drive that reads CDs and DVDs. Other USB CD drives should work too.

**The rip script does this for you.** Every time you run it, it checks that:

- the drive is plugged in
- your account is allowed to use it
- there's a CD in it that can be read

If the drive or the CD is the problem, it tells you what to fix and waits for you to press Enter. If your account isn't allowed to use the drive, it stops and shows you the command to run.

So you can skip ahead to [ripping a CD](#%EF%B8%8F-rip-a-cd-with-one-command). Use the commands below only if the script can't find your drive, or if you want to check a new drive yourself.

**Check by hand**

Plug in the USB CD or DVD drive, then run these on the server:

```bash
lsusb
lsblk -o NAME,TYPE,VENDOR,MODEL,TRAN
ls -l /dev/sr*
```

You're set if `lsblk` shows a line that starts with `sr0` and says `rom`, with your drive's brand and model. `lsusb` only tells you that something is plugged in.

**Check that your account can use it**

```bash
groups
```

If `cdrom` isn't in the list, add yourself, then log out and back in:

```bash
sudo usermod -aG cdrom $USER
```

**No `sr0`?** Unplug the drive, plug it back in, and look at the latest system messages:

```bash
sudo dmesg | tail -n 30
```

> [!TIP]
> Not sure what the messages mean? Paste them into Claude and ask what happened and what to try next.

## ⌨️ Rip a CD with one command

This is my rip script, which Claude helped me write. It finds and checks the drive, looks up the album, downloads the cover, names the files, checks them and ejects the CD. It's for Ubuntu 26.04.

**1. Install the programs it uses**

```bash
sudo apt update
sudo apt install cyanrip flac curl jq eject
```

**2. Download the script**

```bash
curl -O https://raw.githubusercontent.com/kurtwp/claude-videos/main/cd-catalog-and-rip/rip_cd.sh
```

**Connected over SSH? Use tmux**

If you're SSH'd into another machine, run tmux on that remote machine so your work survives a dropped connection:

```bash
tmux new -s main        # start a session
tmux attach -t main     # get back to it after reconnecting
```

Here the session is called `main`, but the name can be anything. For example, use `cdsession` instead of `main`. Just use the same name in both commands.

Start the session before you rip. If the server says it can't find `tmux`, run `sudo apt install tmux`.

**3. Put a CD in and run it**

Change `/mnt/nas/music` to your own music folder.

```bash
bash rip_cd.sh /mnt/nas/music
```

It remembers the folder, so for the next CD you only type `bash rip_cd.sh`. If the drive or the CD is missing, it tells you what to fix and waits for you to press Enter. You end up with this:

```text
/mnt/nas/music/
└── Blues Traveler/
    └── Travelers & Thieves (1991)/
        ├── 01 - The Tiding.flac
        ├── 02 - Onslaught.flac
        ├── ...
        └── cover.jpg
```

### Prompts for the ripping

**Understand the ripping**

```text
I want to rip my music CDs on Ubuntu Server 26.04 with no desktop. I have a
USB CD drive. Show me how to use cyanrip to save FLAC files in Artist/Album
folders on my NAS share at /mnt/nas/music, with album info looked up
automatically. Explain each step in plain English for someone new to Linux.
```

**Check off what's done**

Claude can't see your server from a chat, so first list the albums you've ripped:

```bash
ls -d /mnt/nas/music/*/*/
```

Then attach `cd_collection.csv` and paste that list under this prompt:

```text
Compare my cd_collection.csv with this list of album folders I've ripped.
Put Yes in the Ripped column for each CD that's done, give me the updated
CSV file, and list the keepers I still have to rip. Here is the list:
```

> [!TIP]
> If a command gives you an error, paste the error into Claude and ask what happened and what to type next.

### Good to know

- **Your catalog helps.** The same CD often has several releases. With `cd_collection.csv` in the same folder, the script uses the Catalog # and Barcode columns to pick the one you own.
- **Already ripped?** It skips a CD you've done before. Add `--force` to rip it again.
- **Not found online?** The CD is still ripped, but without names.
- **Your drive's offset.** Every CD drive starts reading slightly early or late. The script knows my [LG GP65NS78](https://www.amazon.com/dp/B0GL1M9C4B?th=1) (offset `6`) and uses `0` for any other drive, which still works. To set yours, run `cat /sys/block/sr0/device/model`, look the model up in the [AccurateRip drive list](http://www.accuraterip.com/driveoffsets.htm), and add the number, for example `--offset 6`.
- **Prefer Python?** [rip_cd.py](rip_cd.py) does the same job.

<details>
<summary><b>Rip by hand, without the script</b></summary>

<br>

The script runs a program called [cyanrip](https://github.com/cyanreg/cyanrip). To use it yourself, first see what's on the disc. This doesn't rip anything yet. Replace `6` with your own drive's offset, or `0` if you don't know it.

```bash
cd /mnt/nas/music
cyanrip -d /dev/sr0 -s 6 -I
```

If it lists several releases, note the number of the one that matches yours. This rips release 1 and ejects the CD:

```bash
cyanrip -d /dev/sr0 -s 6 -R 1 -D "{album_artist}/{album}" -o flac -Q
```

When it's done, check that no song file is still 0 bytes. The script does that check for you.

</details>

### If something goes wrong

| Problem | What to do |
|---|---|
| It can't find the drive | Plug in the drive and press Enter. Still not found? [Check that your server sees the drive](#-check-that-your-server-sees-the-drive) |
| No permission to use `/dev/sr0` | Run `sudo usermod -aG cdrom $USER`, then log out and back in |
| It can't read the CD | Check that it's a clean music CD, close the tray and press Enter |
| Read errors, or "the rip did not finish" | Clean the CD and run it again. If it says the CD is already ripped, add `--force` |
| "MusicBrainz is busy" | Wait. The script tries again by itself |
| "Your saved folder is missing" | Connect the NAS or USB drive, or type another folder |
| Ubuntu can't find `cyanrip` | Run `sudo add-apt-repository universe`, then do step 1 again |
| Files show 0 bytes during a rip | That's normal. They're filled in at the end |

> [!NOTE]
> FLAC sounds exactly like the CD but takes up much more room than MP3. I only keep files for the CDs I'm keeping. Copyright rules differ by country, and in many places you can't keep the copies after you sell or give away the CD.

## 📁 Files

- [rip_cd.sh](rip_cd.sh), the rip script in Bash
- [rip_cd.py](rip_cd.py), the same thing in Python. It needs `sudo apt install cyanrip flac python3`
- A blank catalog spreadsheet will be added with the video

---

[⬅ All videos](../) · [Next: The website makeover ➡](../website-makeover/)
